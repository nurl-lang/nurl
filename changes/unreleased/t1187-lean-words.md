### Performance

- **`Elab.lean`'s words leave out what the kernel never reads** (AGORA-1187). The words of `Program.core` (`cert_words`, `words.nu`) are what the kernel elaborates `Cert.elab` from. Every type the kernel looks up scans all of their top-level lines. They now leave out three kinds of line:
  - `prim` lines: no rule of `C.Elab` reads them.
  - A `ty` line of a type named `%…` or `{ … }` that no printed line could name (`__wd_tyrefs`). It is kept when one could, closed over the `ty` lines printed. A line the kernel checks on every line, named or not, is always kept: one of a shape `tyOk` refuses, or whose drops say `d` (`dOnlyOf`) or `k` (a hooked handle). So a refusal the kernel would make is still made (`__wd_ty_quiet`).
  - In an unconditional certificate, the records of the library functions the program calls. `progOfS` leaves them out when nothing is assumed, so only a conditional certificate's stubs read them.
  - In a conditional certificate, a called library function the translation leaves out because its stub cannot be built (`cert_words`'s `take`, the translation's stubs). It is left out whole, like a library function nothing calls. `C.Elab` leaves it out of the program either way: a translated call of it is refused and a stub's call of it is read off its summary. A networked example's words were mostly such functions' records.
  - A top-level `ty` line of a plain scalar (`__wd_scalar_ty`): no name of `%`, `{` or `*`, no fields, no variants, drops of neither `d` nor `k`. Neither the translator nor `C.Elab` looks a number's type up by name.
- **`C.Elab.elabLTA` makes the program's setup and its library stubs once** (AGORA-1187). Its first pass sets up `prog0` and builds each library function's stub to find the ones to leave out. When none is left out, as in every certificate's words now, that setup and those stubs are the program's, and they are taken as they are instead of being made a second time. The result is the same function of the same words. No statement changed.
- **certify hashes formal/'s tree beside Lean** (AGORA-1187). The `formal_tree` hash in the manifest is taken on the thread of the second nurlc run, while the translation and Lean run, instead of after Lean. It reads only formal/'s sources, which no step writes, so the hash is the same.
- **The words leave out a function's `line` statements** (AGORA-1187). A `line` statement inside a function only names the source line the next statement came from. Every reading of `elabIR` passes over it, and no index `elabIR` takes into a body points at one. The words held one for every five to seven other lines, and the kernel read each one in every pass over its function. Only a statement whose operand is a line number alone, as nurlc prints it, is left out. One with any other operand is kept: the check after a drop reads every word of the lines after it for a variable (`lineIds`) and refuses on one, so that refusal is still made (`__wd_line_num`).
- **`C.Elab` steps through a statement by its kind** (AGORA-1187). The kernel instantiates a definition's whole body each time it unfolds it. `go`, `rhsS`, the body parser, `readFns`, the stub scan (`stubScan`, `stubRv`) and a few one-line checks were each one large definition with a case for every kind of line. They are now a small dispatch on the line's first word, and one definition for each kind. The kernel instantiates only the case it takes. A `v` line's type is read by `lastOf`, which carries no proof of non-emptiness the way `List.getLast?` does.
- **A summary is looked up by number** (AGORA-1187). `Summary.val` decoded every `key=value` word of a function's summary into bytes, split it at `=`, and compared keys byte by byte. It now keeps the words as numbers. A word starts with `key=` exactly when its low `key.length + 1` bytes are those of `key=` and it holds more bytes than those. That is one GMP remainder and one quotient, and only the value's bytes are read. The answer is the same on every word (`Summary.val`'s examples include a word without `=`, a longer key and an empty value).
- **certify builds formal/ while nurlc runs** (AGORA-1187). Lake's build of every module a check may import is started on its own thread at the start of certify. The checks then find formal/'s build made from the tree in this run and do not ask lake again.

  `elabIR` answers the same on every certify program and hole probe (`tools/ncore/elab_parity.sh`, which also runs it on every line). translate_test 1c checks the rule against a Python reading of it. `nurl-cert verify` writes the words again with the same rule.
  - Measured with `nurl-cert certify` against the base recorded before the first change, interleaved runs (median of 3; peak memory, the largest of 3):

    | program | base | now |
    |---|---|---|
    | `gameoflife` | 4.03 s, 526 MB | 3.93 s, 504 MB |
    | `sand` | 5.16 s, 613 MB | 3.99 s, 540 MB |
    | `doomfire` | 4.82 s, 617 MB | 3.69 s, 543 MB |
    | `pixels_demo` | 5.01 s, 609 MB | 4.19 s, 546 MB |
    | `math_basic` | 1.78 s, 429 MB | 3.05 s, 518 MB |
    | `transport` | 4.59 s, 444 MB | 4.15 s, 467 MB |
    | `replicated_counter` | 4.60 s, 452 MB | 4.53 s, 497 MB |
    | `audio_tone` | 2.48 s, 484 MB | 3.18 s, 510 MB |
    | sum | 32.47 s (33.31 s CPU), 4174 MB | 30.71 s (32.42 s CPU), 4125 MB |

    On `math_basic`, `transport`, `replicated_counter` and `audio_tone` the base's kernel gave up on `Cert.elab` early and the bundle carried none. The certificate now carries it, with `main` proved instead of assumed. On `math_basic` that is the kernel building 22 functions (21 library stubs), 1.06 s and 130 MB of the run. Programs the base left unsupported now certify: `ws_client` and `supervisor`.
  - **Migration:** a bundle's `Elab.lean` changes, so `verify` refuses one made by an earlier `nurl-cert`. Run `nurl-cert certify` on the program again. No bundle is committed in the repository.
