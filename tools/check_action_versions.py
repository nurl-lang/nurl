#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Every workflow uses a release of its actions that runs on a current Node.

GitHub writes a deprecation notice on each job that uses an older one. A
branch made before the actions were moved brings one back without a conflict.

    tools/check_action_versions.py          # exit 1 and a line for each
"""
import glob
import re
import sys

# The first major version of each that runs on Node 24.
FIRST = {
    "actions/cache": 5, "actions/checkout": 5, "actions/download-artifact": 7, "actions/github-script": 8,
    "actions/setup-node": 5, "actions/upload-artifact": 6, "docker/build-push-action": 7, "docker/login-action": 4,
    "docker/setup-buildx-action": 4, "dorny/paths-filter": 4, "pnpm/action-setup": 5, "softprops/action-gh-release": 3,
}


def main():
    old = 0
    for path in sorted(glob.glob(".github/**/*.y*ml", recursive=True)):
        with open(path, encoding="utf-8") as f:
            for n, line in enumerate(f, 1):
                m = re.match(r"\s*(?:-\s+)?uses:\s*[\"']?([\w-]+/[\w-]+)[\w/-]*@v(\d+)", line)
                if m and int(m[2]) < FIRST.get(m[1], 0):
                    print(f"{path}:{n}: {m[1]}@v{m[2]} runs on a Node that GitHub has deprecated: use v{FIRST[m[1]]} or later")
                    old = 1
    if not old:
        print("action versions: OK")
    return old


if __name__ == "__main__":
    sys.exit(main())
