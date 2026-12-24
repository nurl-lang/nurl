#!/usr/bin/env bash
# ============================================================
#  unikernel/build_unikernel_arm64.sh — build a NURL program into a
#  bootable AArch64 kernel image for QEMU's `virt` machine.
#
#  Usage:  build_unikernel_arm64.sh prog.nu [-o out.elf]
#              [--fs dir] [--disk] [--out-dir dir]
#
#  Everything above the bottom edge is the SAME code the x86_64 image
#  runs — runtime_core.c, runtime_bare.c, nolibc, the NURL program.
#  Exactly four files differ, and they are the ones that talk to the
#  machine:
#
#    boot/boot_arm64.S        EL2→EL1, FP/SIMD, vectors, stacks, .bss
#    boot/platform_arm64.c    PL011, device tree, MMU, generic timer,
#                             RNDR, PSCI shutdown
#    boot/tls_guest_arm64.c   the thread pointer (variant I, measured)
#    nolibc/setjmp_aarch64.S  panic/recover's callee-saved set
#
#  which is the whole point of the arrangement: a second architecture
#  is a bottom edge, not a port of the system.
#
#  The cross toolchain is zig cc (already in the ecosystem's install and
#  in the playground image) targeting aarch64-freestanding-none. Same
#  --out-dir / cache contract as the x86_64 script, and the cache is
#  keyed separately so both architectures can be built side by side.
# ============================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BOOT="$ROOT/unikernel/boot"
NOLIBC="$ROOT/unikernel/nolibc"
ZIG="${NURL_ZIG:-${ZIG:-zig}}"
command -v "$ZIG" >/dev/null 2>&1 || ZIG="$HOME/.nurl/zig/zig"
SRC=""
OUT=""
FSDIR=""
# Whether the image carries a filesystem for a block device. Opt-in,
# because the disk layer is NURL a program with no disk should not pay
# for — and because a machine that was not given a disk and a machine
# told to ignore one should behave identically.
DISK=""
# The name the compiler's diagnostics give the program (--name). Default:
# its path. A build service that stages the source in a scratch directory
# passes the caller's own file name, so an error reads `main.nu:6:` rather
# than naming the scratch directory.
NAME=""
OUTDIR="${NURL_UNIKERNEL_OUT:-$ROOT/build/unikernel-arm64}"

while [ $# -gt 0 ]; do
    case "$1" in
        -o) OUT="$2"; shift 2 ;;
        --fs) FSDIR="$2"; shift 2 ;;
        --disk) DISK=1; shift ;;
        --out-dir) OUTDIR="$2"; shift 2 ;;
        --name) NAME="$2"; shift 2 ;;
        *)  SRC="$1"; shift ;;
    esac
done
[ -n "$SRC" ] || {
    echo "usage: build_unikernel_arm64.sh prog.nu [-o out.elf] [--fs dir] [--disk] [--out-dir dir] [--name file.nu]" >&2
    exit 2
}
[ -x "$ROOT/build/nurlc" ] || {
    echo "build_unikernel_arm64.sh: $ROOT/build/nurlc not found — run ./build.sh first" >&2
    exit 2
}
command -v "$ZIG" >/dev/null 2>&1 || {
    echo "build_unikernel_arm64.sh: no zig on PATH and none at ~/.nurl/zig/zig — set NURL_ZIG" >&2
    exit 2
}
if [ -n "$FSDIR" ] && [ ! -d "$FSDIR" ]; then
    echo "build_unikernel_arm64.sh: --fs $FSDIR is not a directory" >&2
    exit 2
fi

# A cache of its OWN, and deliberately not NURL_UNIKERNEL_CACHE: the
# object filenames are identical across architectures (runtime_core.o,
# nl_string.o, boot.o…), so one directory shared by both builds means
# an x86 link can pick up AArch64 objects — or, with the stamp saving
# it, both builds rebuilding everything on every alternation. The arch
# belongs in the cache's identity, not only in its stamp.
# The objects live in a subdirectory these scripts create and alone
# write: whatever else sits in the cache directory — an earlier
# layout, another tool's files — neither keeps the cache from being
# used nor is ever removed. Created owner-writable only, because who
# can write it decides whether an image may link it
# (unikernel/cache_trust.sh).
CACHE="${NURL_UNIKERNEL_CACHE_ARM64:-$OUTDIR/cache}/objects"
mkdir -p "$OUTDIR"
( umask 022; mkdir -p "$CACHE" )
base="$(basename "${SRC%.nu}")"
OUT="${OUT:-$OUTDIR/$base.elf}"

