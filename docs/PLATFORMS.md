# Platforms

Two axes: where compiled NURL programs **run** (codegen targets) and where
the **toolchain itself** builds and runs (host platforms).

A tier says what continuous integration verifies:

- **Tier 1 — CI-tested.** Built, bootstrapped, and tested in CI.
- **Tier 2 — CI-built, untested.** A release artifact is produced and its
  bootstrap fixed point verified in CI, but the test corpus does not run on
  that platform.
- **Tier 3 — cross-compile target / best effort.** Code paths exist; nothing
  in CI gates them.

When each job runs is in [`BUILDING.md`](BUILDING.md#continuous-integration).

## Host platforms (where the toolchain runs)

| Host | Tier | What is verified | Install |
|---|---|---|---|
| Linux x86_64 (glibc ≥ 2.28) | **1** | `build.sh` bootstrap fixed point + full corpus + examples gate + the sanitizer corpus + peak-RSS, symbol-collision and leak gates; release artifact smoke-tested | `install.sh` |
| FreeBSD x86_64 | **1** | build + bootstrap + full corpus on a FreeBSD 14.2 VM in CI, before a change lands; the *release* artifact is best-effort (`continue-on-error`) | `install.sh` |
| Linux ARM64 (glibc) | **2** | release workflow builds natively on an ARM64 runner (`--no-tests`) and smoke-tests a hello-world | `install.sh` |
| Windows x86_64 | **1** | `windows-tests` runs `build.bat` — bootstrap fixed point + the Windows golden corpus (`run_tests.ps1`) — in the merge queue, on the commit that lands, and on a PR labelled `ci:windows`; the release job builds with `--no-tests` and smoke-tests | `install.ps1` |
| macOS ARM64 (Apple Silicon) | **1** | `macos-tests` runs `./build.sh` — bootstrap fixed point + the full corpus, against the **same** goldens as Linux — on every push to `main`, on every PR labelled `ci:macos`, and on every release tag (the release waits for it), plus the `nurl.sh` driver end to end and the examples gate. Tested on GitHub's `macos-15` image. Requires Homebrew LLVM ([`BUILDING.md`](BUILDING.md#prerequisites)). No release artifact; the installer refuses Darwin | build from source |
| macOS x86_64 (Intel) | **3** | no CI; the code paths are those of ARM64 with another codegen backend | build from source |
| Alpine / musl | **3** | build from source only. The shipped Linux archives are glibc-linked and do **not** load under musl | build from source |

On **Windows**, building a program works with no Visual Studio and no
LLVM: the archive bundles a `zig cc`, and carries a MinGW-ABI runtime
object (`stdlib\runtime.mingw.o`) for it alongside the MSVC one that a
system clang uses, because the two ABIs cannot share an object.

A program that does **async socket I/O** — a fiber waiting on a socket,
which is how `packages/http`'s servers and every `*_async` network call
run — needs **Windows build 20348 or later: Windows 11 or Windows Server
2022**. The fiber runtime's I/O readiness is the netpoller, which on
Windows is an I/O completion port fed by `ProcessSocketNotifications`,
and Windows 10 does not have that call ([`ASYNC.md`](ASYNC.md)). Every
program still starts on Windows 10, and fibers, timers, sleeps, channels and blocking
socket I/O work there; the first socket wait from a fiber panics with a
message that says so.

Every Windows program NURL links speaks **UTF-8** to the OS, as NURL
strings are: the runtime object carries an application manifest whose
`activeCodePage` is UTF-8, so a program's argv, its environment and every
file name it opens or lists are UTF-8 on all three Windows toolchains. That
takes **Windows 10 version 1903** or later; an older Windows ignores the setting and the process keeps its ANSI code page.

The same manifest says that a program takes **paths of more than 260
characters** (`longPathAware`), nurlc and the other tools included. Windows
gives them to such a program where the machine allows it: Windows 10 version
1607 or later with `LongPathsEnabled` set to 1 under
`HKLM\SYSTEM\CurrentControlSet\Control\FileSystem`. Without that setting such a
path is not found, as in any other program.

The third Windows toolchain is the distro `mingw-w64`
(`x86_64-w64-mingw32-gcc`), which the hosted playground's `/build_windows`
cross-compiles with. It targets the older `msvcrt.dll`, not UCRT, and mingw
pulls in the whole runtime object, so one UCRT-only call in the runtime stops
every program from linking there. `tools/check_mingw_cross.sh` compiles
`stdlib/runtime.c` for that target and links a trivial `main` against it;
`ci.yml` runs it.

**Real GPU compute** is MSVC-ABI only, because the libraries it needs are MSVC
import libs (`cuda.lib` / `nvrtc.lib` from a CUDA Toolkit). Under the bundled zig a
program using `packages/gpu` still builds and runs — it falls through to
the driverless stubs and reports the CPU backend. For GPU compute on the
device, build with a system clang.

A **canvas** window (`stdlib/ext/canvas.nu`) needs nothing installed on
Windows, under clang and under zig alike, and on Linux and the BSDs the
`libX11` of the desktop, which the program loads when it opens a window. A
toolchain built where SDL2's headers are uses SDL2 instead (under clang), and
macOS has only that one.

The shipped `nurlc` / `nurlpkg` binaries link **libc only**, and so does a
program that uses no optional FFI library (they are linked `--as-needed`).
The `nurl.sh` wrapper is POSIX `sh`. Linux archives are relinked against a
glibc 2.28 floor (`tools/relink-toolchain-portable.sh`), and the runtime they
link into your programs is compiled against it (`build.sh`).

## Codegen targets (where compiled programs run)

The compiler emits LLVM IR and delegates native codegen to `clang`, so any
target clang supports is reachable in principle. NURL's IR carries no target
triple, so a single `zig cc --target=` (or `clang --target=`) drives every
cross build. Linux x86_64 and Windows x86_64 are built by the local build
scripts; the rest are produced through the [`nurlapi/`](../nurlapi/)
container's cross-compile endpoints (see [`PLAYGROUND.md`](PLAYGROUND.md)).

| Target | Backend | Tier | Notes |
|---|---|---|---|
| Linux x86_64 | LLVM | 1 | primary target — `build.sh` + full corpus |
| Windows x86_64 | LLVM (mingw-w64) | 1 | separate Windows goldens (`compiler/tests/outputs-windows/`); run by the `windows-tests` workflow |
| macOS x86_64 | LLVM + zig cc | 3 | `POST /build_macos`; Mach-O links only libSystem (no Apple SDK). Runs on Apple Silicon via Rosetta 2. canvas/audio not supported |
| macOS ARM64 | LLVM + zig cc | 3 | `POST /build_target` (`target=macos-arm64`) — native Apple Silicon Mach-O, links only libSystem. Unsigned: clear quarantine before running |
| WebAssembly | wasm32-wasi | 3 | via the `nurlapi/` container (WASI SDK 24.0); browser execution via `browser_wasi_shim`. The self-hosting compiler itself also builds to wasm — see [`PLAYGROUND.md`](PLAYGROUND.md) |
| Linux ARM64 / RISC-V64 | LLVM + zig cc | 3 | `POST /build_target` — fully-static `musl` ELFs (`linux-arm64-musl`, `linux-riscv64-musl`) or dynamic glibc (`linux-arm64-gnu`) |
| Unikernel x86_64 | LLVM + unikernel nolibc | 1 | the program **boots as its own kernel** — PVH ELF for QEMU microvm, Firecracker and cloud-hypervisor. CI runs the corpus with no libc, and a guest gate that boots a subset of it, the device demos, faults, servers answering the host and FAT and ext4 disks. `POST /build_unikernel` in the playground. The same image runs on Unikraft Cloud (`packages/ukcloud`; its end-to-end test is not in CI, because it needs an account). See [`unikernel/README.md`](../unikernel/README.md) |
| Unikernel AArch64 / RISC-V64 | LLVM + zig cc + unikernel nolibc | 1 | QEMU `virt`; AArch64 also emits a flat `Image` for Firecracker / cloud-hypervisor (those need an ARM64 host). A QEMU gate per architecture runs in CI: corpus programs, device demos, faults and an HTTP server. AArch64 via `POST /build_unikernel` `arch` |
| ESP32 | LLVM: `llc` for RISC-V, Espressif's esp-clang for Xtensa | 3 | bare metal and ESP-IDF projects in [`examples/esp32/`](../examples/esp32/README.md) |

Unsigned macOS binaries: clear the Gatekeeper quarantine attribute with
`xattr -d com.apple.quarantine <bin>` before running.


