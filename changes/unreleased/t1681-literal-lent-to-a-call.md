### Fixed

- **A literal over a second name of a `sink` parameter, lent to a call, leaks no more** (AGORA-1681).
  `: String a e  ( show @ W { a } )`, `e` a `sink` parameter and `show` a function that only reads its argument:
  the parameter gave its value up to a literal that nothing releases.
