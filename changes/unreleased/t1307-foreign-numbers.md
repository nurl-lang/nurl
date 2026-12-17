### Added

- **nurl-cert: a library function that calls only foreign functions of numbers counts as whole** (AGORA-1307). These foreign functions are:
  - libm's `sqrt`, `fabs`, `floor`, `ceil`, `round`, `rint`, `log`, `exp`, `sin`, `cos`, `tan`, `trunc`, `cbrt`, `log2`, `log10`, `erf`, `erfc`, `pow`, `atan2` and `hypot`;
  - the C runtime's `nurl_det_exp`, `nurl_det_log`, `nurl_monotonic_ns` and `nurl_realtime_ns`.

  Each reads the numbers it is handed and answers a number. It reads and writes no memory of the program's, keeps nothing and allocates nothing.
  - **The call.** A call of one is translated as a host call is: its numbers are read, then a number the model does not track is bound. The translator (`__ffi_leaf`) and C.Elab (`ffiLeafB`, `ffiLeafS`) recognise it from three things: the callee's core-IR summary says `ffi=1`, its name is on the list, and the operand count matches. The operands, and the result where it is bound, must be numbers.

    Only the standard library's declarations reach this rule. nurlc requires a program's own foreign function to be called from an `unsafe` function, and the translator never translates one. A program function named like a declared C symbol is refused when its signature differs. With the same signature it defines that symbol for the whole program: nurlc's core-IR summary of it now carries no `ffi=1`, since it has a body, so a call of it, the library's included, runs and translates its body (`compiler/tests/program_defines_a_foreign_name.nu`, checked by `core_ir.sh` and the nurl-cert suite).
  - **Whole-body status in C.Elab.** The gate and the `wl` list read whole-body status from the function's record in the IR, not from `progOfS`'s projection of it. That projection keeps only the calls of program functions, which would drop a foreign call that is not a leaf.
  - **The rows.** Each of these functions has an `assumed` row in `B.summaryTable`, and a certificate records it as `lib-summary:<name>` in its ledger and premises. `formal/Check.lean` checks that the table's exact rows are C.Elab's intrinsics together with `C.Elab.ffiNumB`.
  - **Whole bodies.** A library function whose foreign calls are all of this kind now holds its body whole (`__lib_body_whole` / `bodyWholeB`): bit 2 of its flags no longer cuts it. So AGORA-1305 reads the bodies of wrappers such as `float_sqrt`, `float_pow`, `float_abs` and `monotonic_ns`. In the words handed to C.Elab, a library body is printed whole whenever bit 1 (raw memory) is clear, so C.Elab always reads the real body where it may take it whole.
  - **Test.** `packages/nurl-cert/tests/foreign_function_of_numbers.nu` is now proved and `verify --rebuild` makes it again. Before, it was conditional, each wrapper a stub.
