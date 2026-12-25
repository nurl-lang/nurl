# NURL — Canonical Source Format (`nurlfmt`)

This page specifies the layout that `nurlfmt` produces. The rules are
fixed: there is no configuration.

`nurlfmt` normalises indentation, the spaces between tokens and the blank
lines between declarations. It keeps the line breaks the author wrote. NURL
has no precedence and no implicit grouping, so the formatter works on the
token stream and needs no parse tree.

---

## 1. Indentation

* **4 spaces per nesting level.** No tabs.
* A nesting level is opened by `{` and closed by `}`. Parentheses
  `(...)` and brackets `[...]` do **not** add indent levels.
* Top-level declarations sit at indent 0.
* A `}` that starts a line stands at the indent of the block that holds
  its `{`.

```nurl
@ fizzbuzz i n → v {
    : ~ i i 1
    ~ <= i n {
        : b div3 == 0 % i 3
        : b div5 == 0 % i 5
        ? & div3 div5 {
            ( nurl_print `FizzBuzz\n` )
        } ? div3 {
            ( nurl_print `Fizz\n` )
        } {
            ( nurl_print `\n` )
        }
        = i + i 1
    }
}
```

## 2. Inter-token spacing

* **One ASCII space between adjacent tokens on a line**, except where §3
  joins them and before a trailing comment (§8).
* `::` inside an identifier (`json::parse`) is part of the token and is
  kept as written.
