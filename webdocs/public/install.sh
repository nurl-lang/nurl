#!/usr/bin/env sh
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  get-nurl.sh — one-line installer for the NURL toolchain.
#
#  Detects your OS/arch, downloads the matching release archive from
#  GitHub Releases, verifies its SHA-256, and unpacks the relocatable
#  toolchain into $NURL_HOME (default ~/.nurl). Then add ~/.nurl/bin to
#  PATH (the installer prints the exact line).
#
#  Usage:
#    curl -fsSL https://nurl-lang.org/install.sh | sh
#    curl -fsSL https://nurl-lang.org/install.sh | sh -s -- --version v0.1.0
#
#  Env:
#    NURL_HOME              install prefix (default ~/.nurl)
#    NURL_VERSION           release tag to install (default: latest)
#    NURL_NO_MODIFY_PATH    set to 1 to never touch shell rc files / prompt
#    NURL_INSTALL_INSECURE  set to 1 (or pass --insecure) to install even when
#                           the download can't be checksum-verified. OFF by
#                           default: a missing checksum file or a missing
#                           sha256 tool ABORTS the install rather than
#                           silently trusting unverified bytes.
#    NURL_TAKE_OVER         the runs this one takes the prefix over from: only
#                           what an installer that refused to start says here,
#                           and only once you know that the other is gone.
#
#  POSIX sh — no bashisms; works under dash/ash/busybox.
# ============================================================
set -eu

REPO="nurl-lang/nurl"
PREFIX="${NURL_HOME:-$HOME/.nurl}"
VERSION="${NURL_VERSION:-}"
INSECURE="${NURL_INSTALL_INSECURE:-0}"

err() { printf 'error: %s\n' "$*" >&2; exit 1; }
info() { printf '%s\n' "$*" >&2; }
have() { command -v "$1" >/dev/null 2>&1; }

# ── Args ───────────────────────────────────────────────────────────────
while [ $# -gt 0 ]; do
    case "$1" in
        --version) VERSION="${2:-}"; shift 2 ;;
        --version=*) VERSION="${1#--version=}"; shift ;;
        --prefix) PREFIX="${2:-}"; shift 2 ;;
        --prefix=*) PREFIX="${1#--prefix=}"; shift ;;
        --insecure) INSECURE=1; shift ;;
        -h|--help)
            sed -n '5,22p' "$0" 2>/dev/null | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) err "unknown argument: $1 (try --help)" ;;
    esac
done

# ── Detect target triple ───────────────────────────────────────────────
os="$(uname -s)"
arch="$(uname -m)"
case "$arch" in
    x86_64|amd64)  cpu="x86_64" ;;
    aarch64|arm64) cpu="arm64" ;;
    *) cpu="" ;;
esac
case "$os" in
    Linux)
        case "$cpu" in
            x86_64) target="linux-x86_64-glibc" ;;
            arm64)  target="linux-arm64-glibc" ;;
            *) err "unsupported Linux architecture '$arch'." ;;
        esac ;;
    FreeBSD)
        case "$cpu" in
            x86_64) target="freebsd-x86_64" ;;
            *) err "FreeBSD packages are published for x86_64 only (got '$arch'); build from source (see README)." ;;
        esac ;;
    Darwin) err "macOS packages are not published yet; build from source (see README)." ;;
    *) err "unsupported OS '$os'. On Windows use the PowerShell installer (install.ps1)." ;;
esac

# ── Downloader ─────────────────────────────────────────────────────────
# Every fetch is tried three times: GitHub answers an occasional 5xx for a
# release asset (seen right after a release was published — `nurl upgrade`
# failed with a 500 while the same URL downloaded fine moments later).
if have curl; then
    dl1() { curl -fsSL "$1" -o "$2"; }
    dl_stdout1() { curl -fsSL "$1"; }
elif have wget; then
    dl1() { wget -qO "$2" "$1"; }
    dl_stdout1() { wget -qO- "$1"; }
else
    err "need curl or wget on PATH."
