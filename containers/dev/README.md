# The NURL dev container

Everything needed to build the compiler, run the gates, boot the unikernel,
deploy the Workers and drive a coding agent, without installing any of it on
the host.

```bash
./containers/dev/run.sh            # builds on first use, then drops you in a shell
./containers/dev/run.sh claude     # straight into the agent
./containers/dev/run.sh ./build.sh # one-shot command, then exit
```

The repo is bind-mounted at `/work`, owned by your host uid, so edits go
both ways and nothing in the container can leave a root-owned file behind.

## Why this is not `containers/ci`

`containers/ci/Dockerfile` is the CI environment: what the Linux jobs'
steps need and nothing more, pinned by dated tag in `ci.yml`. A convenience
package added for a human must not change what CI tests.

This image holds the same set and adds the ecosystem toolchains, the
debuggers, an editor, `git`, `gh`, and Claude Code.

## What is in it

| Area | Tools |
|---|---|
| Compiler | `clang` 23.1.5 with `lld`, compiler-rt (ASan/UBSan), `clang-format`, `clang-tidy` and the `llvm-*` tools — LLVM's own release via `tools/install-llvm.sh`, as in CI; plus `gdb`, `valgrind`, `strace`, `ltrace` |
| Cross / freestanding | `zig` 0.17 at `/opt/zig`, `qemu-system-{x86,arm,misc}`, `cloud-hypervisor`, `grub-{pc,efi-amd64}-bin`, `xorriso`, `mtools`, `dosfstools`, `qemu-utils` |
| FFI dev libs | `libssl`, `libcurl`, `libsqlite3`, `libpq`, `libzstd`, `zlib` |
| Ecosystem web | Node 24, `pnpm` (corepack), `wrangler` |
| Scripting / gates | Python 3.12 + `numpy` + `xxhash` + `venv`, `shellcheck`, `jq`, `openssl`, `minisign` |
| Benchmarks | Rust 1.97 (`rustc`/`cargo`), Node, Python, for the comparisons in `bench/` |
| Protocol debugging | `psql`, `redis-cli`, `sqlite3`, `socat`, `nc`, `dig` |
| Differential oracles | `busybox` (for `packages/nurlbox`), GNU coreutils, `openssl`, `zstd` |
| Everyday | `git`, `git-lfs`, `gh`, `ripgrep`, `fd`, `tmux`, `vim`, `nano`, `htop`, `tree`, `rsync`, `less`, `xxd`, `column`, `uuidgen` |
| Agent | Claude Code (`claude`) |

**Not** in it:

* **A GPU stack.** No CUDA, no ROCm, no `nvidia-container-toolkit`. The
  GPU packages (`packages/gpukit`, `packages/onnx`, …) are developed
  against a real device on the host.
* **PyTorch / tiktoken / onnxruntime.** Several GB for the reference tests
  of a few packages. `python3-venv` is installed, so:

  ```bash
  python3 -m venv ~/.cache/venv-ml && ~/.cache/venv-ml/bin/pip install torch numpy
  ```

* **The Docker CLI.** `dockerpush.sh` and the playground image build on
  the host; mount `/var/run/docker.sock` yourself if you want that here.

## Size, and how to shrink it

The image is around 4–5 GB. Three blocks can be left out with a build ARG:

```bash
docker build --build-context tools=tools \
    --build-arg INCLUDE_RUST=0 \
    --build-arg INCLUDE_QEMU_CROSS=0 \
    --build-arg INCLUDE_WRANGLER=0 \
    -t nurllang/dev:slim containers/dev
```

| ARG | Cost | What you lose |
|---|---|---|
| `INCLUDE_RUST` | ~700 MB | the `bench/*.rs` comparison programs |
| `INCLUDE_QEMU_CROSS` | ~900 MB | booting the aarch64 / riscv64 unikernel targets (x86 still works) |
| `INCLUDE_WRANGLER` | ~150 MB | a preinstalled Cloudflare CLI (`npx wrangler` still works, online) |

## State, credentials and the agent

Nothing secret is baked into the image. `run.sh` forwards what it finds
on the host and keeps mutable state in named volumes, which survive
`docker rm`:

| Volume | Mounted at | Holds |
|---|---|---|
| `nurl-dev-claude` | `~/.claude` | agent auth + session state |
| `nurl-dev-state` | `~/.local/state` | shell history |
| `nurl-dev-cache` | `~/.cache` | npm / pip / cargo download caches |
| `nurl-dev-nurl` | `~/.nurl` | an installed NURL toolchain |

Forwarded from the host when present: `~/.gitconfig` (read-only),
`~/.ssh` (read-only), `$SSH_AUTH_SOCK`, `$ANTHROPIC_API_KEY`, and a
GitHub token taken from `$GH_TOKEN`, `$GITHUB_TOKEN` or `gh auth token`.

Claude Code starts logged out. Either run `claude` and `/login` once —
the volume keeps it — or copy the host's credentials in on first run:

```bash
./containers/dev/run.sh --seed-claude claude
```

`/dev/kvm` is passed through when the host exposes it. Without it QEMU falls
back to TCG, which is much slower.

## First run inside

```bash
./build.sh                 # bootstrap the compiler + run the corpus
./check.sh stdlib/std/fs.nu # syntax and type check of one file
```

`build.sh` does *not* run `tools/check_stdlib_symbols.sh`,
`tools/check_nolibc_symbols.sh` or `tools/check_examples.sh`; run those
before pushing.

The image has zig at `/opt/zig/zig`, on `PATH`, where the unikernel's cross
builds find it. It does not set `NURL_ZIG`, so `nurl.sh` builds with the
system clang; set it for one command to build a program with zig:

```bash
NURL_ZIG=/opt/zig/zig ./nurl.sh examples/fizzbuzz.nu
```

## VS Code / Codespaces

`.devcontainer/devcontainer.json` builds the same Dockerfile and mounts the
same volumes, so a login done through either path is visible to the other.
Use "Reopen in Container".

## Rebuilding

```bash
./containers/dev/run.sh --build     # rebuild, reusing layers
./containers/dev/run.sh --rebuild   # --no-cache
```

Claude Code is the last layer, so updating it rebuilds one small layer.
