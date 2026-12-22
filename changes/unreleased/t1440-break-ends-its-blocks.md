### Fixed

- **A view of a loop body's binding no longer outlives a `break` or a
  `continue`** (AGORA-1440). A slice of a `Vec` bound in the body, a
  closure that captured it or a struct viewing it, kept in a binding of
  an outer block and read after the loop, compiled and read freed memory
  when a `break` or a `continue` left the body. nurlc refuses it, as it
  does where the body runs to its end; the message names the `break` or
  the `continue`. A program that is refused read freed memory on that
  path: read the value before the exit, copy it, or give the outer
  binding a new value first. A binding a `;` defer reads lives until the
  defer runs, so a view of it is still accepted.
