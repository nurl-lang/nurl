### Fixed

- **A binding that owned its value and is given a lend by `=` answers per
  call where it is handed on** (AGORA-1234). Take a `: ~` binding made
  by a call, `: ~ String r ( mk )`. It is then given a value that may be
  the caller's: a binding of a call that hands back its argument on some
  calls (`= r s`), or the parameter itself (`= r a`). This can happen on
  every run or in one arm only. When r was then handed back, as
  `^ @ ?T { T r }` or `^ r`, the program misbehaved in five ways:
  - The wrap took r for an owned value and moved it out, while the
    function's summary said "lent". The fresh value leaked, and on main
    the caller's argument was freed under it.
  - `= r a` made the engine read the result as holding a handle of the
    parameter. The function took the caller's argument over on entry and
    freed it on the runs it did not hand it back: a use after free.
  - `^ r` answered "lent" on the runs r held its own value, which leaked.
  - A caller that handed such a result on as an argument, or discarded
    it, never released it. The function was summarised as handing back a
    borrow, although it answers per call.
  - In a loop, a wrap placed before the `=` reads r on the run after it.
    It answered by r's call slot, which only the bind had written:
    "owned" after `= r ( either a 1 )`, where the call had handed back the
    caller's value, which the caller then freed under it. It also
    answered "lent" for a fresh value given after `= r a`, which leaked.

  Now r's own flag says, per run, whether its value is the function's own
  (`__mark_ownflag`, `__call_owned_by`), and the engine marks r as such a
  binding (FX_CALL_MIXED). The wrap and the return answer by that flag, as
  `^ r` does for a binding of a call. A returned wrap of a `: ~` binding
  read in a loop answers by the flag too, never by a slot an `=` further
  on may have left stale. A caller releases a per-call
  result by the call's answer, even when the result was summarised as a
  borrow. String and struct, given always, in one arm, from the parameter
  and in a loop: every outcome runs clean under the sanitizer (test
  `compiler/tests/wrap_of_a_binding_given_a_lending_call_by_assignment_answers_per_call.nu`).
  The code author writes nothing new.
