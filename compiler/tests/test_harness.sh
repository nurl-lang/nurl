#!/usr/bin/env bash
# Shared compiler invocation and worker protocol for both corpus runners.
# A compiler rejection is exit 1; crashes, watchdogs and tool errors are
# infrastructure failures and must never become COMPILE FAIL goldens.
# A runner invocation owns every generated artifact, including same-test IR,
# binaries, scratch directories and the worker verdict protocol. Per-test names
# only isolate workers within ONE invocation; concurrent runners need this outer
# namespace too. Keep it after completion so printed failure paths stay useful.
create_test_workdir() {
    local base="$1"
    mkdir -p "$base" || return 2
    prune_test_workdirs "$base"
    mktemp -d "$base/run.XXXXXXXX" || return 2
}

# Earlier runs' artifact directories under `base` (one per run, a few
# hundred MB each with sanitizer builds): the newest $NURL_TEST_KEEP_RUNS
# (default 3) stay for inspection, older ones are removed as each new run
# starts. A run still in progress holds the lock in its own directory
# (hold_test_workdir) and is never removed. Without flock(1), only
# directories nothing has touched for a day go.
prune_test_workdirs() {
    local base="$1" keep="${NURL_TEST_KEEP_RUNS:-3}" n=0 d
    case "$keep" in ''|*[!0-9]*) keep=3 ;; esac
    while IFS= read -r d; do
        [ -n "$d" ] && [ -d "$d" ] || continue
        n=$((n + 1))
        [ "$n" -le "$keep" ] && continue
        if command -v flock >/dev/null 2>&1; then
            flock -n "$d/.lock" rm -rf -- "$d" 2>/dev/null || true
        elif [ -n "$(find "$d" -maxdepth 0 -mmin +1440 2>/dev/null)" ]; then
            rm -rf -- "$d" 2>/dev/null || true
        fi
    done <<EOF_RUNS
$(ls -1dt "$base"/run.* 2>/dev/null)
EOF_RUNS
}

# Hold the lock in this run's directory on fd 9 for as long as the run (and
# whatever it starts) lives, so prune_test_workdirs leaves it alone.
hold_test_workdir() {
    command -v flock >/dev/null 2>&1 || return 0
    exec 9>"$1/.lock" && flock -n 9 || true
}

# Publish complete records atomically. A check running beside --update must
# never observe a truncated golden; two updates each publish one whole record.
publish_test_golden() {
    local actual="$1" golden="$2" temporary
    temporary=$(mktemp "${golden}.tmp.XXXXXXXX") || return 1
    if cp -p "$actual" "$temporary" && mv -f "$temporary" "$golden"; then
        return 0
    fi
    rm -f "$temporary"
    return 1
}

init_test_harness() {
    NURL_COMPILE_TIMEOUT="${NURL_COMPILE_TIMEOUT:-60}"
    TIMEOUT_CMD=""
    if command -v timeout >/dev/null 2>&1; then TIMEOUT_CMD=timeout
    elif command -v gtimeout >/dev/null 2>&1; then TIMEOUT_CMD=gtimeout
    else
        echo 'ERROR: tests require timeout (on macOS: brew install coreutils).' >&2
        return 2
    fi
    if ! awk -v t="$NURL_COMPILE_TIMEOUT" 'BEGIN { exit !(t ~ /^[0-9]+([.][0-9]+)?$/ && t > 0) }'; then
        echo 'ERROR: NURL_COMPILE_TIMEOUT must be a positive number of seconds.' >&2
        return 2
    fi
    export NURL_COMPILE_TIMEOUT TIMEOUT_CMD
}

compile_test() {
    local name="$1" src="$2" flag
    shift 2
    flag=$(test_compiler_flag "$name")
    "$TIMEOUT_CMD" -k 1s "${NURL_COMPILE_TIMEOUT}s" "$NURLC" "$@" ${flag:+"$flag"} "$src"
}

test_compiler_flag() {
    case "$1" in
        borrow_strict_*) echo --strict-borrowck ;;
        nobck_*) echo --debug-no-borrowck ;;
        lint_*) echo --lint ;;
    esac
}

