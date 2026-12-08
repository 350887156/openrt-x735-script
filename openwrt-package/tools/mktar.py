#!/usr/bin/env python3
"""mktar.py - create a clean .tar.gz without host metadata.

macOS bsdtar pollutes archives with AppleDouble (._*) members and pax
headers that busybox tar (used by opkg) cannot parse. This packer uses
Python's tarfile module with fixed uid/gid/uname/gname/mtime so the
output is byte-clean and deterministic.

Usage: mktar.py output.tar.gz basedir [member ...]
Members are relative paths under basedir; default: everything (".").
"""

import os
import sys
import tarfile


def add_dir(tf, basedir, rel):
    if rel in ('.', './'):
        rel = ''
    full = os.path.join(basedir, rel)
    for root, dirs, files in os.walk(full):
        dirs.sort()
        for name in sorted(dirs + files):
            if name.startswith('._'):
                continue
            path = os.path.join(root, name)
            arc = os.path.relpath(path, basedir)
            if arc == '.':
                continue
            ti = tf.gettarinfo(path, arcname=arc)
            ti.uid = 0
            ti.gid = 0
            ti.uname = 'root'
            ti.gname = 'root'
            ti.mtime = 0
            if tf.format == tarfile.GNU_FORMAT:
                ti.type = tarfile.DIRTYPE if os.path.isdir(path) else ti.type
            if os.path.isdir(path):
                ti.mode = 0o755
                tf.addfile(ti)
            elif os.path.islink(path):
                tf.addfile(ti)
            else:
                ti.mode = 0o755 if os.access(path, os.X_OK) else 0o644
                with open(path, 'rb') as f:
                    tf.addfile(ti, f)


def main():
    if len(sys.argv) < 3:
        sys.stderr.write('Usage: %s out.tar.gz basedir [member ...]\n' % sys.argv[0])
        return 1

    out, basedir = sys.argv[1], sys.argv[2]
    members = sys.argv[3:] or ['.']

    with tarfile.open(out, 'w:gz', format=tarfile.GNU_FORMAT) as tf:
        for m in members:
            full = os.path.join(basedir, m)
            if os.path.isdir(full):
                add_dir(tf, basedir, m)
            else:
                ti = tf.gettarinfo(full, arcname=m)
                ti.uid = 0
                ti.gid = 0
                ti.uname = 'root'
                ti.gname = 'root'
                ti.mtime = 0
                ti.mode = 0o755 if os.access(full, os.X_OK) else 0o644
                with open(full, 'rb') as f:
                    tf.addfile(ti, f)

    return 0


if __name__ == '__main__':
    sys.exit(main())
