### Added

- **nurlc warns about an `unsafe` that guards nothing** (AGORA-2077): a function
  marked `unsafe` whose body does nothing that only `unsafe` code may. The word
  turns the ownership rules off for the whole body, so one that is not needed
  only hides mistakes. A generic is judged by all its instances. Not judged: a
  `raw` function, a drop hook, and the code of a dependency (`deps/`).
