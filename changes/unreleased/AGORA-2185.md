### Fixed

- `@ foo → foo { … }`, where no type `foo` is declared, is refused as every
  unknown type is; nurlc wrote a module that LLVM refused. A wrong return type
  of a generic function is reported in the program's file, not in
  `<generic_ret>` (AGORA-2185).
