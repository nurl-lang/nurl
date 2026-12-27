### Fixed

- **A later argument that panics releases what the call already has in hand**
  (AGORA-1902). `( eat ( mk 1 ) ( may_panic ) )`, `eat` taking its first argument
  over: under a `recover`, the value was released by nobody. So it was for a
  literal, an option, a `Vec`, a string, a closure's environment and a binding.
- **A call in a closure that is itself an argument** releases what it has in hand
  where a later argument leaves the closure, `( run \ i n → i { ^ ( eat ( mk n )
  ? > n 2 { ^ 7 } { n } ) } )` (AGORA-1902). It was leaked.

### Changed

- The compiled code registers fewer temporaries for a panic: one that owns
  nothing is not registered. 15 to 20 % fewer registrations in `nurllama` and
  `anomaly` (AGORA-1902).
- `tools/ncore/tv_tree.sh` validates every package, each compiled in a root of its
  own. Most import a dependency and were left out (AGORA-1902).