# Two triples, deliberately. Compiling uses aarch64-linux-musl so the
# C files can #include <stdio.h> and friends — runtime_core.c does, and
# nolibc supplies the DEFINITIONS while some libc's headers supply the
# declarations. That is exactly what the x86_64 build does implicitly by
# using the host clang (host headers, nolibc objects); saying it out
# loud is the difference between the two scripts, not a difference in
# the model. Linking uses -nostdlib, so not one byte of musl is in the
# image — `nm` on the result proves it, and the gate checks.
TARGET=aarch64-linux-musl
# -mgeneral-regs-only is NOT set: the runtime uses floating point, and
# the boot code un-traps FP/SIMD before C runs. What IS set is the same
# freestanding discipline as x86 — no stack protector, no builtins that
# assume a libc, small code model to match the linker script's single
# 2 MiB-aligned load address.
KFLAGS="-target $TARGET -ffreestanding -fno-stack-protector -fno-builtin
        -mcmodel=small -fno-pie -O2"

# nolibc's C sources, and every nolibc object the link takes — named,
# never globbed: `nl_*.o` linked whatever else sat in the cache, so one
# object planted there would have gone into every image built after.
NL_SRCS="string malloc stdio dtoa math misc"
NL_OBJS=""
for f in $NL_SRCS setjmp; do NL_OBJS="$NL_OBJS nl_$f.o"; done

cache_inputs() {
    printf '%s\n' \
        "$ROOT/stdlib/runtime_core.c" "$ROOT/stdlib/runtime_ctx.c" \
        "$ROOT/unikernel/runtime_bare.c" \
        "$ROOT"/stdlib/nurl_find.h "$ROOT"/stdlib/nurl_detmath.h "$ROOT"/stdlib/nurl_pow5_table.h \
        "$ROOT"/stdlib/nurl_rctx.h "$ROOT"/stdlib/runtime_context.c "$ROOT"/stdlib/runtime_locked.c \
        "$NOLIBC"/nolibc.h "$NOLIBC"/math_tables.h \
        "$NOLIBC"/string.c "$NOLIBC"/malloc.c "$NOLIBC"/stdio.c \
        "$NOLIBC"/dtoa.c "$NOLIBC"/math.c "$NOLIBC"/misc.c \
        "$NOLIBC"/setjmp_aarch64.S \
        "$BOOT"/platform_arm64.c "$BOOT"/initfs.c "$BOOT"/pagealloc.c \
        "$BOOT"/nosys.c "$BOOT"/vfs.c "$BOOT"/vfs_disk.c "$BOOT"/fdt.c "$BOOT"/cmdenv.c \
        "$BOOT"/tls_guest_arm64.c "$BOOT"/boot_arm64.S \
        "$ROOT/stdlib/cuda_stubs.c" "$ROOT/stdlib/nvrtc_stubs.c" \
        "$ROOT/unikernel/cache_trust.sh" "${BASH_SOURCE[0]}"
}

cache_build() {
    # shellcheck disable=SC2086
    $ZIG cc $KFLAGS -c "$ROOT/stdlib/runtime_core.c" -o "$CACHE/runtime_core.o"
    $ZIG cc $KFLAGS -c "$ROOT/stdlib/runtime_ctx.c"  -o "$CACHE/runtime_ctx.o"
    $ZIG cc $KFLAGS -c "$ROOT/unikernel/runtime_bare.c" -o "$CACHE/runtime_bare.o"
    for f in $NL_SRCS; do
        $ZIG cc $KFLAGS -c "$NOLIBC/$f.c" -o "$CACHE/nl_$f.o"
    done
    $ZIG cc $KFLAGS -c "$BOOT/platform_arm64.c"  -o "$CACHE/platform.o"
    $ZIG cc $KFLAGS -c "$BOOT/initfs.c"          -o "$CACHE/boot_initfs.o"
    $ZIG cc $KFLAGS -c "$BOOT/pagealloc.c"       -o "$CACHE/boot_pagealloc.o"
    $ZIG cc $KFLAGS -c "$BOOT/nosys.c"           -o "$CACHE/boot_nosys.o"
    $ZIG cc $KFLAGS -c "$BOOT/vfs.c"           -o "$CACHE/boot_vfs.o"
    $ZIG cc $KFLAGS -c "$BOOT/vfs_disk.c"      -o "$CACHE/boot_vfs_disk.o"
    # CUDA/NVRTC driver-API stubs — the same no-GPU answers nurl.sh links
    # on a host with no NVIDIA driver (see build_unikernel.sh).
    $ZIG cc $KFLAGS -c "$ROOT/stdlib/cuda_stubs.c"  -o "$CACHE/cuda_stubs.o"
    $ZIG cc $KFLAGS -c "$ROOT/stdlib/nvrtc_stubs.c" -o "$CACHE/nvrtc_stubs.o"
    $ZIG cc $KFLAGS -c "$BOOT/fdt.c"             -o "$CACHE/boot_fdt.o"
    $ZIG cc $KFLAGS -c "$BOOT/cmdenv.c"          -o "$CACHE/boot_cmdenv.o"
    $ZIG cc $KFLAGS -c "$BOOT/tls_guest_arm64.c" -o "$CACHE/tls_guest.o"
    $ZIG cc $KFLAGS -c "$BOOT/boot_arm64.S"      -o "$CACHE/boot.o"
    $ZIG cc $KFLAGS -c "$NOLIBC/setjmp_aarch64.S" -o "$CACHE/nl_setjmp.o"
}

