# Changelog

## [0.1.1] — 2026-12-31

Requires NURL 0.109.0.

- What a glTF, OBJ, STL, PLY or splat file decides the size of is asked for in one place,
  `src/budget.nu`, and `tests/bounded.sh` finds a line in those readers that makes something by
  itself without saying what bounds it.
- An OBJ of very many groups under an object of a long name is refused: each group kept the
  object's name, so 200,000 of them took half a gigabyte.
- A text STL of many `endsolid` lines no longer makes a table for all that is left of the file
  at each of them.

## [0.1.0] — 2026-12-30

Requires NURL 0.109.0.

First release.
