### Fixed

- **F's equation for every argument is proved for a function that calls another** (AGORA-1296, step 1). The generated proof of a caller's body stopped right after the call: the callee's frame bounds the store's `nv` from below, and simp did not take the caller's next `if b + i < nv` from that bound. Before, `hnv` fixed `nv` exactly. New `F.ite_lt_pos` (`formal/F/Call.lean`) takes such a branch, its bound discharged by `omega`. Before this, such an equation was generated but not proved. Probe `tools/ncore/certify/number_function_called_by_a_function.nu`: both equations are proved.

### Added

- **A function that calls a literal-binding function has its equation** (AGORA-1296, step 1). A function whose body binds a literal, or calls one that does (`__fm_needs_blk`), takes the store's blocks as premises (`hsb`, `hids`). It hands them on at the call (`call_step_s`, discharged from its own premises or from an empty store). Probe `tools/ncore/certify/literal_function_called_by_a_function.nu`: both equations are proved. A second such call, another call before it, and a loop or the function's own call in such a body are refused with their reasons. Which functions need the premises is a fixpoint over the whole call graph (`__fm_blkset`), computed once per program.