stamp="$CACHE/stamp"
want_key="ZIG=$ZIG KFLAGS=$(echo $KFLAGS)"
cache_fresh() {
    [ -f "$stamp" ] && [ "$(head -1 "$stamp" 2>/dev/null)" = "$want_key" ] || return 1
    while IFS= read -r f; do
        [ "$f" -nt "$stamp" ] && return 1
    done < <(cache_inputs)
    return 0
}
# Fresh says the objects match their sources; trusted says only the
# principals who can already rewrite this script can have put them
# there (unikernel/cache_trust.sh has the rule, and why no checksum
# can stand in for it). The image links a cache only when both hold.
# One this build can write and whose directory passes is rebuilt in
# place under the lock when it falls short — the old files removed
# first, so every object is a new file with an owner-only mode — and
# checked again. One it cannot write is used as it stands or not at
# all: the playground ships its cache warm, root's and read-only.
# Whatever leaves no cache to link — that cache gone stale under a
# newer bind-mounted toolchain, a cache the server user can write —
# the objects are compiled into this build's own private directory.
. "$ROOT/unikernel/cache_trust.sh"
uk_trust_init "${BASH_SOURCE[0]}" || {
    echo "${0##*/}: cannot read the ownership of its own path" >&2
    exit 2
}
uk_private_dir "$OUTDIR" || exit 2
cache_ok() { uk_cache_trusted "$CACHE" && cache_fresh; }
if ! cache_ok && [ -w "$CACHE" ] && uk_dir_trusted "$CACHE"; then
    (
        flock 9
        if ! cache_ok; then
            umask 022
            rm -f -- "$CACHE"/*.o "$stamp" 2>/dev/null || true
            cache_build
            printf '%s\n' "$want_key" > "$stamp"
        fi
    ) 9>"$CACHE/.lock"
    cache_ok || echo "${0##*/}: note: $CACHE holds an entry that is not an" \
        "owner-only regular file, so it is not linked; building privately" >&2
fi
if ! cache_ok; then
    CACHE="$UK_PRIVATE/objs"
    mkdir "$CACHE"
    ( umask 022; cache_build )
fi
NL_LINK=()
for o in $NL_OBJS; do NL_LINK+=("$CACHE/$o"); done

# The program. compile_nu.sh links in the NURL socket layer when `nm`
# says the program needs it; NURL_NM points it at a cross-capable nm so
# the measurement is made on THIS architecture's object.
NURL_NETDEV="$ROOT/unikernel/net/netdev_virtio.nu" \
NURL_DISK="$DISK" \
NURL_BLKDEV="$ROOT/unikernel/fs/blkdev_virtio.nu" \
NURL_TARGET_CC="$ZIG cc -target $TARGET" \
    "$ROOT/unikernel/compile_nu.sh" "$SRC" "$OUTDIR/$base.ll" "$OUTDIR" ${NAME:+"$NAME"}
# shellcheck disable=SC2086
$ZIG cc $KFLAGS -Wno-override-module -c "$OUTDIR/$base.ll" -o "$OUTDIR/$base.o"

