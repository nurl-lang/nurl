# Changelog

## [0.1.1] — 2026-12-30

Requires NURL 0.107.0.

### Fixed

- `scene_problem` tells of every number that names nothing: textures, scatters, joints, animations, splats, volumes, parents that lead in a ring. It looked at meshes and nodes alone.
- An animation of a node that is placed by a matrix goes on from where the matrix puts it.
- `part_join` gives each part the lists that only the other has; `part_split4` keeps joints, tangents, the second texture coordinates and morph targets.
- Nodes whose parents lead back to themselves stand on their own.
- Morphed normals have the length of one.

## [0.1.0] — 2026-12-30

Requires NURL 0.107.0.

First release.
