### Added

- **A closure that gives a binding it captures by name a new value certifies (AGORA-1095)**: for example `: ( @ v ) f \ → v { … = o p = p ( string_from … ) … }` over a `: ~ String p`, called where it is. This is AGORA-1054's last probe, `owner_given_a_capture_by_name_takes_its_old_value_when_the_closure_replaces_it_runs_clean`.
  - The translation now says so. Such a capture is `inout .replace` (`__replaces` in `packages/nurl-cert/src/tolean.nu`, `C.Elab.replacesB`). The move out of it is `RhsT.moveOwn` out of an `inout .replace` place. Before, every capture the code took by pointer was `inout .drop`, and the checker refused the move.
  - The calculus has the rules (`formal/A2/CAPTURES_DESIGN.md`, AGORA-1095): a move out of an `inout .replace` parameter, a `.replace` writer capture, `NoRepl` on every call's arguments, `NamesFree`'s `NoPin` clause for a replacing name, and an environment that holds no replacing name (`ownWriter`, `PkgsOK`). No theorem is weakened, and no axiom is added (`formal/check.sh`).
  - Still refused, as before: such a closure handed to a call, captured by another closure, or run once through its environment (`callcE`). The model has no symbolic replacing name for a callee yet.
  - `tools/ncore/elab/clo_replaces_its_capture.nu` is one more program the Elab parity sweep must match.