fi
dl() {
    dl1 "$1" "$2" && return 0
    sleep 2; dl1 "$1" "$2" && return 0
    sleep 5; dl1 "$1" "$2"
}
dl_stdout() {
    dl_stdout1 "$1" && return 0
    sleep 2; dl_stdout1 "$1" && return 0
    sleep 5; dl_stdout1 "$1"
}

# ── Resolve version (latest release tag if unset) ──────────────────────
# "latest" is read from github.com's releases/latest redirect: its Location
# names the tag (…/releases/tag/vX.Y.Z), and it is not under the REST API's
# rate limit. The API allows 60 unauthenticated requests an hour per IP and
# answers 403 past that, and CI runners, cloud sandboxes and NAT gateways
# share their IP: an install there used to die on the 403, after retries
# that only spent more of the quota. The API is now the fallback, asked
# once, for when the redirect names no tag.
latest_from_redirect() {
    if have curl; then
        curl -fsSI "https://github.com/$REPO/releases/latest" 2>/dev/null
    else
        wget -S --spider "https://github.com/$REPO/releases/latest" 2>&1
    fi | tr -d '\r' \
       | sed -n 's|^ *[Ll]ocation: *[^ ]*/releases/tag/\([^/?[:space:]]*\).*|\1|p' | tail -n1
}
latest_from_api() {
    dl_stdout1 "https://api.github.com/repos/$REPO/releases/latest" 2>/dev/null \
        | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -n1
}
is_tag() { case "$1" in v[0-9]*) return 0 ;; *) return 1 ;; esac; }
if [ -z "$VERSION" ]; then
    info "resolving latest release…"
    VERSION="$(latest_from_redirect)"
    is_tag "$VERSION" || VERSION="$(latest_from_api)"
    is_tag "$VERSION" || err "could not determine the latest release tag: neither github.com/$REPO/releases/latest nor the GitHub API (which answers 403 when this IP is over its rate limit) named one. Pass a tag instead: --version vX.Y.Z (or NURL_VERSION=vX.Y.Z); the tags are listed at https://github.com/$REPO/releases."
fi

archive="nurl-${VERSION}-${target}.tar.gz"
# $NURL_INSTALL_BASE overrides the download base (internal mirror / test).
base="${NURL_INSTALL_BASE:-https://github.com/$REPO/releases/download/$VERSION}"

# ── Download + verify ──────────────────────────────────────────────────
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
info "downloading $archive ($VERSION)…"
dl "$base/$archive" "$tmp/$archive" || err "download failed: $base/$archive"

# Verification is fail-CLOSED: anything that stops us confirming the bytes
# match the published SHA-256 aborts, unless the user set --insecure /
# NURL_INSTALL_INSECURE=1. (Note: the checksum comes from the same release, so
# it defends against a corrupted/truncated download — not against a compromised
# release. Detached signatures would close that; tracked separately.)
insecure_or_die() {
    if [ "$INSECURE" = 1 ]; then
        info "warning: $1 — continuing anyway (--insecure)."
    else
        err "$1. Refusing to install unverified bytes; re-run with --insecure to override."
    fi
}
if dl "$base/$archive.sha256" "$tmp/$archive.sha256" 2>/dev/null; then
    info "verifying checksum…"
    want="$(awk '{print $1}' "$tmp/$archive.sha256")"
    [ -n "$want" ] || insecure_or_die "the published checksum file is empty or malformed"
    if have sha256sum; then
        got="$(sha256sum "$tmp/$archive" | awk '{print $1}')"
    elif have shasum; then
        got="$(shasum -a 256 "$tmp/$archive" | awk '{print $1}')"
    else
        got=""
        insecure_or_die "no sha256sum/shasum on PATH to verify the download"
    fi
    if [ -n "$got" ] && [ -n "$want" ] && [ "$got" != "$want" ]; then
        err "checksum mismatch (expected $want, got $got) — refusing to install."
    fi
else
    insecure_or_die "no checksum file published for $VERSION ($archive.sha256)"
fi

