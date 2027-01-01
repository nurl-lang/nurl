# Changelog

## [0.3.0] — 2027-01-01

- Reindeer lichens and Iceland moss are round cushions of fine stems that fork again and again, darker
  inside (`Build { Coral }`). They were mats of upright shoots, as mosses are, and far too white.
- **Breaking:** `Build` has a variant `Coral`; a match over all of its variants takes it up.

## [0.2.0] — 2027-01-01

- Dead pines that still stand: `pine_dead`, and `pine_weathered` for their silver wood.
- Beards of lichen on old spruces.
- Pines seen from afar take half the triangles for trunk and limbs.
- **Breaking:** `SpruceWays` has a field `beard`, how much lichen hangs from its limbs.
  `spruce_ways` sets it by age; who writes the struct out adds it before `seed`.

## [0.1.0] — 2027-01-01

Requires NURL 0.108.0.

First release: sixteen trees and tall shrubs of Finland with what they need and how they look
(`species.nu`), a grower for broad-leaved trees and junipers by age, site and season
(`grow.nu`), a Scots pine that grows year by year after the model LIGNUM (`pine.nu`), a Norway
spruce after measurements of Finnish stands (`spruce.nu`), and the simpler spruces, pines and
birches that worldgen 0.1 had (`tree.nu`, `sprig.nu`).
187 plants of the ground, from bilberry to water lily, and which of them stand on which soil
(`floor.nu`, `herbs.nu`).