* Operators and sigils that are tokens of their own (`!`, `^`, `~`, `\`,
  `.`, `#`, `?`, `??`, `=`, `:`, `;`, `Z`) take one space before the next
  token.
* A type sigil (`*`, `?`, `!`) joins the type after it where the formatter
  knows the position is a type: after `:`, `#`, `Z`, `@`, a return arrow
  `→` or another joined sigil, and among the parameters of an `&`
  declaration (`: *u p`, `→ !i s`, `: **u q`). Among the parameters of an
  ordinary function it is spaced: `@ f * u p ? T x → v`. `??` is one token
  and is always spaced: `: ?? i y`. The `%` of a trait
  object joins its trait in every type position: `@ f %Pet p → v`.

## 3. Spaces inside delimiters

| Form                | Canonical shape         |
|---------------------|-------------------------|
| Call                | `( fn arg arg )`        |
| Slice literal       | `[T \| 1 2 3]`          |
| Empty slice         | `[T \|]`                |
| Generic instantiation (type position) | `( Vec i )` |
| Type-argument list (call site) | `( id [i] 42 )` |
| Type-parameter list (declaration) | `[T]` / `[A B]` |
| Aggregate / enum constructor | `@ Rect { 3 7 }` |
| Function type       | `( @ R P )`             |
| Block on one line   | `{ stmt stmt }`         |
| Empty pair          | `{}` `()` `[]`          |

Parentheses and braces take one space inside each delimiter. Brackets take
none. An empty pair on one line closes up.

## 4. Newlines and statements

* The formatter adds no line break inside a declaration and removes none.
  Two statements on one line stay on one line, and so do match arms.
* An opening `{` and a closing `}` stay on the line where they stand.
* The two breaks it changes: a line break between `&` with its library tag
  and the `@` that follows, and one before the `:` of a supertrait clause,
  are removed.

## 5. Blank lines

* A **top-level declaration** (`$`, `&`, `%`, `@`, `:`, with its `pub`,
  `simd`, `inline`, `unsafe` or `raw` prefix) has one blank line above it.
* Consecutive declarations of the same kind `$` or `:` keep what the
  author wrote: packed lines stay packed. A declaration under a comment
  stays under it.
* Anywhere, several consecutive blank lines collapse to one.
* No line has trailing whitespace, except inside a comment (§8).
* The file ends with one `\n`.

## 6. Long lines

`nurlfmt` does not wrap long lines. A call `( fn arg arg )` can be broken
between any two arguments by hand, and the break is kept.

## 7. Line breaks inside expressions

A line break inside an expression is kept, and the continuation is indented
to the level of the surrounding block. Indentation is a function of brace
depth alone (§1).

<!-- doctest-prelude
@ a → v {}
@ b → v {}
@ c → v {}
: b div3 T
: b div5 F
-->
```nurl
// Before
? & div3 div5
        { ( a )
    } ? div3
        { ( b ) }
        { ( c ) }
```

<!-- doctest-prelude
@ a → v {}
@ b → v {}
@ c → v {}
: b div3 T
: b div5 F
-->
```nurl
// After
? & div3 div5
{ ( a )
} ? div3
{ ( b ) }
{ ( c ) }
```

## 8. Comments

`//` runs to the end of the line. There are no block comments.

* A **trailing comment** stays on its line, two spaces after the token
  before it:
  ```nurl
  : i n 0  // counter
  ```
* A **comment on its own line** stays there, at the indent of its block:
  ```nurl
  // Boot-time setup. Plants index.html on first run.
  @ setup_public_dir → v {
      // …
  }
  ```

The text of a comment is kept byte for byte, trailing spaces included.

## 9. String literals

A backtick-delimited string is one token and is emitted as written, its
escapes included.

## 10. Negative numeric literals

A `-` directly before a digit belongs to the literal: `-7`, `-3.14`.
Binary minus stands alone: `- a b`.

## 11. Idempotence

Formatting is idempotent, and it does not change the program:

* `nurlfmt(nurlfmt(x)) == nurlfmt(x)`, byte for byte;
* the formatted file compiles to the same LLVM IR as the original.

`compiler/tests/nurlfmt_idempotent.sh` checks both over `stdlib/`,
`examples/`, `compiler/tests/` and `compiler/nurlc.nu`; run it after a
change to the formatter. CI runs `compiler/tests/nurlfmt_check.sh`, which
requires every tracked `.nu` file outside `bench/` to be canonical.

---

## Worked example

### Before

```nurl
// rough indentation, mixed widths, decorative columns
:   Counter {  i n   i max }
@ inc_counter Counter c → Counter {
   : ~ Counter r c
   = . r n   + . r n 1
       ^ r
}

@ main → i {
  : ~ Counter c @ Counter { 0 10 }
  = c (inc_counter c)


  = c ( inc_counter   c )
  ^ . c n
}
```

### After

```nurl
// rough indentation, mixed widths, decorative columns
: Counter { i n i max }

@ inc_counter Counter c → Counter {
    : ~ Counter r c
    = . r n + . r n 1
    ^ r
}

@ main → i {
    : ~ Counter c @ Counter { 0 10 }
    = c ( inc_counter c )

    = c ( inc_counter c )
    ^ . c n
}
```

---

## CLI

```text
nurlfmt [OPTIONS] [FILE...]

Options:
    --check         Exit 0 if the input is canonical, 1 otherwise. Names
                    each file that needs reformatting on stderr and prints
                    no source.
    --write         Reformat each FILE in place. Without it the formatted
                    source goes to stdout.
    --stdin         Read one source from stdin; combines with --check.
                    Takes no FILE and no --write.
    --              End of options; the rest are file paths.
    --help          Print the usage.
    --version       Print the toolchain version (-v too).
```

With no FILE and no `--stdin`, `nurlfmt` reads stdin and writes stdout.

Exit codes:

* `0` — success (formatted output written, or `--check` passed).
* `1` — `--check` found non-canonical input.
* `2` — usage error, I/O error or a NUL byte in the source.

`--check` and `--write` are mutually exclusive; `--write` requires file
paths. Unknown options are errors. A file that cannot be read or that holds
a NUL byte is left as it is. Writing a file that is already canonical leaves
its modification time unchanged.

`tools/nurlfmt/format.nu` exposes `format_source String → String`. It
borrows the source and returns an owned result.