# Validate the selected input BEFORE workers can write overlapping outputs.
validate_test_selection() {
    local name mode
    for name in "$@"; do
        if [[ ! "$name" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]*$ || ! -f "$SCRIPT_DIR/$name.nu" ]]; then
            echo "ERROR: unknown or invalid test: $name" >&2
            return 2
        fi
    done
    while read -r name mode; do
        case "$mode" in
            module)
                if [[ -f "$SCRIPT_DIR/outputs/$name.txt" || -f "$SCRIPT_DIR/outputs-windows/$name.txt" ]]; then
                    echo "ERROR: module has a test golden: $name" >&2; return 2
                fi ;;
            reject|compile|run) ;;
            *) echo "ERROR: invalid test mode for $name: $mode" >&2; return 2 ;;
        esac
    done < <(paste -d ' ' <(printf '%s\n' "$@") <(printf '%s\n' "$@" | test_modes))
    printf '%s\n' "$@" | awk 'seen[$0]++ { print "ERROR: duplicate selected test: " $0; bad=1 } END { exit bad }' >&2
}

# The result stream is a protocol, not best-effort log parsing. Reject
# missing/duplicate/unknown records, including those from crashed workers.
validate_test_verdicts() {
    local selected="$1" verdicts="$2" allowed="$3"
    awk -v allowed="$allowed" '
        NR == FNR { selected[$0]=1; next }
        NF != 2 || !($1 in selected) || index(" " allowed " ", " " $2 " ") == 0 {
            print "ERROR: invalid verdict: " $0; bad=1; next
        }
        { count[$1]++ }
        END {
            for (name in selected) if (count[name] != 1) {
                print "ERROR: expected one verdict for " name ", got " (count[name]+0); bad=1
            }
            exit bad
        }' "$selected" "$verdicts" >&2
}
# test_object LL OBJ COMMAND…: `COMMAND… -c LL -o OBJ`, or the object an
# earlier run made of the same module with the same compiler and flags.
#
# With NURL_TEST_OBJECTS=DIR (CI sets it; unset, everything is compiled) an
# object that took clang a second or so stays in DIR under the SHA-256 of
# all that made it: the module's text, the command, the clang and the bitcode
# it links in. A hundred programs carry the network stack, two thirds of the
# corpus's compile time, and most changes leave their modules as they were. nurlc
# still compiles every program, and every program is linked and run. DIR/used
# names what this run took or made (.github/actions/test-objects keeps that).
test_object() {
    local ll="$1" obj="$2" key t; shift 2
    if [[ -z "${NURL_TEST_OBJECTS:-}" ]]; then "$@" -c "$ll" -o "$obj"; return; fi
    key=$({ printf '%s\n' "$NURL_TEST_OBJECTS_CC" "$@"; cat "$ll"; } | sha256sum) || return 1
    key="${key%% *}"
    if [[ -f "$NURL_TEST_OBJECTS/$key" ]] && cp "$NURL_TEST_OBJECTS/$key" "$obj"; then
        : > "$NURL_TEST_OBJECTS/used/$key"; return 0
    fi
    t=$SECONDS
    "$@" -c "$ll" -o "$obj" || return
    if (( SECONDS - t >= 1 )); then
        cp "$obj" "$NURL_TEST_OBJECTS/.$key.$$" && mv -f "$NURL_TEST_OBJECTS/.$key.$$" "$NURL_TEST_OBJECTS/$key" &&
            : > "$NURL_TEST_OBJECTS/used/$key"
    fi
    return 0
}

# init_test_objects CLANG [FILE…]: what test_object's keys hold beside the
# module and the command: the compiler, and files the command reads.
init_test_objects() {
    [[ -n "${NURL_TEST_OBJECTS:-}" ]] || return 0
    command -v sha256sum >/dev/null || { echo "test objects: no sha256sum; everything is compiled" >&2; NURL_TEST_OBJECTS=""; return 0; }
    mkdir -p "$NURL_TEST_OBJECTS/used" || return 2
    NURL_TEST_OBJECTS="$(cd "$NURL_TEST_OBJECTS" && pwd)"
    NURL_TEST_OBJECTS_CC="$("$1" --version; "$1" -dumpmachine; shift; for f in "$@"; do sha256sum < "$f"; done)"
    export NURL_TEST_OBJECTS NURL_TEST_OBJECTS_CC
}
export -f compile_test test_compiler_flag publish_test_golden test_object
