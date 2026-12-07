### Added

- **formal A2-drop.3b: `vec_truncate`, `vec_clear` and `vec_set` of a `Vec` of destructor values are theorems over the run** (AGORA-1172; `formal/A2/DropCodeRun.lean`). That each dropped element's destructor runs was read off the steps of `letd`'s frame in `formal/CLAIM.md`. Now:
  - `A2.Dtor.while_runs`: a `while` loop's run is its own steps, each with its marking sweep, and whole runs of the body between them.
  - `A2.Dtor.trunc_runs`: the truncation's loop runs its elements' frames one after the other, element `k` of the `Vec` as it is each time. A frame whose run panics ends the loop, with the elements not reached still in the `Vec`. `vec_clear` is the truncation to 0.
  - `A2.Dtor.remove_binds_next`: where the index has one value, the binding step moves that element and nothing else.
  - `A2.Dtor.set_runs`: `vec_set`'s old element's frame runs to its end before the new value is inserted.
  - `A2.Dtor.glue_kinds_end_calls`: a destructor frame's end runs into its glue's body in two steps, for every glue kind. The frame's end calls the glue, and the call binds the value to the glue's `sink` parameter, the binding left moved (`A2.Dtor.sink_call_binds`: that step is forced).
  - `A2.Dtor.enum_glue_arm`: an enum's glue runs the arm of the variant its value is (`isl_arm` / `isr_arm`). This was "the step's, not a theorem".
  - `vec_free`, `vec_truncate`, `vec_clear` and `vec_set` of a `Vec` of `Vec`s of destructor values are typed code at any depth (`A2.Dtor.vecFreeDN_typed`, `removeDN_typed`, `vecTruncDN_typed`, `vecClearDN_typed`, `vecSetDN_typed`); there was no lemma for them before. The one-level lemmas are their depth-0 case.
  - The same lemmas hold for elements that hold views of older bindings (Agora #782): each element moved out is bound armed with those views (`A2.Dtor.endOK_bind_views`). The `…DN_typed` lemmas ask for no element type free of views.
  - `A2.Dtor.hand_drop_calls`: a closure's drop method runs from the hand-over of the environment into the code's body, the environment bound as the code's `sink` parameter. The hand-over is the call's only step (`A2.Dtor.hand_drop_forced`). `formal/CLAIM.md` said this run was not traced.
  - `A2.Dtor.struct_glue_unpairs`: a struct's glue takes its value apart first thing, each field to a binding of its own, and that step is forced (`unpair_forced`).
  - `A2.Dtor.struct_end_unpairs`: a struct's destructor is one run, from its frame's end through the glue's call to its fields bound.
  - `A2.Dtor.letd_var_forced`, `letd_takel_forced`, `letd_taker_forced`: each hand-over in a glue's tail to a `letd` is a forced step.
  - `A2.Dtor.glue_tail_runs`: a glue's tail is one run: its hand-overs, its last statement, then its frames' ends, innermost first, each once. `A2.Dtor.struct_dtor_runs`: a struct's destructor is one run from its frame's end to its glue's body done.
