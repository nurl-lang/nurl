# The NURL playground image

One container image with the **NURL** compiler, an HTTP API over it, a
browser playground and a Model Context Protocol (MCP) server. The server is a
NURL program, `nurlapi/main.nu`. The language:
[github.com/nurl-lang/nurl](https://github.com/nurl-lang/nurl).

The endpoints, the MCP tools, the build sandbox and the limits are described
in [`docs/PLAYGROUND.md`](../docs/PLAYGROUND.md).

## What's inside

- **`nurlc`**, the self-hosted compiler.
- **Toolchains** for every target:
  - Linux x86_64: `clang` + glibc, with sqlite
  - Linux musl (x86_64, AArch64, RISC-V64, static) and AArch64 glibc: `zig cc`
  - macOS x86_64 and ARM64: `zig cc`, libSystem only
  - Windows x86_64: `mingw-w64`
  - WebAssembly: WASI SDK, and `wasm-opt` for Asyncify
  - unikernel images (x86_64, AArch64) and the QEMU that boots them
- The stdlib, the examples, the compiler tests, the grammar, the README and
  roadmap, `docs/`, and `formal/` (the proof's prose and probe table).

## Quick start

```bash
docker build -f nurlapi/Dockerfile -t nurl-api:dev .    # from the repository root
docker run --rm -p 8000:8000 nurl-api:dev
```

- <http://localhost:8000/> — playground
- <http://localhost:8000/docs> — Swagger UI
- <http://localhost:8000/health> — liveness probe
- <http://localhost:8000/mcp> — MCP endpoint

`./nurlapi.sh` does the same with a few options. `./nurlapi.sh bind` compiles
the server locally and runs it in the existing image with the checkout
mounted, for work on the server.

## Build a binary via HTTP

The reply is JSON; `/build_wasm` carries the module as base64:

```bash
curl -s -X POST http://localhost:8000/build_wasm \
  -H 'Content-Type: application/json' \
  -d '{"source":"@ main → i { ^ 0 }\n"}' \
  | jq -r .wasm_base64 | base64 -d > main.wasm
nwasm run main.wasm      # or any WASI runtime
```

## MCP client config

```json
{
  "mcpServers": {
    "nurl": {
      "url": "http://localhost:8000/mcp",
      "transport": "streamable-http"
    }
  }
}
```

## Image details

| | |
|---|---|
| **Base image** | `debian:bookworm-slim` |
| **Server binary** | `/app/nurlapi` |
| **Exposed port** | `8000` |
| **Liveness probe** | `GET /health` (the image has no Docker `HEALTHCHECK`) |
| **Supported arch** | `linux/amd64` |
| **WASI SDK** | 24.0 |
| **clang** | 23.1.5 (LLVM release, `tools/install-llvm.sh`) |
| **Zig** | 0.17.1 |

## Environment variables

The ones an operator sets. `nurlapi/main.nu` reads more, mostly paths (search
for `env_var_or`).

| Var | Default | Purpose |
|---|---|---|
| `NURL_PORT` | `8000` | Port the server listens on |
| `NURL_PUBLIC_URL` | the request's host | Base URL in download links |
| `NURL_OUTPUT_DIR` | `/app/output` | Where builds and artifacts are written |
| `NURL_OUTPUT_TTL_SECS` | `3600` | Lifetime of an artifact |
| `NURL_OUTPUT_MAX_BUILDS` | `512` | Most builds kept |
| `NURL_BUILDS_PER_MIN` | `20` | Builds per client address and minute |
| `NURL_MCP_PER_MIN` | `120` | MCP calls per client address and minute |
| `NURL_COMPILE_SLOTS` | `4` | Compiles that run at once |
| `NURL_COMPILE_TIMEOUT_SECS` | `120` | Time limit of a build tool |
| `NURL_MAX_BUILD_BODY` | `8388608` | Largest build request, in bytes |
| `NURL_PLAYGROUND_MAX_NESTING` | `200` | Nesting limit of a program |
| `NURL_WORKERS` | `16` | Requests served at once |
| `NURL_ALLOW_RUN` | off | `1`: `run=true` executes built programs, unsandboxed |
| `NURL_SANDBOX` | `auto` | Build sandbox: `auto`, `required`, `off` |

## Tests

`./nurlapi/e2e_local.sh` builds the server from the checkout and drives it
end to end, without Docker.
