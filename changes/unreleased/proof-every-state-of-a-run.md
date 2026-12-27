### Added

- **The formal proof follows a run that does not end normally**: a certificate's link between a function's body and the drop paths of its compiled code (`drops_embedded`) covered runs that end. `D.Tie.FnEmb.ok_reach` covers every state a run reaches with the function's own code in front of a statement, so also a run that panics, up to its last such state (code bound to panic included): the compiled code has a path there with the same live blocks, and the panic journal of the model's run releases each of them once.
