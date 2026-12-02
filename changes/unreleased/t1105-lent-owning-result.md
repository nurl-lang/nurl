### Fixed

- **certify translates a function whose owning result lends a parameter** (AGORA-1105). A function that hands back a borrowed `String` (`@ fwd String x → String { ^ x }`), or either of two (`pick`), was left out of the Lean term ("a result aliasing parameter 0"). nurl-cert's translator now reads nurlc's summary. Where the result lends parameters on every call (`ret_alias`, `retlend` and `lkind`, no `retdyn`), A2 types it as a borrow of those parameters, of the result's own type (`resOwn := false`, `lends` the parameters' handle and buffer). The verified checker checks the function's body against that, and a caller binds the result as a view, as nurlc does.
  - **Call sites are translated from a whitelist, never guessed.** A call is translated only where nurlc's reading and A2's agree:
    - each argument the result lends is a variable of the function's own, not a temporary or a capture, and is never given a new value in the function (nurlc then hands its old value over to a binding of the result, a step A2 does not have);
    - the result is only bound as a view, read by callees that neither take nor change it, dropped, or handed back where the function's own result is lent.

    Anywhere else (a temporary lent back, the result bound or assigned as owned, stored, captured or handed to a `sink`), the calling function is assumed, with the reason named: a conditional certificate. compiler/tests/lend_back_temps.nu's shapes are each assumed this way.
  - **An owner given a `String`'s or a `Vec`'s value that a binding holds without owning it is assumed, not mistranslated.** This covers a value traced back to a borrowed parameter or to a lent call result, where nurlc copies at the `assign`. Before, the translator wrote a plain assignment of the borrow, which the checker refused: a false refusal, hidden until now because such programs stopped earlier at an aliasing result.
- **The verified checker joins two exits that each set a borrowed result differently** (formal C, `C/A2Exit.lean`). An `ite` both of whose arms exit to the same block, say each returning a borrow of a different parameter, ended in the context it began in. The block then joined the exits into that context, where the result was not yet live, and refused `pick`.
  - Such an `ite` now ends in the join of the two exit contexts and never falls through: `iteJoinT`, with that join as a tail and an obligation of its own. A loop whose round such a body ends may end it in its own context where the tail's exit allows it (`loopTailOK`).
  - Proved in the checker's soundness theorem (`checkXTc_sound`), with `PanicPrem.trans`: what an exit allows composes. No theorem was weakened, and no axiom or `sorry` was added.
  - `C/TailWitness` (a loop's round needing its own context) still holds.

  Coverage, the hole sweep against main: 194 probes go from unsupported to accepted, and 3 to refused (each one nurlc rejects too). No verdict is worse, and none is `error`. Functions proved: 1162 → 1601. The `a result aliasing parameter N` reasons are gone. `C.Elab.elabIR` still answers `none` for an owned result with `ret_alias`, so it builds none of these programs' terms; elab parity holds. New tests in packages/nurl-cert/tests/ (nurl-cert_test.sh section 1c; outside C.Elab's subset, so not in the certify corpus, whose programs all are): string_lent_back_by_a_forwarder.nu (accepted, M.safe and M.leak proved), and its twin `…_read_after_its_source_moved_refused.nu` (the result read after its source went to a `sink`), refused by the checker.

### Performance

- **`nurl-cert translate`** runs as fast as before: on the three largest hole programs accepted before and after, 0.04 % fewer instructions (29.57 M → 29.56 M on the largest).