# ── Signature (defense-in-depth beyond the same-release checksum) ──────
# The pinned release public key. A minisign signature proves the archive was
# produced by the holder of the release key, which a same-release checksum
# can't. If minisign is available we verify fail-closed; if it isn't, we do
# NOT force an install of it — the checksum + HTTPS remain the root of trust,
# exactly as with rustup/deno. (nurl's own pure-NURL verifier — stdlib
# minisign.nu — covers the package layer, where nurl is already present.)
MINISIGN_PUB="RWQT5WWtjTnEyaYAG5X4HKCRtb7rFT5psjJVGB5Q9kVQBI71F5jfPWUf"
if have minisign; then
    if dl "$base/$archive.minisig" "$tmp/$archive.minisig" 2>/dev/null; then
        info "verifying signature…"
        minisign -Vm "$tmp/$archive" -P "$MINISIGN_PUB" >/dev/null 2>&1 \
            || err "signature verification FAILED — refusing to install."
        info "signature OK"
    else
        insecure_or_die "no signature (.minisig) published for $VERSION, and minisign is available to check it"
    fi
else
    info "note: minisign not installed — skipping signature check (checksum + HTTPS enforced)."
fi

# ── Unpack (the archive has a top-level nurl/ dir) ─────────────────────
# Guard the destructive wipe: never delete $HOME, /, or a directory that
# isn't ours. Only clear an empty dir or a prior NURL install (has bin/nurl).
case "$PREFIX" in
    ""|/|"$HOME"|"$HOME"/) err "refusing to install into '$PREFIX' — set NURL_HOME to a dedicated directory (e.g. ~/.nurl)." ;;
esac
# An upgrade must not destroy USER state living in the same prefix:
#   credentials          the registry publish token (nurlpkg login)
#   models/              the model cache (hub / nurllama — tens of GB)
#   share/               assets of tools installed via nurlpkg
#   bin/<other tools>    programs installed via nurlpkg install
# Wiping the whole prefix (as this did) silently logged the user out and
# removed every installed tool. Only the toolchain's OWN paths are replaced —
# the shipped binaries, build/, stdlib/, docs/, zig/, formal/, libexec/, the shims.
# Those directories are replaced wholesale so a file deleted upstream cannot
# linger; everything else in the prefix is left alone.
#
# $work is this script's own directory in the prefix, there while a run is at
# work and after one that was stopped. In it a run has run.<id>/ with the new
# toolchain (nurl/) and what it replaced (old/); and owner.<id>, an empty file,
# says that the run <id> wants the prefix or has it.
work="${PREFIX:?}/.nurl-install"
there() { [ -e "$1" ] || [ -L "$1" ]; } # (a link, whether or not its target is)
# Is the prefix ours by what else is in it, the toolchain or nothing?
is_install() {
    [ -x "$PREFIX/bin/nurl" ] || [ -x "$PREFIX/bin/nurlc" ] \
        || [ -z "$(ls -A "$PREFIX" 2>/dev/null | grep -vx '\.nurl-install')" ]
}
# The runs an owner's file is there of, one <id> a line.
owners() {
    for o in "$work"/owner.[0-9]*.*; do
        if [ -f "$o" ] && [ ! -L "$o" ] && [ ! -s "$o" ]; then printf '%s\n' "${o##*/owner.}"; fi
    done
}
was_stopped() { [ -d "$work" ] && [ ! -L "$work" ] && [ -n "$(owners)" ]; }
if [ -e "$PREFIX" ]; then
    # (A run that was stopped left $work: this one ends the job.)
    if is_install || was_stopped; then
        :
    else
        err "'$PREFIX' exists, is not empty, and is not a NURL install (no bin/nurl) — refusing to overwrite it. Remove it yourself or set NURL_HOME to a fresh path."
    fi
fi
info "installing to $PREFIX…"
mkdir -p "$PREFIX"

