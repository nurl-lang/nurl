### Fixed

- **A Windows program can use a path of more than 260 characters** (AGORA-2228), where the machine allows it (`LongPathsEnabled`). No program NURL linked said that it takes them, so Windows refused each one: making the directory, opening, listing, renaming, removing. nurlc and the other tools had the same limit.
- **On Windows, a name of more than 259 bytes no longer ends a directory listing** (AGORA-2228). A name may have 255 characters, which is up to 765 bytes in UTF-8 (87 Japanese characters are enough to pass the limit). `dir_list` left out such a file and every entry after it and reported no error; `fs_glob` and `dir_remove_all` go by that list.
