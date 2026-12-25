### Fixed

- **A temporary that an argument views is released when the call panics** (AGORA-1867): in `( serve ( string_data ( mk ) ) )` the text `mk` made was lost when `serve` panicked and `recover` caught it. A server that recovers from each failed request lost one such value per failure.
