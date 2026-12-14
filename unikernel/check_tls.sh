#!/usr/bin/env bash
# ============================================================
#  unikernel/check_tls.sh — does the image's TLS layout match what its
#  thread-pointer setup assumes?
#
#  Usage:  unikernel/check_tls.sh image.elf
#
#  The guest has no loader: boot/tls_guest*.c builds the main thread's
#  TLS block from three linker-script symbols (__tls_image_start,
#  __tls_image_end, __tls_memsz_end) and rounds to 64. The compiler and
#  the linker, meanwhile, address every __thread variable relative to
#  the PT_TLS segment the linker emitted. If the two disagree, the
#  lowest variables live OUTSIDE the block, on top of whatever comes
#  before it — which is exactly what happened when .tdata was empty:
#  .tbss began 0x30 bytes below __tls_image_start, a runtime counter
#  pointer shared its bytes with a neighbour, and a hypervisor writing
#  that neighbour (kvmclock) turned it into stray stores into .text.
#
#  So, from the image itself: the segment starts at __tls_image_start,
#  its memsz is __tls_memsz_end - __tls_image_start, and its alignment
#  is at most the 64 the setup rounds to. Any mismatch fails the build.
#
#  No readelf/nm on the machine: says so and passes (exit 0) — a
#  developer box without binutils builds; CI has them.
# ============================================================
set -uo pipefail
IMG="${1:?usage: check_tls.sh image.elf}"

RE=""; NM=""
for c in readelf llvm-readelf; do command -v "$c" >/dev/null 2>&1 && { RE="$c"; break; }; done
for c in nm llvm-nm; do command -v "$c" >/dev/null 2>&1 && { NM="$c"; break; }; done
if [ -z "$RE" ] || [ -z "$NM" ]; then
    echo "check_tls: SKIP (no readelf/nm here) — $IMG" >&2
    exit 0
fi

# Inspect first, and a failed inspection is a failure: an image readelf
# cannot read must not pass as "no TLS segment".
if ! phdrs=$("$RE" -lW "$IMG" 2>&1); then
    echo "check_tls: FAIL — $RE could not read $IMG:" >&2
    printf '%s\n' "$phdrs" | head -3 >&2
    exit 1
fi
seg=$(printf '%s\n' "$phdrs" | awk '$1 == "TLS" { print $3, $6, $NF; exit }')
if [ -z "$seg" ]; then
    exit 0                                  # no __thread at all: nothing to check
fi
read -r vaddr memsz align <<<"$seg"
sym() { "$NM" "$IMG" | awk -v s="$1" '$3 == s { print "0x" $1; exit }'; }
start=$(sym __tls_image_start)
mend=$(sym __tls_memsz_end)
if [ -z "$start" ] || [ -z "$mend" ]; then
    # A stripped image (the AArch64 and RISC-V links strip): no symbols
    # to compare against, but the link scripts put __tls_image_start at
    # a 64-byte boundary by construction, so a segment that does not
    # start on one is the bug above — .tbss below the symbol.
    fail=0
    if (( vaddr % 64 != 0 )); then
        printf 'check_tls: FAIL — PT_TLS starts at %#x, not on the 64-byte boundary __tls_image_start sits on\n' "$vaddr" >&2
        fail=1
    fi
    if (( align > 64 )); then
        printf 'check_tls: FAIL — PT_TLS alignment %#x exceeds the 64 the TLS setup rounds to\n' "$align" >&2
        fail=1
    fi
    exit $fail
fi

fail=0
if (( vaddr != start )); then
    printf 'check_tls: FAIL — PT_TLS starts at %#x but __tls_image_start is %#x\n' "$vaddr" "$start" >&2
    fail=1
fi
if (( memsz != mend - start )); then
    printf 'check_tls: FAIL — PT_TLS memsz is %#x but the symbols measure %#x\n' "$memsz" $((mend - start)) >&2
    fail=1
fi
if (( align > 64 )); then
    printf 'check_tls: FAIL — PT_TLS alignment %#x exceeds the 64 the TLS setup rounds to\n' "$align" >&2
    fail=1
fi
exit $fail
