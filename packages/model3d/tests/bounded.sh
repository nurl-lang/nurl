#!/bin/sh
# tests/bounded.sh — every place in the readers that makes a vector or a copy by itself, not by
# budget.nu, says on its line or the one above it what bounds it. Run from the package dir.
# The readers of FBX, USD, 3MF and Collada do not ask budget.nu: they count what they make by
# themselves, and are not looked at here.
bad=0
for f in src/*.nu; do
    case "$f" in src/budget.nu|src/main.nu|src/*_write.nu|src/fbx*.nu|src/usd*.nu|src/dae.nu|src/threemf.nu) continue;; esac
    awk -v f="$f" '
        /\( (vec_zeroed|vec_with_cap|vec_reserve|mem_dup|vec_clone|string_clone|_tx_string|_tx_name|slice_to_vec|image_clone) ?[\[(.a-z]/ && !/^ *\/\// && !/bounded:/ && above !~ /bounded:/ { printf "%s:%d: %s\n", f, FNR, $0; n++ }
        { above = $0 }
        END { exit n > 0 }' "$f" || bad=1
done
[ $bad -eq 0 ] || { echo "FAIL a reader makes something by itself and does not say what bounds it (src/budget.nu)"; exit 1; }
echo "ok   whatever a file decides the size of is asked for"
