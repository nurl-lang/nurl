### Changed

- **A value that holds closures is translated when the function copies no closure into or out of a value** (AGORA-1293, first step). nurlc copies a closure stored into a value or read out of one (`nurl_closure_own_copy`, `nurl_closure_adopt`), and the core IR does not show the copy, so the `.nu` translator refused every type with a closure inside ("a closure inside a value").
  - A function that makes no such copy is now translated, with `.fn` inside a struct, an enum or a Vec, as A2's `Ty.ok` admits. Such a function only binds, hands on, lends or drops values holding closures, or stores a literal that captures nothing (`__clo_copy_site`, `__clo_lit_bare`).
  - A function that stores a closure binding or a capturing literal, reads a closure out of a value, or pushes one into a Vec is left out as before.
  - Most such functions in the examples now meet the next reason: a `Shared` payload holding closures of class `any`, which may hold views and which a cell's payload may not.
  - `C.Elab` leaves such types out (stricter).
  - New test program `packages/nurl-cert/tests/closure_held_in_a_value_not_copied.nu`.
