#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 albertjunkim
"""A `docker export` stream (stdin) as the root file system tarball of the
Arch image (OUT, gzip), for tools/prepare-rootfs.sh: without what docker
puts into every container (/.dockerenv, the bind-mount targets /etc/hosts,
/etc/hostname and /etc/resolv.conf, prepare-rootfs.sh's /kw mounts) and
without the contents of the API file systems and scratch directories (/dev,
/proc, /sys, /run, /tmp), whose directories stay. Names lose any leading
"./" or "/"; everything else (owners, modes, times, links) is as exported.

    docker export NAME | python3 -I export-filter.py OUT.tar.gz
"""
import sys
import tarfile

DROP = {".dockerenv", "etc/hosts", "etc/hostname", "etc/resolv.conf", "kw"}
EMPTY = ("dev", "proc", "sys", "run", "tmp")


def norm(name):
    while name.startswith("./"):
        name = name[2:]
    name = name.lstrip("/")
    return "" if name == "." else name.rstrip("/")


def keep(name):
    if name in DROP or name.startswith("kw/"):
        return False
    return not any(name.startswith(d + "/") for d in EMPTY)


def main():
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    n = 0
    with tarfile.open(fileobj=sys.stdin.buffer, mode="r|") as src, \
            tarfile.open(sys.argv[1], "w:gz", format=tarfile.PAX_FORMAT, compresslevel=6) as out:
        for m in src:
            name = norm(m.name)
            if not name or not keep(name):
                continue
            m.name = name
            if m.islnk():
                m.linkname = norm(m.linkname)
            out.addfile(m, src.extractfile(m) if m.isreg() else None)
            n += 1
    if n < 1000:
        raise SystemExit(f"export-filter: only {n} entries: not a root file system")


main()
