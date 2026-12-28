### Added

- **nurl-cert 0.25.0: a program is certified though a module global of it has no
  term** (AGORA-1644). The global is a hole that the claims leave open, the functions
  that read it are left out by name, and the rest of the program is checked. Before,
  one such global left the whole program `unsupported`.
  With this, packages arima, embed, lua and pctiles have their first certificate.
