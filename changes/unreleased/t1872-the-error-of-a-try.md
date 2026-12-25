### Fixed

- **`\` hands on an error of the type its function returns, whatever stands
  behind it** (AGORA-1872). The type was asked of a direct call alone: `\ r` of
  a name, a field or an element, or a call through a closure or of a generic
  function put the error as it was into the function's result, and LLVM
  refused the module. Now the error is at the `\`, and it writes the match
  that makes one type of the other.
- **An error in what nurlc writes for a `\` is shown at the `\`**
  (AGORA-1872), not in a text nobody wrote.
