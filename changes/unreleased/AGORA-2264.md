### Fixed

- **nurl-cert assumes no function whose signature would leave out a change**
  (AGORA-2264): one that changes a Vec or a String through a slice it is
  handed, and a caller of a closure that changes its argument and has no term.
