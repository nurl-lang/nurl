# tests/watched.sh — the damaged copies under a watch: `watched SECONDS ARGUMENTS…` runs
# $WORK/fuzz, which says each round on its error output, and ends it where it says nothing new
# for so many seconds.
watched() {
    most=$1; shift
    ASAN_OPTIONS=symbolize=0 "$WORK/fuzz" "$@" 2>"$WORK/fuzz.err" &
    pid=$!; last=""; same=0
    while kill -0 $pid 2>/dev/null; do
        sleep 1
        now="$(tail -n 1 "$WORK/fuzz.err")"
        if [ "$now" = "$last" ]; then same=$((same + 1)); else same=0; last="$now"; fi
        if [ $same -ge "$most" ]; then kill -9 $pid 2>/dev/null; wait $pid 2>/dev/null; echo "FAIL it never ends: $last"; return 1; fi
    done
    wait $pid
}
