### Fixed

- **`nurl-cert`'s check of the compiled code sees a temporary that is never released** (AGORA-1608). In `( count ( mk 7 ) )` the result of `mk` has no name, and the check met it only at its release: compiled code without that release was reported as validated. It is now a mismatch. `nurlc` releases these values, and no program in the tree changes its verdict.
