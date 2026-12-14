### Added

- **Phase D follows a closure binding's environment** (AGORA-1261). nurlc keeps the env a closure binding owns with an owner slot beside the binding's slot (`<name>__envown`). The slot holds the env pointer while the binding owns it, and nurlc releases the env of the binding's current value under that slot. Before this change, nurl-cert's tv saw none of it: every graph of such a function was empty.
  - tv now reads the owner slot as the binding's drop flag, and the release as a drop-if of the binding's slot. It does so only when every use of the owner slot is one of the forms nurlc writes; otherwise the function is read as before.
  - The env is now an owned value of the graph: made by the call that returns the closure, released at the binding's end, and refused when leaked or released after a sink. tv validated both of those cases before.
  - A callee that keeps the closure (`keeps=`) keeps a view of its env, as nurlc leaves the owner slot set.
  - A flagged slot given a call's named temporary now has that temporary made and moved in, as an unflagged slot already did (AGORA-1263).
  - The mains of `clo_returned_with_a_number_capture` and `clo_returned_owning_a_vec_capture` now embed every graph. So does a flagged `Vec` binding given a call's result.
  - A closure with no captures, whose owner slot nurlc only ever sets to null, is read as before: its binding owns nothing.
  - tv over the examples' whole programs validates the same functions (50,891 / 8,914 / 18, per program), with the same answer and reason for each.
  - tv is faster. Its per-line parse checks are asked of lines of their own kind only (an alloca, a load, a store, a call), so a line no longer has empty texts made and freed for each parser that does not apply. On the dchannel example, tv runs in 8.5% fewer instructions (11.40G against 12.46G), with the same peak memory.
  - A closure frame table that the function registers with the panic journal (a `recover` program) is not read yet.
