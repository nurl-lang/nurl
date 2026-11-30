### Security

- **A raw string parameter freed on some paths only is no longer
  registered with the panic journal at the function's entry** (AGORA-1087).
  A raw `s` parameter a function may take over (it frees it, or hands it on
  to one that does, on some path) was registered at entry, so that a panic
  before the release reclaimed it. A function that frees it only when a
  count reaches zero (`__arc_weak_release`) returned, on its other path,
  with the registration still in the journal: the next panic's drain freed
  the block the other handles still held. Now the entry registration is
  made only when the function takes the parameter over on EVERY path — a
  statement of the body's top level (no arm, loop body, short-circuit
  operand, closure or defer), before any exit, frees it or hands it to a
  callee that takes it over on every path in turn (a least fixed point at
  module end, `@.__nurl_argmust.<n>`). What the CALLER gives up is the
  summary it always was. With that, `arc_free_with` releases the Arc's
  block before its `drop` hook sees the value, so a hook that panics no
  longer leaks the block. The bootstrap snapshot (`compiler/nurlc_lastgood`)
  is refreshed for the new constants. Hole probe
  `arc_free_with_hook_panics_releases_the_block_runs_clean`; compiler test
  `raw_param_freed_on_some_paths_outlives_a_panic`.
