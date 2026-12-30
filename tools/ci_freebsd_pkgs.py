#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Fetch FreeBSD packages, and what they need, on a machine that is not FreeBSD.

    tools/ci_freebsd_pkgs.py ABI DIR NAME...      (ABI: FreeBSD:14:amd64)

CI runs the tests in a FreeBSD VM. There `pkg install` first makes a database
of the repository's 39,000 packages, a minute and a half of one processor in
every VM, to install eight. This reads the repository's catalogue where the VM
runs, takes the named packages and all they depend on from it, checks each
against the catalogue's BLAKE2 sum, and writes them to DIR as
NNN-NAME.pkg, a package after everything it needs. In the VM:

    export IGNORE_OSVERSION=yes     # packages of a later 14.x than the VM's
    for p in DIR/*.pkg; do n=${p##*/}; n=${n#*-}
        pkg info -e "${n%.pkg}" || pkg add "$p"; done
"""
import concurrent.futures
import hashlib
import json
import os
import subprocess
import sys
import urllib.parse

ZBASE32 = "ybndrfg8ejkmcpqxot1uwisza345h769"


def pkg_sum(data):
    """pkg's checksum type 2: BLAKE2b-512 in z-base-32, low bits first."""
    n = int.from_bytes(hashlib.blake2b(data).digest(), "little")
    return "2$" + "".join(ZBASE32[(n >> i) & 31] for i in range(0, 512, 5))


def in_order(catalogue, names):
    """The named packages and their dependencies, each after what it needs."""
    done, out = set(), []

    def visit(name):
        if name in done:
            return
        done.add(name)
        if name not in catalogue:
            sys.exit(f"ci_freebsd_pkgs: the repository has no package {name}")
        for dep in sorted(catalogue[name].get("deps", {})):
            visit(dep)
        out.append(catalogue[name])
    for name in names:
        visit(name)
    return out


def get(url):
    return subprocess.run(["curl", "-fsSL", "--retry", "8", "--retry-all-errors", "--retry-max-time", "300", url],
                          check=True, stdout=subprocess.PIPE).stdout


def main(argv):
    if len(argv) < 3:
        sys.exit(__doc__)
    abi, dest, names = argv[0], argv[1], argv[2:]
    base = f"https://pkg.freebsd.org/{abi}/latest/"
    listing = subprocess.run(["tar", "--zstd", "-xOf", "-", "packagesite.yaml"], check=True,
                             input=get(base + "packagesite.pkg"), stdout=subprocess.PIPE).stdout
    # (JSON, one package a line)
    catalogue = {p["name"]: p for p in map(json.loads, listing.splitlines())}
    os.makedirs(dest, exist_ok=True)

    def fetch(numbered):
        i, p = numbered
        data = get(base + urllib.parse.quote(p["repopath"]))
        if len(data) != p["pkgsize"] or pkg_sum(data) != p["sum"]:
            sys.exit(f"ci_freebsd_pkgs: {p['repopath']} is not what the catalogue lists")
        with open(os.path.join(dest, f"{i:03d}-{p['name']}.pkg"), "wb") as f:
            f.write(data)
        return f"{p['name']} {p['version']} ({len(data) // 1024} KB)"

    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        for line in pool.map(fetch, enumerate(in_order(catalogue, names))):
            print(line)


if __name__ == "__main__":
    main(sys.argv[1:])
