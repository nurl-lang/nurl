### Fixed

- **`--engine-rawwalk`: the ownership engine's stale-pointer findings in `unsafe` functions, and two summaries it derived from raw bodies** (AGORA-869). These affect only that flag, which is off by default; an ordinary compile is unchanged (the self-compile's LLVM is byte-identical).
  - A raw function's findings were filtered down to ended views and released values by a comparison that missed the advice bit every ended-view finding carries since AGORA-1118, so the engine reported no stale pointer at all. A pointer read after a helper defined below it grew its Vec (`diag_stale_borrow_forward`) is reported again.
  - An `in` parameter stored bitwise through a raw pointer (`= . data pos x`) is taken over by the function, whether or not its type has a copy: codegen stores it as it is, and the caller hands it over. A parameter that had a copy was read as copied into the slot, so a value handed to `rc_replace` and read after the Rc released it was accepted (a use after free).
  - A value read through a pointer made of another pointer's field (`raw_block_ptr . sc buf`, `sc` from `box_ptr . d ctl`) holds what the binding the first pointer was made from holds. It held nothing.
