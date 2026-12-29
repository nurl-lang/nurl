### Fixed

- A type parameter's name is unknown outside its generic: `: R { A a }` beside
  a `: Box [A] { … }` was accepted, and LLVM refused the module (AGORA-2027).
- A generic function with an open `{` no longer swallows the function after it:
  the program compiled without its `main` (AGORA-2027).
- Messages show `v256`, a closure's `inout` parameter and a template's argument
  as a program writes them; `raw` on a declaration that is refused is not told
  again at 0:0 (AGORA-2027).
