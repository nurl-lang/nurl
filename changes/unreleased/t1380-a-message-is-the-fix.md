### Changed

- **A `?` statement whose block runs on needs its second block**
  (AGORA-1380). Without one, the statement on the next line was its else
  branch, and ran only where the condition was false:

  ```nurl
  ? > x 3 { ( nurl_println_int 1 ) }
  ( nurl_println_int 2 )      // ran only for x <= 3
  ```

  Migration: write `{}` behind the block. A chain of tests starts each one
  on the line of the `}` before it, `} ? cond { … } { … }`. The error says
  which of the two a place needs. A block that returns, breaks or continues
  needs no second one, and an else branch on the line of the `}` is taken as
  before.
- **A value that nothing takes is an error** (AGORA-1380): a name, an
  operator's result, a cast or a field read as a statement of its own, and
  whatever stands behind the value that a `^` returns, on its line. It was
  a warning, and the program did without it.
  Migration: bind the value, return it, or take it out. The exclusive or is
  `^^ a b`; `^ a b` returned `a`.
- **A binding whose value never comes is an error** (AGORA-1380):
  `: i y { ^ 5 }` returns from the function, and so did `: i a` with no value
  and a `^ 0` on the next line. A block that breaks, continues or stops the
  program is the same.
  Migration: a block's value is its last expression, without a `^`.
- **Every field has a name** (AGORA-1380). `: P { i x i }` took the second
  `i` for a field that nothing could read. Migration: name it.
- **`v` is no type of a value** (AGORA-1380): not of a binding, a field, a
  parameter, a payload or an element. LLVM refused the module. A function
  that returns nothing is `→ v` as before, and a generic one may be asked for
  it, `( fail [v] … )`, where the type is of its result only.
- **A `_` arm binds nothing** (AGORA-1380): `_ x → …` read `x` out of a
  variant nobody had named. Migration: `_ → …`, or name the variant.
- **A name at file scope is one thing** (AGORA-1380): a function, a global or
  an enum's variant. Two of them with one name were one symbol for LLVM.
  Migration: rename one.
- **A line written as another language writes it is answered in NURL**
  (AGORA-1380). Where an error stops the compile, nurlc reads the line once
  more as C, Rust, Go, Python and JavaScript write one, and says what the
  same code is in NURL, with the reader's own names: `Write '== a 3' for
  'a == 3'`, `Write '@ add i a i b → i {' for 'fn add(a: i64, b: i64) ->
  i64 {'`. It knows operators between their operands, calls, indexes,
  fields and methods, bindings and assignments with `=`, `+=` and `++`,
  `if`, `else if`, `while`, `for`, `match`, `return`, lambdas, slice
  literals, functions, structs, enums, comments, type names and printing.
  The parser's own message named what it met further on. A compile without
  an error does none of this.
- **An error about brackets is at the bracket** (AGORA-1380): the `{` that
  is never closed, the `(` still open where the next statement starts, the
  `}` that closes a function too early. They were reported where the parser
  gave up, often in the next function.
- **A name that does not change** is reported with the binding to write:
  `Write ': ~ i n' for ': i n' on line 2.`
- **A call with the wrong number of arguments** shows how the function is
  called: `'add' takes 2 arguments, '( add i i )', and this call has 1.`
- **An operator too few is answered with the whole line** (AGORA-1380).
  `^ | == n 0 == n 1 == n 6` returns after two tests. The error names the
  value, what is left over behind it, and the line to write: `Write '^ | |
  == n 0 == n 1 == n 6' for '^ | == n 0 == n 1 == n 6'`. The same for a binding, an assignment, a condition, an
  argument and the last value of a block. It pointed at the statement
  after, or asked whether an exclusive or was meant.
- **A type called as a function, and a name before its type** (AGORA-1380):
  `Write '@ P { 1 2 }' for '( P 1 2 )'`, `Write '@ !i s { T x }' for
  '( Ok x )'`, `Write 'i x' for 'x i'`, `Write ': s x `text`' …` for the
  binding `: s `text``, which has no name. A struct, an enum, a trait's
  method and a parameter list with commas or colons get the whole line.
- **A closure's parameter and result types are looked up** (AGORA-1380): an
  unknown one reached LLVM.
- **Every declaration reports its own quote.** A `"` stopped the compile at
  the first one of the file.
