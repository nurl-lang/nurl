### Changed

- **A wrapped call result answers by that call** (AGORA-1197). A function
  that returns an option or a result whose payload is a call's result,
  or a binding of one, answered "owned or lent, decided per call" for
  every call: `^ @ ?String { T ( string_from p ) }` beside a `None` made
  `env_get`, `bytes_from_hex` and `json_clone` publish a run-time answer
  that their callers read and branched on, although the payload is
  always fresh. The wrap is now settled at module end, as `^ ( g x )`
  already is: it answers per call only where the wrapped call can lend.
  A function whose every payload is owned answers statically, its
  callers release the value without a run-time flag, and the
  certificate sees one ownership answer for it. A wrap of a call that
  can lend on some paths still answers per call (test
  `compiler/tests/wrap_of_a_call_answers_by_that_call.nu`, run leak-free
  under the sanitizer). The code author writes nothing new.
- **A binding given another call's value keeps both calls' answers**
  (AGORA-1197). `: ~ R r ( mk1 )` followed by `= r s`, with `s` bound from
  another call, now records both calls. `r` stays owned when neither call
  can lend, so a closure may store into one of its fields. When either call
  can lend, `r` answers per call, including when the assignment is inside a
  branch (tests `compiler/tests/closure_field_store_after_owned_reassign.nu`
  and `compiler/tests/wrap_of_a_binding_given_a_later_call_in_one_arm_answers_per_call.nu`).
- **The core summary's `retdyn` is the answer callers read** (AGORA-1197).
  `nurlc --emit-core` marked a function `retdyn` only from its own
  marker. A function that answers per call only through a call it hands
  back as is was left unmarked, and nurl-cert took it for one with a
  static answer. The row now carries the module-end answer that the
  callers' code reads (`@.__nurl_retdyn.N`), so the certificate refuses
  to model such a function as owned.
