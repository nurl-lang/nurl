### Changed

- **nurlc prints nothing about a program it accepts** (AGORA-1991). What used
  to be a warning is fixed at its cause, an error, or part of `--lint`:
  - A loop that walks a string with `nurl_str_get` costs what one `strlen`
    does. The compiler keeps, beside the binding, how much of the string holds
    no NUL; it also makes `( nurl_str_len x )` in the loop's condition one
    byte's look. 4 MB walked byte by byte took time by the square of its size
    and takes 15 ms.
  - **Breaking:** a store into a field of a copy (a by-value parameter, a loop
    element, a `??` payload, a binding of a lend, a closure's capture) that
    nothing reads after it is an error. It never had an effect. Declare the
    parameter `inout`, store where the value lives, or delete the line. A copy
    that is read again takes stores as before, and no longer warns.
  - A `:` binding that takes a parameter's name is reported by `--lint` only.
- **Breaking:** a function named with two underscores is private to its file:
  another file's call to it is an error, also where only one file defines the
  name. Name what files share with one underscore (`_name`).

### Removed

- **Breaking:** `nurlc --no-borrowck`: the borrow checker is always on. So are
  gone `--no-strict-arity`, the no-ops `--strict-arity` and `--borrowck`, and
  `NURL_SOUND=0`. Drop the flag; report a correct program that is refused.
- **Breaking:** `utf8_decode`, which measured the whole string for every
  character. Write `( utf8_decode_at ( slice_of_str s ) pos )`, with the view
  made before a loop.
