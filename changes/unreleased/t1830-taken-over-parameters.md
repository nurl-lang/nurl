### Fixed

- **`nurl-cert`, soundness: `nurlc --emit-core` says which parameters a function takes over or changes as the compiler itself checks it** (AGORA-1830). A function that handed its parameter to a thread in a closure read as one that only reads it, and `nurl-cert` could certify, conditionally, a program that used the value afterwards, which `nurlc` refuses; so did one whose result views a parameter in a way the older analysis did not name. Make conditional certificates again. The core IR is of format 5, and `nurl-cert` refuses an older one.
