### Fixed

- **A closure does not hand a field of a struct that it holds by reference to a
  `sink`** (AGORA-1948). `: ~ H h …  : ( @ i ) g \ → i { ^ ( eat . h s ) }  ( g )` released
  the field twice in v0.106.0, once by `eat` and once with `h`. Refused now, as a field
  of a capture taken by value was.
  Migration: hand on a copy, `( eat ( mem_dup . h s ) )`.
