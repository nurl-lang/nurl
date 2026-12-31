# flora

Plants of the north as geometry, in pure NURL: what each species needs, how it looks, and a
grower that makes one of any age for the place it stands in.

```
$ `deps/flora/src/grow.nu`

: TreeKind rowan ( tree_species ROWAN )
: ~ Habitat here ( habitat_new )          // bilberry wood, fresh soil, half shade, summer
= . here light 0.9                        // …in the open
: Grown g ( tree_raised rowan here 25.0 7 )     // 25 years, seed 7
: Mesh m ( tree_mesh_of g ( tree_paint scene rowan ) 60000 0.004 7 )
```

`Habitat` is the place: how rich the soil is, how wet, how much light there is, the slope and
whether it faces south, how far north it lies, and the time of year. `tree_suits` says how
well a species does there, `tree_high` how high it is after so many years. A tree among others
goes up and loses its lower limbs; one in the open spreads. Old crowns are broad, old bark is
furrowed. In autumn leaves take the colours of their species.

`tree_mesh_of` makes every leaf, in as many triangles as you allow; fewer leaves are larger,
so the crown stays as dense. `tree_sprays` makes short twigs with their leaves on one blade,
for a renderer that cuts them out (`packages/world3d`, `src/fly_light.nu`).

## Species

| constant | in Finnish | Latin | grown, m |
|---|---|---|---|
| `PINE` | mänty | Pinus sylvestris | 15–30 |
| `SPRUCE` | kuusi | Picea abies | 15–30 |
| `SILVER_BIRCH` | rauduskoivu | Betula pendula | 8–25 |
| `DOWNY_BIRCH` | hieskoivu | Betula pubescens | 5–20 |
| `ASPEN` | haapa | Populus tremula | 5–25 |
| `GREY_ALDER` | harmaaleppä | Alnus incana | 3–18 |
| `BLACK_ALDER` | tervaleppä | Alnus glutinosa | 5–25 |
| `GOAT_WILLOW` | raita | Salix caprea | 4–15 |
| `ROWAN` | pihlaja | Sorbus aucuparia | 3–12 |
| `BIRD_CHERRY` | tuomi | Prunus padus | 4–15 |
| `JUNIPER_TREE` | kataja | Juniperus communis | 0.7–8 |
| `LINDEN` | metsälehmus | Tilia cordata | 15–30 |
| `MAPLE` | metsävaahtera | Acer platanoides | 10–20 |
| `OAK` | metsätammi | Quercus robur | 10–25 |

Spruces and pines are grown by `tree.nu`, limb by limb with their needles; the others by
`grow.nu`.

## The forest floor

`floor.nu` has what grows under the trees. `floor_suits` says how much of the ground a kind
takes at a place, `floor_mesh` makes a patch of it: some stems of a dwarf shrub, one fern, one
tussock, in 100–800 triangles.

| constant | in Finnish | Latin | high, cm |
|---|---|---|---|
| `BILBERRY` | mustikka | Vaccinium myrtillus | 26 |
| `LINGONBERRY` | puolukka | Vaccinium vitis-idaea | 14 |
| `CROWBERRY` | variksenmarja | Empetrum nigrum | 16 |
| `BOG_BILBERRY` | juolukka | Vaccinium uliginosum | 40 |
| `LING` | kanerva | Calluna vulgaris | 30 |
| `LABRADOR_TEA` | suopursu | Rhododendron tomentosum | 65 |
| `TWINFLOWER` | vanamo | Linnaea borealis | 7 |
| `WOOD_SORREL` | käenkaali | Oxalis acetosella | 8 |
| `MAY_LILY` | oravanmarja | Maianthemum bifolium | 13 |
| `LILY_OF_THE_VALLEY` | kielo | Convallaria majalis | 24 |
| `WOOD_ANEMONE` | valkovuokko | Anemone nemorosa | 15 |
| `CLOUDBERRY` | hilla | Rubus chamaemorus | 15 |
| `HAIR_GRASS` | metsälauha | Avenella flexuosa | 42 |
| `WOOD_REED` | metsäkastikka | Calamagrostis arundinacea | 95 |
| `COTTON_GRASS` | tupasvilla | Eriophorum vaginatum | 45 |
| `BOTTLE_SEDGE` | pullosara | Carex rostrata | 70 |
| `BUCKLER_FERN` | metsäalvejuuri | Dryopteris carthusiana | 45 |
| `LADY_FERN` | hiirenporras | Athyrium filix-femina | 75 |
| `OSTRICH_FERN` | kotkansiipi | Matteuccia struthiopteris | 105 |
| `BRACKEN` | sananjalka | Pteridium aquilinum | 90 |
| `OAK_FERN` | metsäimarre | Gymnocarpium dryopteris | 20 |
| `WOOD_HORSETAIL` | metsäkorte | Equisetum sylvaticum | 36 |

## Where the numbers come from

- Heights, ages and leaf sizes: UPM, *Metsiemme puita*; Suomen Metsäyhdistys, *Betulasta
  Pinukseen*.
- Heights and leaves of the floor's plants: LuontoPortti; Wikipedia in Finnish, German and
  English; Go Botany (plants of New England) and Biota of New Zealand where those give none.
- What grows on which soil: Luonnontieteellinen keskusmuseo, *Metsätyyppien määrittäminen*.

How often a species is met where it can grow, and where on the scales of soil and water its
limits lie, is set by hand from those descriptions. Of trees, `often` is set so that woods made by
`packages/worldgen` have shares near those of Finland's forests; it is no measured number.

## Tests

`tests/flora_test.sh` runs the checks of `tests/check.nu`, once with the sanitizers.
`tests/look.nu` draws species side by side with `packages/pathtrace`.
