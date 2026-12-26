### Fixed

- **A parameter with a constant's name read the constant**: `: i K 7` and `@ f i K → i { ^ K }` compiled to `ret i64 7`, with nothing said. A parameter named as a global that owns something was that global's storage. The parameter is what its name means in its body.
