### Changed

- **Ordering two strings, and arithmetic on two bools, are compile errors**
  (AGORA-1378). `< a b` on two `s` compared their addresses, so the answer
  depended on where each string happened to be allocated; `+ T T` emitted
  `add i1` and wrapped to `F`. Both compiled clean. Now nurlc refuses them
  at the operator and names the cure. Migration: compare text with
  `( nurl_str_cmp a b )` (negative, 0 or positive) or `( nurl_str_eq a b )`.
  If you really mean the addresses, order them explicitly as
  `< # i a # i b`. Combine bools with `&`, `|`, `^^` and `!`, or convert
  with `# i`. Two typed pointers (`*T`) can still be ordered. In-repo code
  needed no change apart from one compiler test, `cmp_ptr_null_ok`.

### Fixed

- **An arithmetic or bitwise operator on two strings or pointers is refused
  by nurlc** (AGORA-1378). `+ a b` on two `s` reached clang as
  `add i8* %a, %b`. The diagnostic now gives the way to join text
  (`nurl_str_cat` / `string_concat`) or to index a pointer.
- **A double or single quote is refused at the quote** (AGORA-1378).
  `"hello"` and `'hello'` were lexed as an unknown token and reported as
  `use of undefined identifier '?22'`. The diagnostic now says NURL strings
  are written between backticks and shows `` `hello` ``.
- **`&` and `|` on a left operand that is not a bool or integer name its
  type** (AGORA-1378). The message used to blame "an earlier error in this
  expression", even for a well-typed string or float, or a call returning
  `v`.
- **A binary operator's type errors point at the operator** (AGORA-1378).
  They pointed at whatever token followed the operands, often on the next
  line.
