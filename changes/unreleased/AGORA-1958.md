### Fixed

- **A struct handed back over a literal that names a parameter with no copy, beside a field of its own, releases each value once** (AGORA-1958). `^ @ R { @ In { w 1 } ( mk ) }` with `: K w p` a second name of the parameter released the value twice: use after free in safe code. Beside a closure, `^ @ C { @ In { p 1 } ( mkc 3 ) }`, the closure's environment leaked.
