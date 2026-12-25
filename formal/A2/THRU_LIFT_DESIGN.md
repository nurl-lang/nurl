# A2: what a change through a callee's borrow ends at the caller

A function that changes elements through a borrow, or calls one that does, is
*through-changing* (`ThruFn`). Its body is typed once, against its own view
of its parameters, and the renaming lemma (`A2/Rename.lean`) places it at a
call. Each change must then end, in the caller's context, no binding the body
still reads. `A2/ThruLiftKinds.lean` compares the two:

- Through the root's own handle the caller ends exactly what the callee does
  (`kills_comp_self`).
- Through a view or an element hop, composing kinds makes the caller end more
  (`comp_view_overkills`, `comp_inner_overkills`,
  `comp_inner_push_overkills`): a push reallocates the parameter in the
  callee, which keeps a borrow inside an element live, but at the caller it
  is a drop.
- Ending every kind on the parameter covers whatever the caller ends
  (`replace_covers`).
- A binding a replace has ended is not ended again by a later effect
  (`kill_after_replace`).

So a call into through-changing code is typed only in the forms below; any
other that passes a view is refused:

- it passes views of a region of the caller's own signature only;
- it passes views of real memory that the callee changes only strictly inside
  its elements (`CallThruOK`, [`THRU_STAGE3_DESIGN.md`](THRU_STAGE3_DESIGN.md));
- the callee changes a lent parameter in place (`Fn.thru`,
  [`THRU_PARAM_DESIGN.md`](THRU_PARAM_DESIGN.md)).
