### Fixed

- **A closure's write to a captured binding was lost** when it went through the
  `inout` parameter of a function whose name starts with `__` (AGORA-2114). The
  closure had a copy, and nurlc said nothing.
- In a closure, `. ( __f ) name` took a binding called `name` for a capture, and
  a thread's closure moved it (AGORA-2114).