# Unpack into a staging directory INSIDE the prefix, check the result, and only
# then touch the installed tree. The order used to be the other way round: the
# old toolchain was deleted first and tar wrote over the hole, so an extraction
# that stopped part-way — a full disk, a killed terminal — left a prefix with
# no compiler in it, and only a successful re-run repaired that. Staging first
# means every failure up to the last moment leaves the existing install intact,
# and the destructive window is a handful of renames on one filesystem rather
# than the length of an extraction.
# A run's <id> is <process>.<machine>.<boot>.<container>.<name>: a process number
# says which process it is with the three after it (as numbers; 0: not known).
number() { cksum | cut -d' ' -f1; }
# (The machine is one by its id and its name: images of containers share ids.)
machine_id() { cat /etc/machine-id || cat /var/lib/dbus/machine-id || sysctl -n kern.hostuuid || sysctl -n kern.uuid; }
here=0
if [ -n "$(machine_id 2>/dev/null)" ]; then here="$({ machine_id; uname -n; } 2>/dev/null | number)"; fi
here="$here.$({ cat /proc/sys/kernel/random/boot_id || sysctl -n kern.bootsessionuuid || sysctl -n kern.boot_id || echo 0; } 2>/dev/null | number)"
here="$here.$({ readlink /proc/self/ns/pid || echo 0; } 2>/dev/null | number)"
me="$$.$here.${tmp##*/}"
run="${work:?}/run.$me"
new="$run/nurl"
old="$run/old"
claim="" # our <id>, once our owner.<id> is there
turn=""  # …and the prefix is ours
swapped=""
made_bin=""
# It is inside the prefix, so it must be cleaned up on every exit path, not
# just this one — extend the trap that already owns $tmp. A swap that failed on
# the way is taken back first: what went in goes back to the staging directory,
# and what was there is there again.
#
# $swapped has a line for each path begun: its name where something was there,
# +name where nothing was. What is in $old is whole (switch_path), so it goes
# back whatever has come in its place, half a copy too; and what is not in
# $old was not touched yet.
undo_swap() {
    printf '%s' "$swapped" | {
        rc=0
        while IFS= read -r rel; do
            at="$PREFIX/${rel#+}"
            back="$new/${rel#+}"
            case "$rel" in
                +*)
                    there "$at" || continue
                    if there "$back"; then rm -rf "${at:?}" || rc=1
                    else mv "$at" "$back" || rc=1; fi
                    ;;
                *)
                    there "$old/$rel" || continue
                    # (still the one file under both names: it never left)
                    if [ ! -L "$at" ] && [ "$old/$rel" -ef "$at" ]; then continue; fi
                    if [ -L "$at" ]; then rm -f "$at"
                    elif [ -d "$at" ]; then { ! there "$back" && mv "$at" "$back"; } || { rc=1; continue; }
                    fi
                    mv -f "$old/$rel" "$at" || rc=1
                    ;;
            esac
        done
        exit $rc
    }
}
cleanup() {
    # (Once begun it is not broken off: a second Ctrl-C would stop it with the
    # prefix half put back, and nobody told.)
    trap '' HUP INT TERM
    # (The prefix first: nothing that fails here may end the shell before it.)
    if [ -n "$swapped" ] && ! undo_swap; then
        # (The only copy there is: it stays, and so does $work, that says the
        # prefix is ours.)
        info "files of the old toolchain could not be put back, and are kept in $old — run the installer again." || true
        rm -rf "$tmp" || true
        return
    fi
    rm -rf "$tmp" || true
    if [ -z "$turn" ]; then
        # (Never ours: only what says that we wanted it is taken back.)
        [ -z "$claim" ] || rm -f "$work/owner.$claim" || true
        rmdir "$work" 2>/dev/null || true
        return 0
    fi
    rm -rf "${run:?}" || true
    [ -z "$made_bin" ] || rmdir "${PREFIX:?}/bin" 2>/dev/null || true
    # (What a run before this one kept is still needed, and so is $work; and
    # so it is where nothing else says whose the prefix is.)
    is_install || return 0
    for r in "$work"/run.*; do if there "$r"; then return 0; fi; done
    leave_prefix
}
# One run at a time: two that swap the same paths would each put aside, and
# back, what the other brought. A run says first that it wants the prefix, by a
# file of its own, and has it once it sees no other's whose process lives: of
# two that both live, the one that said so later sees the other's. What a run
# that was stopped left of itself, at whatever point, is in nobody's way.
#
# May run $1 be alive? ($who: its process.) One of another machine or container
# may: only its own can tell.
lives() {
    IFS=. read -r pid machine boot container rest <<ID
$1
ID
    who="process $pid"
    case " ${NURL_TAKE_OVER:-} " in *" $1 "*) return 1 ;; esac
    [ "$machine.$boot.$container" != "$here" ] || {
        [ "$pid" != "$$" ] || return 1
        # (kill says no of another user's process too.)
        kill -0 "$pid" 2>/dev/null || [ -d "/proc/$pid" ] \
            || { [ ! -d "/proc/$$" ] && ps -p "$pid" > /dev/null 2>&1; }
        return
    }
    # (Of this machine, before it was started again: gone.)
    if [ "$machine" = "${here%%.*}" ] && [ "$machine" != 0 ] && [ -n "$rest" ]; then
        at="${here#*.}"
        [ "$boot" = "${at%%.*}" ] || return 1
    fi
    who="process $pid of another machine or container"
}
# Is another's there that lives ($other, $who)? With "first", only one that goes
# before ours: it has begun its work, or its name is the lesser.
other_lives() {
    while IFS= read -r other; do
        [ -n "$other" ] && [ "$other" != "$claim" ] && lives "$other" || continue
        [ "${1:-}" = first ] || return 0
        ! there "$work/run.$other" || return 0
        [ "$(printf '%s\n%s\n' "$other" "$claim" | LC_ALL=C sort | head -n1)" = "$claim" ] || return 0
    done <<OWNERS
$(owners)
OWNERS
    return 1
}
busy() { err "another installer ($who) is at work in $PREFIX. If you know that it is gone, run this again with NURL_TAKE_OVER='${NURL_TAKE_OVER:+$NURL_TAKE_OVER }$other' in the environment."; }
take_prefix() {
    tries=0
    while [ -z "$claim" ]; do
        mkdir "$work" 2>/dev/null || true
        if there "$work" && { [ -L "$work" ] || [ ! -d "$work" ]; }; then
            err "$work is not this installer's: move it away and run the installer again. Nothing in $PREFIX was replaced."
        fi
        # (A run's first file there is its owner's, and that goes last.)
        inside="$(ls -A "$work" 2>/dev/null)" || inside=""
        if [ -n "$inside" ] && [ -z "$(owners)" ]; then
            # (Or a run ended between the two and took its own away. What is
            # somebody else's is there still.)
            [ "$inside" = "$(ls -A "$work" 2>/dev/null)" ] || continue
            err "$work holds files that are not this installer's: move it away and run the installer again. Nothing in $PREFIX was replaced."
        fi
        ! other_lives || busy
        # (A run that ends may delete $work between the two.)
        if (: > "$work/owner.$me") 2>/dev/null; then
            claim="$me"
        else
            tries=$((tries + 1))
            [ "$tries" -lt 5 ] || err "cannot write in $work. Nothing in $PREFIX was replaced."
            sleep 1
        fi
    done
    # Of those that came at once one waits for the others to give way.
    tries=0
    while other_lives; do
        ! other_lives first || busy
        tries=$((tries + 1))
        [ "$tries" -lt 10 ] || busy
        sleep 1
    done
    turn=1
}
# The turn given up. Nothing but what runs make is deleted: while the prefix is
# ours, their directories and the files of those that were stopped, then our
# file, and last $work, unless another run has its file there. Where somebody's
# files are in $work, our file stays: the next run knows by it that $work is ours.
leave_prefix() {
    rm -rf "$work"/run.* || return 1
    while IFS= read -r o; do
        if [ -z "$o" ] || [ "$o" = "$claim" ] || lives "$o"; then continue; fi
        rm -f "$work/owner.$o" || return 1
    done <<OWNERS
$(owners)
OWNERS
    if [ -z "$(ls -A "$work" | grep -v '^owner\.[0-9]')" ]; then rm -f "$work/owner.$claim" || return 1; fi
    claim=""
    turn=""
    rmdir "$work" 2>/dev/null || true
    return 0
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
take_prefix
mkdir -p "$new" "$old/bin" || err "cannot create the staging directory $run"
tar xzf "$tmp/$archive" -C "$new" --strip-components=1 \
    || err "unpacking $archive failed — the existing install in $PREFIX was not touched."

# Completeness is checked on the STAGED tree, before anything is removed.
[ -x "$new/bin/nurl" ] || err "the downloaded archive looks incomplete (no bin/nurl) — the existing install in $PREFIX was not touched."

# ── Smoke-test: the shipped binaries must at least *load* ───────────────
# The toolchain binaries are built to depend on libc only, so this should
# always pass. But if a future build regresses and ships a binary with a
# stray shared-library dependency (the original failure was a stray
# libpq.so.5 NEEDED entry that stopped `nurlpkg install` dead on a box with
# no Postgres client), catch it HERE with an actionable message instead of
# letting the user hit a cryptic dynamic-loader error at first use.
#
# On the staged tree, so before the swap: a toolchain that cannot start here
# replaces nothing, and what a run that was stopped kept is still there.
smoke() {
    bin="$1"
    [ -x "$bin" ] || return 0
    # Any argument works — the dynamic loader resolves all NEEDED libraries
    # before main() runs, so a missing .so surfaces regardless of CLI args.
    rc=0
    out="$("$bin" --version 2>&1)" || rc=$?
    # glibc ld.so: "error while loading shared libraries: libX.so.N: cannot open…"
    # FreeBSD rtld:  Shared object "libX.so.N" not found, required by "nurlc"
    # Whatever the words, 127 (no loader, or no library) and 126 (not a program
    # for this machine) say that it did not run.
    case "$rc:$out" in
        126:* | 127:* | *"error while loading shared libraries"* | *"cannot open shared object"* | *"Shared object"*"not found"*)
            lib="$(printf '%s\n' "$out" | sed -n 's/.*\(lib[A-Za-z0-9._+-]*\.so[.0-9]*\).*/\1/p' | head -n1)"
            info ""
            info "ERROR: $(basename "$bin") cannot start here${lib:+ — missing shared library: $lib}"
            info "$out"
            info ""
            info "Nothing was replaced in $PREFIX."
            if [ -n "$lib" ]; then
                info "Install the missing library with your package manager, then re-run this installer:"
                info "    Debian/Ubuntu:  sudo apt-get install -y <package that provides $lib>"
                info "    Fedora/RHEL:    sudo dnf install -y     <package that provides $lib>"
                info "    Alpine:         sudo apk add            <package that provides $lib>"
                info "    FreeBSD:        sudo pkg install -y     <package that provides $lib>"
            fi
            info ""
            info "Please also report this at https://github.com/nurl-lang/nurl/issues —"
            info "the shipped toolchain is meant to need only libc."
            exit 1
            ;;
    esac
}
smoke "$new/build/nurlc"
smoke "$new/build/nurlpkg"
smoke "$new/build/nurl-cert"

