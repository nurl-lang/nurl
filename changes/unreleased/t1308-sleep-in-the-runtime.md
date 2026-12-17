### Changed

- **`sleep_ms` is answered by the runtime, so a program that sleeps can be proved** (AGORA-1308). Before, `sleep_ms`'s blocking path called `nanosleep` through two `inout Timespec` from NURL. A call through such a parameter crosses the raw boundary, which made every caller of it raw, so nurl-cert could only ever assume `sleep_ms`.
  - **The runtime.** `nurl_sleep_ms(ms)` now does the same dispatch in the runtime (`stdlib/runtime_ffi.c`, and its twin in `unikernel/runtime_bare.c`):
    - on a fiber, or on a cooperative runtime, it parks on the timer wheel (`nurl_fiber_sleep_ms`);
    - on a plain OS thread, it runs the `nanosleep` loop over timespecs of its own frame, retried on EINTR with the remainder;
    - a count <= 0 sleeps not at all.

    This is the same move as `nurl_monotonic_ns`. `sleep_ms` keeps its name, signature and behaviour, and `examples/time_basic.nu` passes as before. The private `__sleep_ms_blocking` is gone. `clock_gettime`, `nanosleep` and `Timespec` stay declared in `std/time.nu`.
  - **nurl-cert.** `nurl_sleep_ms` is a foreign function of numbers alone (AGORA-1307's `__ffi_num_ar` / `C.Elab.ffiNumB`), with an `assumed` row in `B.summaryTable`. `sleep_ms` therefore has a whole body, and `examples/time_basic.nu` is now proved, both its functions with nothing assumed, where before it was conditional on five stubs.
  - **Tests.** `foreign_function_of_numbers.nu` sleeps too. `library_function_calling_another_taken_in.nu` now keeps itself conditional with `string_push_int`, so its stub that names a callee stays tested.
  - **Older core IR.** A function whose summary has `body_done` is never a foreign function of numbers alone, even with `ffi=1` beside it (`__ffi_of` / `C.Elab.ffiOfB`). An IR made by a nurlc from before AGORA-1307's fix, which still marked a program function defining a foreign symbol as `ffi=1`, is therefore read correctly: the call runs that function's body.
