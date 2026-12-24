#!/usr/bin/env bash
# ============================================================
#  unikernel/build_unikernel_riscv64.sh — build a NURL program into a
#  bootable RV64 kernel image for QEMU's `virt` machine.
#
#  Usage:  build_unikernel_riscv64.sh prog.nu [-o out.elf]
#              [--fs dir] [--disk] [--out-dir dir]
#
#  Everything above the bottom edge is the SAME code the x86_64 image
#  runs — runtime_core.c, runtime_bare.c, nolibc, the NURL program.
#  Exactly four files differ, and they are the ones that talk to the
#  machine:
#
#    boot/boot_riscv64.S       S-mode entry, hart parking, trap vector, FP, stacks
#    boot/platform_riscv64.c  16550 UART, Sv39 MMU, rdtime, SBI shutdown
#                             (and an honest refusal on entropy: this
#                             machine has no seed CSR)
#    boot/tls_guest_riscv64.c   the thread pointer (variant I, measured)
#    nolibc/setjmp_riscv64.S  panic/recover's callee-saved set
#
#  which is the whole point of the arrangement: a THIRD architecture is
#  a bottom edge, not a port of the system — and the device-tree walk
#  the AArch64 port wrote is now shared (boot/fdt.c) rather than
#  copied, because a copy is where two machines start disagreeing
#  about what the same tree says.
#
#  The cross toolchain is zig cc (already in the ecosystem's install and
#  in the playground image) targeting riscv64-freestanding-none. Same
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
OUTDIR="${NURL_UNIKERNEL_OUT:-$ROOT/build/unikernel-riscv64}"

while [ $# -gt 0 ]; do
    case "$1" in
        -o) OUT="$2"; shift 2 ;;
        --fs) FSDIR="$2"; shift 2 ;;
        --disk) DISK=1; shift ;;
        --out-dir) OUTDIR="$2"; shift 2 ;;
        *)  SRC="$1"; shift ;;
    esac
done
[ -n "$SRC" ] || {
    echo "usage: build_unikernel_riscv64.sh prog.nu [-o out.elf] [--fs dir] [--disk] [--out-dir dir]" >&2
    exit 2
}
[ -x "$ROOT/build/nurlc" ] || {
    echo "build_unikernel_riscv64.sh: $ROOT/build/nurlc not found — run ./build.sh first" >&2
    exit 2
}
command -v "$ZIG" >/dev/null 2>&1 || {
    echo "build_unikernel_riscv64.sh: no zig on PATH and none at ~/.nurl/zig/zig — set NURL_ZIG" >&2
    exit 2
}
if [ -n "$FSDIR" ] && [ ! -d "$FSDIR" ]; then
    echo "build_unikernel_riscv64.sh: --fs $FSDIR is not a directory" >&2
    exit 2
fi

# A cache of its OWN, one per architecture: the
# object filenames are identical across architectures (runtime_core.o,
# nl_string.o, boot.o…), so one directory shared by both builds means
# an x86 link can pick up RV64 objects — or, with the stamp saving
# it, both builds rebuilding everything on every alternation. The arch
# belongs in the cache's identity, not only in its stamp.
# The objects live in a subdirectory these scripts create and alone
# write: whatever else sits in the cache directory — an earlier
# layout, another tool's files — neither keeps the cache from being
# used nor is ever removed. Created owner-writable only, because who
# can write it decides whether an image may link it
# (unikernel/cache_trust.sh).
CACHE="${NURL_UNIKERNEL_CACHE_RISCV64:-$OUTDIR/cache}/objects"
mkdir -p "$OUTDIR"
( umask 022; mkdir -p "$CACHE" )
base="$(basename "${SRC%.nu}")"
OUT="${OUT:-$OUTDIR/$base.elf}"

