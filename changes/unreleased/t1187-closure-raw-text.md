### Added

- **Closures and raw text are certified** (AGORA-1187). nurl-cert and C.Elab now translate:
  - **Static captures:** a closure capturing an immutable binding of a literal holds the text's address by value. It is a view of static text (`.slice .int`), not an owned buffer captured by name. A closure that captures a literal and is handed back is now accepted (before, the checker refused it).
  - **View captures:** a closure capturing a raw string parameter its function only reads holds a copy of the view. A function handing such a closure back holds that view (`retclo`), and is no longer taken for a borrowed result.
  - **Raw text handed back by a closure:** the closure type's interface answers a view of what the receiver and its raw string arguments view. The caller copies it into owned text, as nurlc's `__nurl_ownstr` does. Each code must hand back a literal, a static capture or a raw string argument, and must not mark its answer owned.
  - **A `Vec` of Strings captured** by a closure.
  - **A function handing back a copy of a raw string parameter** (`ret_alias`, the parameters `lkind` names): a view of what the parameter views, `(j, .view)`. C.Elab still refuses its callers (stricter).

### Changed

- **A lending capture nurl-cert cannot model is unsupported.** A capture the environment owns by flag (2048), taken from a parameter the function does not take as `sink`, is lent by nurlc (`__capture_lends`). For any type other than a String, a `Vec` of numbers or raw text, nurl-cert and C.Elab now report it unsupported (`a lending capture of type …`) instead of packing the borrowed parameter by value, a term the checker refuses.
