# Changelog

## [0.1.4] — 2027-01-01

Requires NURL 0.109.0.

- USD asks `src/budget.nu`, too, as all readers do now: values, movements, and what was not
  counted before: the names of prims, joints and crowds, what is worked out for the corners of a
  mesh, and lists of variants. `tests/bounded.sh` looks at every reader.

## [0.1.3] — 2027-01-01

Requires NURL 0.109.0.

- Collada and 3MF ask `src/budget.nu`, too. Refused now are 3MF packages that name one packed
  part many times, that give a long name to very many nodes, or whose objects lie in a part of a
  very long name (252 KB took 2.9 GB); and Collada files with a long name on very many nodes.

## [0.1.2] — 2027-01-01

Requires NURL 0.109.0.

- FBX asks `src/budget.nu`, too: its arrays, its keys and what is worked out for the corners of
  its meshes count together. One mesh that is shown with thousands of materials is refused where
  it was made anew for each: 428 KB took 261 MB.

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
