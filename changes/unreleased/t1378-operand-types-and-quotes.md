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
- **A bare function name used as a value is reported at the name**
  (AGORA-1378), with its line and caret, not at the start of the
  statement with neither.
- **An operator short of an operand is named** (AGORA-1378). "Where a value
  expression is required" now says which operator came up short, with its
  line and column. When its neighbours read as infix (`( fib n - 1 )`), it
  also shows the prefix spelling: `'n - 1' reads as infix; NURL is prefix:
  '- n 1'`.
- **Words from other languages get their NURL form** (AGORA-1378). `return`,
  `if`, `else`, `while`, `for`, `let`/`var`/`const` and `fn`/`def`/`func`
  used where a name was expected name the NURL construct (`^ expr`,
  `? cond { … } { … }`, `~ cond { … }`, `: type name value`,
  `@ name params → ret { … }`) instead of "undefined identifier".
- **Smaller diagnostic fixes** (AGORA-1378):
  - An unknown `println` suggests the builtin `nurl_println`, not the C
    near-miss `printf`.
  - A number passed where a string is expected leads with
    `( nurl_str_int x )` / `nurl_println_int`.
  - An operator written as a call, `( < n 2 )`, is quoted back as `< n 2`.
  - `@ main v → v` adds that a function with no parameters writes
    nothing before the `→`.
- **The import line a missing-type diagnostic offers is the whole of its
  fix** (AGORA-1378). In `: String a …` without the import, the message
  went on after the `$` line, and nurlapi's `fix.text` carried that prose
  with it. The import line now ends the message, and nurlapi takes only the
  ``$ `…` `` line. `tools/check_import_fixes.py` (in CI) adds every offered
  line to its test program and checks that the diagnostic goes away.
- **nurlfmt keeps a double- or single-quoted run as written** (AGORA-1378).
  `( nurl_println "hello" )` was formatted to `" hello "`, which made the
  source worse and padded the text nurlc offers between backticks. The
  formatter now treats a quoted run (to its closing quote on the line, or
  else to the next whitespace) as one word.