: > "$OUTDIR/$base.initfs.tar"
if [ -n "$FSDIR" ]; then
    # ustar: a path it cannot hold is an error here, never a truncated
    # name in the image (boot/initfs.c reads prefix + name); hard links
    # become their own copies (the archive reader serves regular files).
    tar --format=ustar --hard-dereference -cf "$OUTDIR/$base.initfs.tar" -C "$FSDIR" .
fi
# The archive becomes an object with two symbols around it. `ld -r -b
# binary` is x86-only output; the portable spelling is a tiny .S that
# .incbin's the file, which also lets the symbols be named directly
# instead of renamed afterwards.
cat > "$OUTDIR/$base.initfs.S" <<EOF
    .section .rodata
    .globl nurl_initfs_start
    .globl nurl_initfs_end
    .align 8
nurl_initfs_start:
    .incbin "$OUTDIR/$base.initfs.tar"
nurl_initfs_end:
    .section .note.GNU-stack, "", %progbits
EOF
# shellcheck disable=SC2086
$ZIG cc $KFLAGS -c "$OUTDIR/$base.initfs.S" -o "$OUTDIR/$base.initfs_data.o"

# shellcheck disable=SC2086
# -Wl,-e: zig cc hands the linker its own default entry (_start) after
# our script, and lld's "cannot find entry symbol _start" left the ELF
# header's entry point at ZERO — an image QEMU would jump to address 0
# for. The script's ENTRY() is still there and still right; this makes
# the command line agree with it.
# max-page-size=4096: lld's aarch64 default is 64 KiB, which pads every
# LOAD segment's file offset to a boundary this machine has no use for —
# the guest's own page tables use the 4 KiB granule. It cost 300 KB of
# padding in a 500 KB image. -S strips the debug info zig cc emits by
# default (another 80 KB), which a boot image cannot use: the fault
# handler reports registers, and the ELF a developer debugs is the one
# in the build directory, not the one the hypervisor loads.
$ZIG cc -target $TARGET -nostdlib -static -Wl,-T,"$BOOT/link_arm64.ld" \
    -Wl,-e,_arm64_start -Wl,--build-id=none \
    -Wl,-z,max-page-size=4096 -Wl,-S \
    -o "$OUT" \
    "$CACHE/boot.o" "$OUTDIR/$base.o" \
    "$CACHE/runtime_core.o" "$CACHE/runtime_ctx.o" "$CACHE/runtime_bare.o" \
    "$CACHE/platform.o" "$CACHE/tls_guest.o" \
    "$CACHE/boot_initfs.o" "$CACHE/boot_pagealloc.o" "$CACHE/boot_nosys.o" "$CACHE/boot_vfs.o" \
    "$CACHE/boot_fdt.o" "$CACHE/boot_cmdenv.o" "$CACHE/cuda_stubs.o" "$CACHE/nvrtc_stubs.o" \
    "$OUTDIR/$base.initfs_data.o" \
    ${DISK:+"$CACHE/boot_vfs_disk.o"} \
    "${NL_LINK[@]}"
"$ROOT/unikernel/check_tls.sh" "$OUT" || { rm -f "$OUT"; exit 1; }

# ── the flat Image, beside the ELF ───────────────────────────────
#
# Two containers, one program. QEMU's virt board loads the ELF with
# -kernel; Firecracker and cloud-hypervisor take a flat `Image` on this
# architecture — the format a Linux arm64 kernel ships in — and
# `boot/boot_arm64.S` puts that format's 64-byte header at offset 0, so
# the same build answers both. `code0` is a branch over the header, so
# a loader that jumps to offset 0 and an ELF loader that jumps to the
# entry point arrive at the same instruction.
OBJCOPY="${NURL_OBJCOPY:-}"
if [ -z "$OBJCOPY" ]; then
    for c in llvm-objcopy llvm-objcopy-16 aarch64-linux-gnu-objcopy; do
        command -v "$c" >/dev/null 2>&1 && { OBJCOPY="$c"; break; }
    done
fi
if [ -n "$OBJCOPY" ]; then
    "$OBJCOPY" -O binary "$OUT" "${OUT%.elf}.Image"
    echo "built $OUT and ${OUT%.elf}.Image"
else
    # Plain binutils objcopy is built per-target and usually cannot read
    # a foreign ELF; saying so beats writing a file that is not an image.
    echo "built $OUT (no llvm-objcopy — skipped the flat Image; set NURL_OBJCOPY)" >&2
fi
