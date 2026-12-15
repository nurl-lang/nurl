### Added

- **tv follows a closure frame table registered with the panic journal** (AGORA-1281, follow-up of AGORA-1261). In a program that uses `recover`, nurlc registers a closure frame table (`%__jc`): pairs of a closure binding's slot and its environment's owner slot. They go in with `nurl_journal_push_drop2(%__jc, null, @nurl_jframe_clo_drop)` and out with `forget_slot(%__jc)`. On a panic, the journal releases each environment an owner slot still holds. tv read the owner slot as the binding's drop flag only where the table was never registered, and a registered one left the closure untracked.
  - The registration is now read as each pair's binding registered under its flag, the owner slot, and the table's `forget_slot` as each binding's.
  - Each pair must be a binding of the function then its own owner slot, each closure at most once. Any other table is read as before.
  - A release forgets the binding before its drop-if, as nurlc forgets a slot before its drop-if, and registers it again after the clear: the table's entry stays, with its owner slot null.
  - New probes: `tv_clo_frame_table_registered.llir` (validated, journal-checked), `tv_clo_frame_table_pair_swapped.llir` (refused), `tv_clo_frame_table_never_forgotten.llir` (caught: still journaled at the return).
  - The example bundles' verdicts are unchanged. Of their registered tables with an environment, `rpc_dispatch`'s is now followed; it and the others stay unsupported for reasons of their own.