# Now the swap. Directories are replaced wholesale so a file deleted upstream
# cannot linger; bin/ is merged file by file, because it also holds programs
# the user installed with `nurlpkg install`.
#
# It is renames alone: what was there goes aside, to $old, and is
# deleted after the last of them (zig/ alone is 20 000 files, seconds a closed
# terminal could fall in). A file is replaced in one step, with no moment when
# it is missing.
#
# Replacing a RUNNING binary is fine on POSIX (the kernel keeps the inode
# alive for the running process), which is what makes `nurl upgrade` —
# nurlpkg upgrading the very tree it is executing from — safe here. The
# Windows installer has to work around the same case differently.
#
# (bin/ may be on another file system, or on one with no hard links: a file is
# copied there, and has its name in $old once it is whole.)
switch_path() {
    if there "$PREFIX/$1"; then
        swapped="$swapped$1
"
        if [ -L "$PREFIX/$1" ] || [ -d "$PREFIX/$1" ]; then
            mv "$PREFIX/$1" "$old/$1"
        else
            ln "$PREFIX/$1" "$old/$1" 2>/dev/null \
                || { cp -p "$PREFIX/$1" "$old/.part" && mv "$old/.part" "$old/$1"; }
        fi
    else
        swapped="$swapped+$1
"
    fi
    mv -f "$new/$1" "$PREFIX/$1"
}
# A directory where the toolchain has a file is somebody's own.
for f in "$new"/* "$new"/.[!.]* "$new/bin/"*; do
    [ -f "$f" ] || continue
    f="$PREFIX/${f#"$new"/}"
    if [ -d "$f" ] && [ ! -L "$f" ]; then
        err "$f is a directory, and the toolchain has a file of that name: move it away and run the installer again. Nothing in $PREFIX was replaced."
    fi
done
[ -d "$PREFIX/bin" ] || { mkdir "$PREFIX/bin"; made_bin=1; }
# Everything the archive ships at the top level — stdlib/, docs/, zig/,
# nurl.sh, env, and whatever a future release adds — without deleting what is
# there beside it; then bin/; and build/ last. `nurl upgrade` runs from build/
# and reads the version there, so until the rest is in place it does not say
# that there is nothing to do.
for f in "$new"/* "$new"/.[!.]*; do
    [ -e "$f" ] || continue
    case "${f##*/}" in bin | build) continue ;; esac
    switch_path "${f##*/}"
