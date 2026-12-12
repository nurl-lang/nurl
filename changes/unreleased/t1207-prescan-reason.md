### Fixed

- **nurl-cert names the form a body stops at before a slot it lacks**
  (AGORA-1207). Drops.lean said `chan_int_sent_and_received`'s `main`
  "variable 12 is bound to a new value no slot of the graph makes".
  Variable 12 is `chan_new`'s queue, a temporary of the translation's own
  that the compiled code never holds: the runtime call makes it inside the
  channel. That reason hid the one that decides, the `.lockNew` it goes
  into, which is A3's and no form of `D.Tie.SK.ofStmt`'s. The prescan now
  gives a binding to a new value no slot is tied to as the reason only
  where the read meets nothing it has no form for, so the function's
  reason is now "SK.ofStmt does not read its body: a binding of
  .lockNew". `view_handed_to_a_raw_text_parameter`'s reason is unchanged:
  its variable 5 is the buffer the translation makes for the literal
  `abc` (A2 has no static strings), which the compiled code passes as a
  constant.
