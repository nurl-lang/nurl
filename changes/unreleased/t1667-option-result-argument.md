### Fixed

- **A result over an option of a struct can be a function's argument** (AGORA-1667). With an error type that owns memory, passing a `!?A E` to a function made LLVM IR that clang refused (`expected '=' after name`): the type's name kept the `%` of `A`.
