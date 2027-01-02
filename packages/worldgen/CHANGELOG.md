# Changelog

## [0.3.3] — 2027-01-02

- `road.nu`: `road_into` finds where the one forest road of a land can come in over its edge and end, 200 to 500 m
  inside, where lorries can turn; `road_along` lays one along a line that is given, `roads_joined` brings those that
  meet to one height there, and `roads_level` makes the ground under all of them even.
- `given.nu`: `world_given` makes a world of a land that is given, out of a map, say: its lakes get beds, its mires,
  rock, cliffs and open ground are as they are told to be, and the rest is worked out as for any other.
- `boulders.nu`: large stones: `boulders_strewn` lays what the ice left and the frost broke off all over a land, alone, in
  groups, and as fields under its steep places; `boulder_alone`, `boulder_group`, `boulder_field` and `boulders_fallen` lay
  them where one is told.

## [0.3.2] — 2027-01-01

- Takes its plants from flora 0.4.

## [0.3.1] — 2027-01-01

- Takes its plants from flora 0.3.

## [0.3.0] — 2027-01-01

- Mires (`mires.nu`, `Plan.mires`, 0 … 1; 0, as `plan_new` has it, leaves the land as it was):
  small waters grown over, and plains of some hundred metres round them with a net of strings,
  wet hollows, pools and wooded islands. Peat feeds plants little (`habitat_at`).
- `places.nu`: what people left in the land: open huts, lean-tos, old boats on the shore, and the
  paths between them (`places_of`, `path_between`, `places_level`).
- **Breaking:** `Plan` has a field `mires`; who writes the struct out adds it at the end.

## [0.2.0] — 2027-01-01

- **Breaking:** `tree.nu` and `sprig.nu` are in the package `flora`. Write
  `deps/flora/src/tree.nu` for `deps/worldgen/src/tree.nu`, likewise `sprig.nu`, and add
  `flora` to `nurl.toml`.
- `sites.nu`: what each place is to a plant. `habitat_at` gives soil, water, light and slope,
  in the shares forest types have in Finland; `tree_odds` says which species stand there and
  `wood_years` how old the wood is.
- `log_part_in`: a fallen trunk of as many sides and rings as asked for.
- Trees stand straight, as most do; one in two hundred is bent for good (`BENT_SHARE`,
  `growth_bent`). Until now each species had a few forms, some of them bent, so a wood was
  full of the same crooked birch.
- Which way water runs is found in little more than half the time: what is known of a
  place stands side by side in memory. The land and its waters stay as they were, to the last bit.

## [0.1.0] — 2026-12-30

Requires NURL 0.107.0.

First release.