done
for f in "$new/bin/"*; do
    [ -e "$f" ] || continue
    switch_path "bin/${f##*/}"
done
[ ! -e "$new/build" ] || switch_path build

[ -x "$PREFIX/bin/nurl" ] || err "install looks incomplete: $PREFIX/bin/nurl missing."
swapped=""
made_bin=""
# The toolchain is in place. What cannot be deleted from here on, of this run
# or of one that was stopped, is litter: no reason to call the install failed.
leave_prefix || { turn=""; claim=""; info "note: $work could not be deleted; nothing uses it, delete it when you can."; }

# ── FFI sentinels: probe THIS machine, not the build runner ────────────
# `stdlib/runtime.<lib>` tells nurlc that an FFI library is available.
# build.sh writes them by probing the machine it runs on — which for a
# release archive is the CI runner, not yours. libX11 is not installed
# there, so no `runtime.X11` ships and `nurlpkg install yoloe` fails at
# compile time with "install libX11-dev and run build.sh again" on a box
# that already HAS libX11 and cannot run build.sh at all.
#
# The sentinel has to describe the machine that will link your programs,
# so probe it here, with the same test build.sh uses. Absent library →
# sentinel removed → the existing clean compile-time message, which is
# the right answer on a headless box (nurl.sh would otherwise reach the
# linker and fail there instead).
probe_ffi_sentinel() {
    name="$1"; shift
    if "$@" >/dev/null 2>&1; then
        echo 1 > "$PREFIX/stdlib/runtime.$name"
    else
        rm -f "$PREFIX/stdlib/runtime.$name"
    fi
}
have_lib() {
    pkg-config --exists "$1" 2>/dev/null && return 0
    ldconfig -p 2>/dev/null | grep -q "lib$2\.so " && return 0
    [ -e "/usr/lib/x86_64-linux-gnu/lib$2.so" ] || [ -e "/usr/lib/lib$2.so" ]
}
if [ -d "$PREFIX/stdlib" ]; then
    probe_ffi_sentinel X11 have_lib x11 X11
    probe_ffi_sentinel opus have_lib opus opus
