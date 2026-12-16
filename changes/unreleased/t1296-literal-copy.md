### Added

- **F's equation for a function that copies a literal's binding** (AGORA-1296, step 3). A copy is a second view of the literal's static block. Its sweep, and the literal's, free only that block (`F.sweepL_view_alloc`, `F.BlkSplit`), and evaluating the copy reads `F.Val.isView`, now in the generated simp set. `nurl-cert fmodel` no longer refuses "a copy of the literal's binding". Probe `tools/ncore/certify/literal_copied_then_measured_in_a_function.nu`: its equation is proved. A call, a push or a fresh text beside a literal is still refused.
