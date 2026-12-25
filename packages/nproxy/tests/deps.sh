#!/usr/bin/env bash
# packages/nproxy/tests/deps.sh DIR — the packages nproxy needs, linked into
# DIR/deps from beside it: what `nurlpkg install` lays out from the registry.
# nproxy is built from DIR then.
set -euo pipefail
PACKAGES="$(cd "$(dirname "$0")/../.." && pwd)"
mkdir -p "$1/deps"
ln -sfn "$PACKAGES/otel" "$1/deps/otel"
ln -sfn "$PACKAGES/http-client" "$1/deps/http-client"
ln -sfn "$PACKAGES/gRPC" "$1/deps/grpc"