# Two triples, deliberately. Compiling uses riscv64-linux-musl so the
# C files can #include <stdio.h> and friends — runtime_core.c does, and
# nolibc supplies the DEFINITIONS while some libc's headers supply the
# declarations. That is exactly what the x86_64 build does implicitly by
# using the host clang (host headers, nolibc objects); saying it out
# loud is the difference between the two scripts, not a difference in
# the model. Linking uses -nostdlib, so not one byte of musl is in the
# image — `nm` on the result proves it, and the gate checks.
TARGET=riscv64-linux-musl
# -mgeneral-regs-only is NOT set: the runtime uses floating point, and
# the boot code un-traps FP/SIMD before C runs. What IS set is the same
# freestanding discipline as x86 — no stack protector, no builtins that
# assume a libc.
#
# medany, not small: the guest is linked at 0x8020_0000 (the virt board
# puts RAM at 0x8000_0000), and RISC-V's medlow — which is what `small`
# means here — addresses globals with a bare `lui`, whose R_RISCV_HI20
# field is a SIGNED 20-bit value and so cannot reach past 0x7FFF_F800.
# medany emits `auipc`, PC-relative, and reaches anywhere. This said
# `small` until zig 0.16: LLVM 18 did not recognise the alias for RISC-V
# and left the PC-relative default in place, so the flag was inert and
# the build worked by accident. LLVM 21 honours it, medlow took effect,
# and every nolibc object failed to link with "R_RISCV_HI20 out of
# range". x86-64 and AArch64 keep `small` — it is the right model there.
KFLAGS="-target $TARGET -ffreestanding -fno-stack-protector -fno-builtin
        -mcmodel=medany -fno-pie -O2"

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
        "$NOLIBC"/setjmp_riscv64.S \
        "$BOOT"/platform_riscv64.c "$BOOT"/initfs.c "$BOOT"/pagealloc.c \
        "$BOOT"/nosys.c "$BOOT"/vfs.c "$BOOT"/vfs_disk.c "$BOOT"/fdt.c "$BOOT"/cmdenv.c "$BOOT"/virtio_rng.c \
        "$BOOT"/tls_guest_riscv64.c "$BOOT"/boot_riscv64.S \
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
    $ZIG cc $KFLAGS -c "$BOOT/platform_riscv64.c"  -o "$CACHE/platform.o"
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
    $ZIG cc $KFLAGS -c "$BOOT/virtio_rng.c"      -o "$CACHE/boot_virtio_rng.o"
    $ZIG cc $KFLAGS -c "$BOOT/tls_guest_riscv64.c" -o "$CACHE/tls_guest.o"
    $ZIG cc $KFLAGS -c "$BOOT/boot_riscv64.S"      -o "$CACHE/boot.o"
    $ZIG cc $KFLAGS -c "$NOLIBC/setjmp_riscv64.S" -o "$CACHE/nl_setjmp.o"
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
    "$ROOT/unikernel/compile_nu.sh" "$SRC" "$OUTDIR/$base.ll" "$OUTDIR"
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
# max-page-size=4096: lld's riscv64 default is 64 KiB, which pads every
# LOAD segment's file offset to a boundary this machine has no use for —
# the guest's own page tables use the 4 KiB granule. It cost 300 KB of
# padding in a 500 KB image. -S strips the debug info zig cc emits by
# default (another 80 KB), which a boot image cannot use: the fault
# handler reports registers, and the ELF a developer debugs is the one
# in the build directory, not the one the hypervisor loads.
$ZIG cc -target $TARGET -nostdlib -static -Wl,-T,"$BOOT/link_riscv64.ld" \
    -Wl,-e,_riscv_start -Wl,--build-id=none \
    -Wl,-z,max-page-size=4096 -Wl,-S \
    -o "$OUT" \
    "$CACHE/boot.o" "$OUTDIR/$base.o" \
    "$CACHE/runtime_core.o" "$CACHE/runtime_ctx.o" "$CACHE/runtime_bare.o" \
    "$CACHE/platform.o" "$CACHE/tls_guest.o" \
    "$CACHE/boot_initfs.o" "$CACHE/boot_pagealloc.o" "$CACHE/boot_nosys.o" "$CACHE/boot_vfs.o" \
    "$CACHE/boot_fdt.o" "$CACHE/boot_virtio_rng.o" "$CACHE/boot_cmdenv.o" \
    "$CACHE/cuda_stubs.o" "$CACHE/nvrtc_stubs.o" \
    "$OUTDIR/$base.initfs_data.o" \
    ${DISK:+"$CACHE/boot_vfs_disk.o"} \
    "${NL_LINK[@]}"

"$ROOT/unikernel/check_tls.sh" "$OUT" || { rm -f "$OUT"; exit 1; }
echo "built $OUT"
