### Fixed

- **A program's function may be named `drop`, `sealed`, `handle`, …** (AGORA-1437). The compiler keeps what it knows of a type under keys such as `drop##String` in the table that a method call is looked up in, so a call of a program's own `@ drop String a` was taken for a method call. `nurlc` accepted the program and wrote a call without a result type, which clang refused. 16 names were affected. A call is now a method call only when an `%` impl declares the method. Calling `( drop x )` on a type without a `% Drop` is refused by `nurlc` with a message.
