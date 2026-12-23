### Changed

- **Formal: a part looked up by a text borrows only the value it is part of** (AGORA-1316 stage 4c, `formal/A2/THRU_PARAM_DESIGN.md`).
  - `( json_obj_get t name )` borrows `t`. The `String` behind `name` may change while the result lives, as nurlc allows.
  - A callee whose borrowed, view-free result does reach a text parameter must say so in its summary (`lends`, `rholds`). `FnOK` and the checker (`resEndB`) refuse it otherwise.
- **Formal: a call that changes a value through a borrow ends the stale borrows of it** (`C.A2Call`, `preThruT`). The checker refused the call while any such borrow lived. It now refuses the use of one after the call, as nurlc does.
- The checker looks a call's callee up once, not twice (`callB2At`), so the verdict costs no more than before (`csv_demo`: −0.2% instructions).
- `C/ThruWitness.lean`: `put_old`, `put_old_used`, `get_put`, `get_text_free` and `get_t_held`, each checked by the kernel.
- No program changes yet: the translator puts no parameter in `thru` (stage 5b). The proof is complete, with no axiom added.
