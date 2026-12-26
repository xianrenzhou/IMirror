#!/bin/bash
# Run in an isolated GitHub-hosted job. Only the last job receives contents:write.
set -euo pipefail
cd "${1:?Provide the downloaded artifact directory}"
tag="${GITHUB_REF_NAME:?Missing GitHub tag}"
[[ "${GITHUB_EVENT_NAME:-}" == push && "${GITHUB_REF_TYPE:-}" == tag &&
   "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
repo="${GITHUB_REPOSITORY:?Missing GitHub repository}"
prefix="IMirror-${tag#v}"
assets=("$prefix.zip" SHA256SUMS "$prefix-AWDL.zip" "$prefix-AWDL-Receiver-Source.tar.gz" SHA256SUMS-AWDL)
for asset in "${assets[@]}" Release.md; do
    [[ -s "$asset" && ! -L "$asset" ]] || exit 1
done
sha256sum "$prefix.zip" | diff -u SHA256SUMS -
sha256sum "$prefix-AWDL.zip" "$prefix-AWDL-Receiver-Source.tar.gz" | diff -u SHA256SUMS-AWDL -

# Fail closed on API errors, moved tags, existing drafts and published releases.
check_tag() {
    local remote
    remote=$(gh api "repos/$repo/commits/$tag" --jq .sha)
    [[ "$remote" == "$GITHUB_SHA" ]] || { echo "Tag target changed" >&2; exit 1; }
}
check_tag
releases=$(gh api --paginate "repos/$repo/releases?per_page=100" --jq '.[].tag_name')
if grep -Fxq "$tag" <<<"$releases"; then
    echo "A release or draft already exists for $tag. No files changed." >&2
    exit 1
fi
# Upload to a new draft. If interrupted, leave it unpublished for inspection.
id=$(gh api --method POST "repos/$repo/releases" -f tag_name="$tag" -f name="IMirror ${tag#v}" \
        -F draft=true -F body=@Release.md --jq .id)
[[ "$id" =~ ^[0-9]+$ ]]
echo "Created draft $id for $tag"
gh release upload "$tag" "${assets[@]}" --repo "$repo"
gh api "repos/$repo/releases/$id" | jq -er --arg tag "$tag" '
  select(.draft and .tag_name == $tag) | .assets[] |
  select(.state == "uploaded") | [.digest, .name] | @tsv' | LC_ALL=C sort > ../remote-sha256.txt
sha256sum "${assets[@]}" | awk '{print "sha256:" $1 "\t" $2}' | LC_ALL=C sort | diff -u ../remote-sha256.txt -
check_tag
gh api --method PATCH "repos/$repo/releases/$id" -F draft=false -f make_latest=true \
    | jq -er --arg tag "$tag" 'select(.draft == false and .tag_name == $tag) | .html_url'
