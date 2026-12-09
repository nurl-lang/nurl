### Added

- **formal B10: the runtime's printers and `nurl_str_int` are proved, no longer assumed** (AGORA-1169; `formal/B/RtOut.lean`, `formal/B/Summaries.lean`). Nine summary rows now hold a refinement to the A2 form the translation writes for them:
  - `nurl_print`, `nurl_println`, `nurl_eprint` and `nurl_eprintln` (`B.textOutM_ok`): the bytes written are exactly the text's, and the newline for the `ln` ones. Every read is inside the text's block and the heap is unchanged.
  - `nurl_print_int`, `nurl_println_int`, `nurl_eprint_int` and `nurl_eprintln_int`: the number's decimal text (`B.decText`) is written from a buffer on the C stack. Nothing of the heap is read.
  - `nurl_str_int` (`B.intStrM_ok`): one fresh block holds the number's decimal text and its NUL, and every other block is as it was.

  `formal/B/SUMMARIES.md` now has 43 proved rows and 5 assumed, where it had 34 and 14. A certificate of a program whose only runtime call is a printer has no `lib-summary` premise left on `M.safe`, `M.leak` or `M.race`. The forms in the table read `(.letv x (.expr i) rest)` for the printers and `(.letv x (.new .int) rest)` for `nurl_str_int`, not `(.letv _ (.expr (.var/.len/.slen a)) rest)` and its kin. These are the same statements: `i` is the argument's read, and a literal argument is still no statement.

  `nurl_str_to_int` stays `assumed`, for two reasons. It is libc's `atoll`, whose result ISO C leaves undefined for a value out of range. And the targets disagree: glibc, musl and the Windows CRT saturate, while the unikernel's nolibc wraps. A model would have to pick one.
