### Fixed

- **`--walk-decides`: an element of a Vec that views another element's buffer or Rc payload is refused after a `vec_remove`, `vec_pop`, `vec_truncate`, `vec_set` or `vec_clear` of that Vec** (AGORA-1157, the walk half of AGORA-1156). The walk recorded such a view only as the one per-binding flag `vsv_`, which cannot tell an element's view of its own parts from a view of a sibling's. So a drop of some elements ended nothing the elements left behind held, and they read freed memory.
  - `bck_dep_add` now records a view reached through the holder's own elements (`^es` held by `es`) as a dependency. It is held through an element (`vdi_`), so a push that moves the buffer leaves it alone. A drop of some elements (`g_bck_end_eonly`) ends the holder, and the read after it is refused with "an element of 'es' holds a view of another element of 'es' …".
  - A value that views its own storage, moved into its holder on the same row (`@ ?Tk { T tk }`), carries those views as its own and is not a sibling's (`g_bck_nosib`, keyed on the row that made the dependency). This is the ownership engine's `g_rr_now` rule.
  - The ownership engine (the default) already refused these programs; no verdict of the default mode changes.
  - Hole probes:
    - `vec_element_viewing_a_sibling_buffer_after_the_sibling_is_removed_is_refused` and `…_rc_payload_…` are now refused by the walk too.
    - New `vec_element_viewing_a_later_pushed_sibling_buffer_after_that_sibling_is_removed_is_refused` and `view_of_a_field_of_a_view_holding_struct_pushed_then_removed_is_refused` record the walk's remaining gap: a value whose type holds a view is tracked as a borrow, so its move into a container goes unseen (AGORA-1183).
