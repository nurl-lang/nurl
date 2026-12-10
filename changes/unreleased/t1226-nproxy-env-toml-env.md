### Added

- **`stdlib/ext/toml_env.nu`: `${NAME}` in a TOML document, filled from the environment (or any lookup) before it is parsed** (`toml_expand_env`). The forms are `${NAME}`, `${NAME:-default}` and `$${` for a literal. An unset variable with no default is an error that names its line. A value inside a basic string is escaped, so it cannot end the string or add a key; one that cannot stand in a literal string is refused; comments are left alone. nproxy reads its configuration through it.

### Fixed

- `unikernel/runtime_bare.c`: std/signal.nu's handler API links in a guest and a nolibc build. A handler cannot be armed (`signal_install` answers -1, as on WASI), and no signal is ever pending. A program that installs handlers — nproxy's graceful stop — builds as a unikernel image.
