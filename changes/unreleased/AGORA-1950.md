### Fixed

- **A closure that holds a `: ~` binding by reference is not run after what the binding
  borrows from has ended** (AGORA-1950). `: ~ H b . w h  : ( @ i ) g \ → i { ^ ( len b ) }
  = w ( mk )  ( g )` read freed memory in v0.106.0; so did an element of a `Vec` that was
  cleared before the run, and an option's payload that was given away.
  Migration: run the closure before the change, or bind a copy, `: ~ H b ( mem_dup . w h )`.
