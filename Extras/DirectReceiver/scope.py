"""Insert the same admission policy in the pinned control and video listeners."""
from pathlib import Path
import sys

def insert(file, anchor, before):
    path = Path(sys.argv[1]) / file
    text = path.read_text()
    if text.count(anchor) != 1:
        raise RuntimeError(f'Unexpected version of {file}')
    path.write_text(text.replace(anchor, before + '\n' + anchor))

insert('httpd.c', '    local_saddrlen = sizeof(local_saddr);', '''
    extern int direct_accept(int, int);
    if (!direct_accept(fd, 0)) { CLOSESOCKET(fd); return 0; }''')
insert('raop_rtp_mirror.c', "            // We're calling recv", '''
            extern int direct_accept(int, int);
            if (!direct_accept(stream_fd, 1)) {
                CLOSESOCKET(stream_fd);
                stream_fd = -1;
                continue;
            }''')
