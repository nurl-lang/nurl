### Fixed

- **`nurlc` no longer ends with `cannot open 'E file.nu'` in place of an error** (AGORA-1671). When a closure handed back a lent value that cannot be copied, or gave one to a capture, and its type was a result such as `!Res Err`, the second word of the type was read as a part of the file's name. The error is now shown, with its line.
