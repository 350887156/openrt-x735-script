#!/usr/bin/env python3
"""mkar.py - create an OpenWrt ipk (GNU-style ar archive).

Members are written with GNU-style names ("name/") and padded to an even
offset, exactly like the ar tool shipped with OpenWrt buildroots, which
is what opkg's parser expects.

Usage: mkar.py output.ipk debian-binary control.tar.gz data.tar.gz
"""

import sys


def ar_header(name: str, size: int) -> bytes:
    # GNU style: name followed by '/' then space padding
    nm = (name + '/').ljust(16)[:16].encode()
    hdr = (
        nm
        + b'0'.ljust(12)          # mtime
        + b'0'.ljust(6)           # uid
        + b'0'.ljust(6)           # gid
        + b'100644'.ljust(8)      # mode
        + ('%o' % size).encode().ljust(10)  # size (octal, per ar spec)
        + b'`\n'                  # header magic
    )
    assert len(hdr) == 60, len(hdr)
    return hdr


def main():
    if len(sys.argv) < 4:
        sys.stderr.write('Usage: %s out.ipk debian-binary control.tar.gz data.tar.gz\n' % sys.argv[0])
        return 1

    out_path, members = sys.argv[1], sys.argv[2:]

    with open(out_path, 'wb') as out:
        out.write(b'!<arch>\n')
        for path in members:
            data = open(path, 'rb').read()
            name = path.rsplit('/', 1)[-1]
            out.write(ar_header(name, len(data)))
            out.write(data)
            if len(data) % 2:
                out.write(b'\n')

    return 0


if __name__ == '__main__':
    sys.exit(main())
