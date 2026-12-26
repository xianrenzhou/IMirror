# IMirror 发布流程 · Releases

[工作流](../.github/workflows/release.yml) · [运行记录](https://github.com/xianrenzhou/IMirror/actions/workflows/release.yml) · [最新正式版](https://github.com/xianrenzhou/IMirror/releases/latest)

## 构建和发布

| 触发方式 | 自动执行 | 公开发布 |
| --- | --- | --- |
| 向 `main` 推送代码 | 在 GitHub 的 Apple 芯片 Mac 上运行测试、生成标准版与 AWDL 版 | 否 |
| Actions → Build and release IMirror → Run workflow | 手动预演，选择标签也只会构建 | 否 |
| 推送新的 `vX.Y.Z` 标签 | 检查版本，测试、打包、创建草稿、上传并逐项核对 GitHub 摘要 | 全部通过才公开 |

仅修改 `docs/`、根目录 README 或更新记录时跳过分支构建。测试包在每次成功运行的 Artifacts 中保留 7 天，正式版留在 Releases。构建只使用 GitHub 托管环境，不需要连接手机、配置个人访问令牌或导入签名证书。两个应用均使用临时签名，未经 Apple 公证。

## 发布下一版

1. 更新 `Info.plist` 的 `CFBundleShortVersionString` 和 `CFBundleVersion`。版本号按三段数字比较，构建号为正整数，两者均需大于已有正式标签的记录。
2. 在 [CHANGELOG.md](../CHANGELOG.md) 新增以 `## vX.Y.Z` 开头的双语条目。工作流提取这一节生成说明，并附上两种安装包、校验值、对应源码和许可链接。没有匹配条目时仍会生成下载及安装说明。
3. 将改动合并到 `main`，检查构建结果。在要发布的提交上创建附注标签。以下命令从已提交的版本文件读取标签名，执行最后一行会触发正式发布。

```bash
version=$(git show HEAD:Info.plist | plutil -extract CFBundleShortVersionString raw -)
git tag -a "v$version" -m "IMirror $version"
git push origin "refs/tags/v$version"
```

标签必须指向 `main` 历史内的提交。发布阶段单独使用 GitHub 提供的写权限，先核对远端标签和现有版本。已有同名草稿或正式版时停止，不覆盖附件。上传中断时检查草稿和运行日志，确认没有公开后再处理草稿。修复已经发布的版本请递增版本号和构建号，保留旧标签。

## 打包和校验

标准版附带 `SHA256SUMS`。直连版和接收器源码包共用 `SHA256SUMS-AWDL`。在包含五个附件的目录执行 `shasum -a 256 -c SHA256SUMS SHA256SUMS-AWDL` 可同时核对三个归档。GitHub 自动生成的仓库快照不包含上游依赖，请使用带有 `AWDL-Receiver-Source` 的独立源码包重建接收器。

[依赖清单](../Tools/Release/sources.lock) 锁定三份源码及 SHA-256。调整依赖时同步检查 [接收器源码和许可生成脚本](../Extras/DirectReceiver/Release/prepare.py)、[本地构建脚本](../Extras/DirectReceiver/build.sh) 和第三方声明。构建会从重新解开的源码包离线编译接收器，再对两个 ZIP 解压验签。

## English

Push code to `main` for a verified build, or use **Run workflow** to preview any ref without publishing. Download the artifacts within seven days. Update both versions in `Info.plist` and add a bilingual `## vX.Y.Z` section to the changelog. Push an annotated tag matching the committed version after it lands on `main`.

Only a tag push can publish. The workflow verifies both ZIPs and the receiver source archive, uploads five assets to a draft, compares GitHub's SHA-256 digests with local values and then publishes. It stops on an existing release or draft. Leave previous published tags intact and ship fixes under a new version. Both builds are ad hoc signed and have not been notarized.
