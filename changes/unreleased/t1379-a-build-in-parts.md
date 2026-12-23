### Fixed

- **A program built in parts no longer stops in clang** (AGORA-1379). A
  helper that every part holds a copy of could read a constant that only
  one part held: `use of undefined value '@.__nurl_retdyn.57'`. Each part
  that has the copy has the constant now. `nurl.sh` builds larger programs
  in parts by default; `NURL_SPLIT=0` was the way round it.
