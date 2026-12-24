#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# Build nurl-cert (packages/nurl-cert), the certificate tool the toolchain
# ships, with the same driver as every NURL program. The package's sources
# import each other from its own directory, so it is built from there.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
mkdir -p "$ROOT_DIR/build"
cd "$ROOT_DIR/packages/nurl-cert"
exec "$ROOT_DIR/nurl.sh" -O2 src/main.nu "$ROOT_DIR/build/nurl-cert"
