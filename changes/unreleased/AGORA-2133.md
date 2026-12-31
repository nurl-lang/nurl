### Fixed

- **`fs_copy_acl` on Windows** (std/fs, AGORA-2133): it copied nothing there and said it had
  succeeded. It copies the file's access list now, entries that came from the directory marked as
  such, and a list that takes nothing over from its directory goes on taking nothing. So a file
  that is written in a private place and then moved over another one is open to those the other
  one was open to, and to nobody else.
