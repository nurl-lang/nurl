### Fixed

- A block or a select that ends in `break` or `continue` is refused wherever its value
  is read, as a condition, an argument, a cast's operand, a field or an element;
  nurlc wrote a module that LLVM refused. So is a global of an unknown type
  inside an option or a closure's type, `: ~ ?Nowhere g 0` (AGORA-2190).
