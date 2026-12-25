### Fixed

- **A temporary that an argument views is released when the call panics** (AGORA-1867): in `( serve ( string_data ( mk ) ) )` the text `mk` made was lost when `serve` panicked and `recover` caught it. A server that recovers from each failed request lost one such value per failure.
- **…and when a later argument leaves the function** (AGORA-1867):
  `( rd ( string_data ( txt ) ) \ ( maybe ) )` lost the text of `txt` where `maybe`
  had nothing, as did a `^` or a `break` in a block there.
- **An argument by name, out of its place, is released when a later one leaves the
  function** (AGORA-1867): `( ks b: ( txt ) a: \ ( maybe ) )` lost the text, and
  a panic after it read a frame that was gone. A closure made there leaked on
  every call.
