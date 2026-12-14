### Added

- **Phase D places a function that hands a literal or a view to a `sink` parameter** (AGORA-1250). For `( keep `abc` )` with `@ keep sink s x`, nurlc copies the text for the callee (`__nurl_sinkstr`, which `nurl_strdup`s it), and the certificate's term binds that copy as a buffer of the call's own and moves it into the argument. nurl-cert's tv read the copy as a register no slot was, so the term's binding was "bound to a new value no slot of the graph makes" and the function had no embedding claim (`Cert.drops_embedded`).
  - nurlc, under `--slot-names` only, names the copy's register `; nurl.slot %rN ^<arg> <line>` (the argument's position and the call's source line). Its output without `--slot-names` is unchanged.
  - tv reads `__nurl_sinkstr` with a constant-true flag and no owner as fresh text, made on the call's register, and moves it into the argument it hands over (`read`, `copy`, `off`, then `sink`), as it does for a binding handed to a `sink`.
  - The slot map ties the register to the term's buffer by line and position (`tolean_sink_copies`), only where one call matches.
  - No Lean change: each embedding is checked by `D.Tie.FnEmb.ok` as before. Over the examples' whole programs, tv validates the same functions with the same mismatches.
