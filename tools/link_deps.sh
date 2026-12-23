#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/link_deps.sh — make a package's deps/ from this checkout.
#
#  A package imports what it depends on as `deps/<name>/…`, and deps/ is
#  what nurlpkg fills at install time; it is not in git. A script that
#  builds a package straight from the checkout calls this first: every
#  `path = "…"` dependency of the manifest, and theirs in turn, becomes a
#  link under the package's deps/. What is there already stays.
#
#  Usage:
#    tools/link_deps.sh PACKAGE_DIR
#    ( cd PACKAGE_DIR && ../../nurl.sh src/main.nu OUT )
# ============================================================
set -euo pipefail
PKG="$(cd "${1:?usage: tools/link_deps.sh PACKAGE_DIR}" && pwd)"

# link DIR — the dependencies DIR's manifest names, into PKG/deps
link() {
    local dir="$1" name rel at
    while IFS=$'\t' read -r name rel; do
        [ -n "$name" ] || continue
        case "$rel" in /*) ;; *) rel="$dir/$rel" ;; esac
        at="$(cd "$rel" && pwd)"
        mkdir -p "$PKG/deps"
        [ -e "$PKG/deps/$name" ] || ln -sfn "$at" "$PKG/deps/$name"
        link "$at"
    done < <(sed -n '/^\[dependencies\]/,/^\[/s/^\([A-Za-z0-9_-]*\) *= *{.*path *= *"\([^"]*\)".*/\1\t\2/p' "$dir/nurl.toml")
}
link "$PKG"
