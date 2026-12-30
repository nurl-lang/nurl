### Fixed

- **A returned literal may name a parameter that cannot be copied by a second name, whatever the literal is** (AGORA-1720). `: H b a  ^ @ E { Yes b }` was refused though `^ @ E { Yes a }` was not, and `^ @ ?H { T a }`, `^ @ !H E { T a }` were refused by either name. An option or a result over the parameter is lent to the caller as a struct over it is.