fi


# ── PATH setup ─────────────────────────────────────────────────────────
info ""
info "NURL $VERSION installed → $PREFIX"
info ""

BIN_DIR="$PREFIX/bin"
EXPORT_LINE="export PATH=\"$BIN_DIR:\$PATH\""

# The shell rc to persist into, chosen from the user's login shell.
rc_file() {
    case "$(basename "${SHELL:-sh}")" in
        zsh)  printf '%s' "${ZDOTDIR:-$HOME}/.zshrc" ;;
        bash) printf '%s' "$HOME/.bashrc" ;;
        *)    printf '%s' "$HOME/.profile" ;;
    esac
}

case ":${PATH}:" in
    *":$BIN_DIR:"*)
        # Already visible in this shell (e.g. a re-install) — nothing to do.
        info "$BIN_DIR is already on your PATH — you're all set."
        ;;
    *)
        RC="$(rc_file)"
        DO_PERSIST=0
        # Piped installs have the script on stdin, so ask on the terminal
        # directly. No tty (CI, no controlling terminal) ⇒ don't prompt and
        # never modify rc files silently.
        if [ "${NURL_NO_MODIFY_PATH:-0}" = "1" ]; then
            :
        elif ( : > /dev/tty ) 2>/dev/null && ( : < /dev/tty ) 2>/dev/null; then
            # /dev/tty actually opens (a controlling terminal is attached) —
            # an access() check alone passes even with no tty and then aborts.
            # Probe in subshells: a redirection error on the special builtin
            # ':' would otherwise exit the whole (non-interactive) shell.
            printf 'Add %s to your PATH permanently in %s? [Y/n] ' "$BIN_DIR" "$RC" > /dev/tty
            read ANS < /dev/tty || ANS=""
            case "$ANS" in ""|[Yy]*) DO_PERSIST=1 ;; esac
        fi

        if [ "$DO_PERSIST" -eq 1 ]; then
            if [ -e "$RC" ] && grep -qF "$BIN_DIR" "$RC" 2>/dev/null; then
                info "PATH already configured in $RC — left it unchanged."
            elif printf '\n# Added by the NURL installer (https://nurl-lang.org)\n%s\n' "$EXPORT_LINE" >> "$RC" 2>/dev/null; then
                info "Added $BIN_DIR to PATH in $RC — new shells will pick it up."
            else
                info "Could not write to $RC; add this line to your shell rc yourself:"
                info "    $EXPORT_LINE"
            fi
            # A piped `curl | sh` runs in a child shell and cannot change the
            # PATH of the shell you launched it from, so this one still needs
            # the export (or a fresh terminal).
            info ""
            info "This shell won't see it until you run (or open a new terminal):"
            info "    $EXPORT_LINE"
        else
            info "To use NURL in this shell now, run:"
            info "    $EXPORT_LINE"
            info ""
            info "To make it permanent, add that line to your shell rc (e.g. $RC),"
            info "or re-run with a terminal attached to be offered the change."
        fi
        ;;
esac

info ""
info "The shims self-locate the stdlib, so PATH is all you need — no 'source"
info "env' required. (bash/zsh users may instead 'source $PREFIX/env', which"
info "also exports NURL_HOME.)"
info ""
info "Then:  nurl --version   ·   nurlpkg install nq   ·   nurl upgrade  (later)"

# Building a program (and therefore `nurlpkg install <tool>`, which compiles
# the package from source) needs an LLVM compiler. The archive bundles a
# self-contained `zig` for exactly this, so normally nothing is required.
# Only if that bundle is somehow absent does the toolchain fall back to a
# system clang — warn about it then, as a heads-up, not a failure.
if [ ! -x "$PREFIX/zig/zig" ] && ! command -v clang >/dev/null 2>&1; then
    info ""
    info "Heads-up: this archive has no bundled zig backend, so to build"
    info "programs or 'nurlpkg install' a tool you need clang (an LLVM C"
    info "compiler) on PATH. Install it with, e.g.:"
    info "    Debian/Ubuntu:  sudo apt-get install -y clang"
    info "    Fedora/RHEL:    sudo dnf install -y clang"
    info "    Alpine:         sudo apk add clang"
    info "    Arch:           sudo pacman -S clang"
fi
