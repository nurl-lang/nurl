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
for a renderer that cuts them out.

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
| `WYCH_ELM` | vuorijalava | Ulmus glabra | 15–25 |
| `ASH` | saarni | Fraxinus excelsior | 15–25 |

Spruces are grown by `spruce.nu`, pines by `pine.nu` (simpler ones of both by `tree.nu`), the others
by `grow.nu`.

## The pine

`pine.nu` grows a Scots pine year by year, shoot by shoot, as the model LIGNUM does:

```
$ `deps/flora/src/pine.nu`

: PineTree p ( pine_grow ( pine_ways here 80.0 0.5 7 ) )   // 80 years, in a wood half closed, seed 7
: Mesh m ( pine_mesh p ( pine_paint scene ) ( pine_look_near ) )
```

Needles photosynthesise by the light that reaches them, all that lives respires, and what is
left becomes shoots, wood and roots. How many buds open, how long shoots grow and how thick
every segment gets follows from that; no crown is drawn by hand. So a pine in a field keeps its
limbs down to the ground and grows thick, one in a wood loses them and gets a bare trunk, an
old one stops rising and its crown grows round. `browsed` is for how many winters elk eat its
shoots; the highest that is left then leads.

`pine_look_near` draws every needle, `pine_look_game` and `pine_look_far` brushes of them.
On a lingonberry heath, seed 5:

| years | in the open: height, girth at the breast | in a dense wood (0.85) |
|---|---|---|
| 10 | 2.5 m, 1 cm | 1.7 m, 1 cm |
| 15 | 4.7 m, 5 cm | 3.1 m, 1 cm |
| 45 | 15.9 m, 20 cm | 11.6 m, 7 cm |
| 80 | 21.8 m, 27 cm | 17.3 m, 11 cm |
| 130 | 24.5 m, 33 cm | 20.0 m, 14 cm |

Girth is given as the diameter. The paper's model is for trees of some fifteen years; what older ones
need besides is told at the head of `pine.nu`, and which of its numbers are set by hand.

## The spruce

`spruce.nu` grows a Norway spruce limb by limb and twig by twig:

```
$ `deps/flora/src/spruce.nu`

: SpruceTree t ( spruce_grow ( spruce_ways here 80.0 0.8 7 ) )   // 80 years, in a wood 0.8 closed, seed 7
: Mesh m ( spruce_mesh t ( spruce_paint scene ) ( spruce_look_game ) )
```

In a wood its limbs are as long as those measured in Finnish stands, and the lower ones die; alone
it keeps them down to the ground until it is very old, and is half as wide as it is high. Limbs
grow longer towards the light, which comes from +x: turn the tree so. `comb` in its ways says how
its twigs hang, from level like a plate to straight down like a comb. `spruce_look_near` draws
needles, the other two looks blades to cut them out of. The head of `spruce.nu` says which numbers
are measured and which are set by eye.

## The forest floor

`floor.nu` has what grows under the trees. `floor_suits` says how much of the ground a kind
takes at a place, `floor_mesh` makes a patch of it: some stems of a dwarf shrub, one fern, one
tussock, in 50–2000 triangles.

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

`herbs.nu` has 165 more, by number (`floor_kind`, from `FLOOR_OWN` on): shrubs, herbs, grasses,
ferns, mosses and lichens of woods, mires, shores, water, meadows and fells.

<details><summary>All of them</summary>

kiiltopaju (*Salix phylicifolia*), pohjanpaju (*Salix lapponum*), tunturipaju (*Salix glauca*),
virpapaju (*Salix aurita*), tuhkapaju (*Salix cinerea*), mustuvapaju (*Salix myrsinifolia*),
halava (*Salix pentandra*), siropaju (*Salix repens*), vaivaiskoivu (*Betula nana*), vadelma
(*Rubus idaeus*), metsäruusu (*Rosa majalis*), pohjanpunaherukka (*Ribes spicatum*),
taikinamarja (*Ribes alpinum*), mustaherukka (*Ribes nigrum*), lehtokuusama (*Lonicera
xylosteum*), korpipaatsama (*Frangula alnus*), koiranheisi (*Viburnum opulus*), pähkinäpensas
(*Corylus avellana*), näsiä (*Daphne mezereum*), tyrni (*Hippophae rhamnoides*), suomyrtti
(*Myrica gale*), järviruoko (*Phragmites australis*), leveäosmankäämi (*Typha latifolia*),
järvikaisla (*Schoenoplectus lacustris*), ulpukka (*Nuphar lutea*), pohjanlumme (*Nymphaea
candida*), uistinvita (*Potamogeton natans*), keltakurjenmiekka (*Iris pseudacorus*), rantakukka
(*Lythrum salicaria*), ranta-alpi (*Lysimachia vulgaris*), terttualpi (*Lysimachia
thyrsiflora*), ratamosarpio (*Alisma plantago-aquatica*), sarjarimpi (*Butomus umbellatus*),
rantapalpakko (*Sparganium emersum*), ruokohelpi (*Phalaris arundinacea*), rantavehnä (*Leymus
arenarius*), lehtovirmajuuri (*Valeriana sambucifolia*), merisaunio (*Tripleurospermum
maritimum*), suola-arho (*Honckenya peploides*), metsätähti (*Trientalis europaea*),
kangasmaitikka (*Melampyrum pratense*), metsämaitikka (*Melampyrum sylvaticum*), kultapiisku
(*Solidago virgaurea*), yövilkka (*Goodyera repens*), isotalvikki (*Pyrola rotundifolia*),
pikkutalvikki (*Pyrola minor*), nuokkutalvikki (*Orthilia secunda*), tähtitalvikki (*Moneses
uniflora*), mäntykukka (*Monotropa hypopitys*), maitohorsma (*Chamaenerion angustifolium*),
ahomansikka (*Fragaria vesca*), lillukka (*Rubus saxatilis*), mesimarja (*Rubus arcticus*),
metsäkurjenpolvi (*Geranium sylvaticum*), metsäorvokki (*Viola riviniana*), suo-orvokki (*Viola
palustris*), sinivuokko (*Hepatica nobilis*), sudenmarja (*Paris quadrifolia*), mustakonnanmarja
(*Actaea spicata*), kevätlinnunherne (*Lathyrus vernus*), tesma (*Milium effusum*),
nuokkuhelmikkä (*Melica nutans*), kevätpiippo (*Luzula pilosa*), lehtotähtimö (*Stellaria
nemorum*), metsätähtimö (*Stellaria longifolia*), jänönsalaatti (*Mycelis muralis*),
pohjansinivalvatti (*Cicerbita alpina*), lehtoukonhattu (*Aconitum lycoctonum*), mesiangervo
(*Filipendula ulmaria*), karhunputki (*Angelica sylvestris*), suokeltto (*Crepis paludosa*),
huopaohdake (*Cirsium heterophyllum*), suo-ohdake (*Cirsium palustre*), lehtopalsami (*Impatiens
noli-tangere*), velholehti (*Circaea alpina*), kevätlinnunsilmä (*Chrysosplenium
alternifolium*), mukulaleinikki (*Ficaria verna*), keltavuokko (*Anemone ranunculoides*),
pystykiurunkannus (*Corydalis solida*), imikkä (*Pulmonaria obscura*), kalliokielo (*Polygonatum
odoratum*), sianpuolukka (*Arctostaphylos uva-ursi*), ahokissankäpälä (*Antennaria dioica*),
riidenlieko (*Lycopodium annotinum*), katinlieko (*Lycopodium clavatum*), keltalieko
(*Diphasiastrum complanatum*), ketunlieko (*Huperzia selago*), kivikkoalvejuuri (*Dryopteris
filix-mas*), isoalvejuuri (*Dryopteris expansa*), korpi-imarre (*Phegopteris connectilis*),
kallioimarre (*Polypodium vulgare*), järvikorte (*Equisetum fluviatile*), lehtokorte (*Equisetum
pratense*), kangaskorte (*Equisetum hyemale*), viitakastikka (*Calamagrostis canescens*),
hietakastikka (*Calamagrostis epigejos*), korpikastikka (*Calamagrostis purpurea*), siniheinä
(*Molinia caerulea*), lampaannata (*Festuca ovina*), nurmirölli (*Agrostis capillaris*),
nurmilauha (*Deschampsia cespitosa*), jäkki (*Nardus stricta*), pallosara (*Carex globularis*),
jokapaikansara (*Carex nigra*), jouhisara (*Carex lasiocarpa*), mutasara (*Carex limosa*),
viiltosara (*Carex acuta*), sormisara (*Carex digitata*), jouhivihvilä (*Juncus filiformis*),
röyhyvihvilä (*Juncus effusus*), tupasluikka (*Trichophorum cespitosum*), luhtavilla
(*Eriophorum angustifolium*), seinäsammal (*Pleurozium schreberi*), metsäkerrossammal
(*Hylocomium splendens*), sulkasammal (*Ptilium crista-castrensis*), kangaskynsisammal
(*Dicranum polysetum*), korpikarhunsammal (*Polytrichum commune*), korpirahkasammal (*Sphagnum
girgensohnii*), ruskorahkasammal (*Sphagnum fuscum*), lehtoruusukesammal (*Rhodobryum roseum*),
palleroporonjäkälä (*Cladonia stellaris*), harmaaporonjäkälä (*Cladonia rangiferina*),
valkoporonjäkälä (*Cladonia arbuscula*), isohirvenjäkälä (*Cetraria islandica*), suokukka
(*Andromeda polifolia*), isokarpalo (*Vaccinium oxycoccos*), vaivero (*Chamaedaphne
calyculata*), pyöreälehtikihokki (*Drosera rotundifolia*), pitkälehtikihokki (*Drosera
anglica*), raate (*Menyanthes trifoliata*), kurjenjalka (*Comarum palustre*), rentukka (*Caltha
palustris*), vehka (*Calla palustris*), leväkkö (*Scheuchzeria palustris*), valkopiirtoheinä
(*Rhynchospora alba*), siniyökönlehti (*Pinguicula vulgaris*), luhtakuusio (*Pedicularis
palustris*), täpläkämmekkä (*Dactylorhiza maculata*), vilukko (*Parnassia palustris*), rätvänä
(*Potentilla erecta*), lapinvuokko (*Dryas octopetala*), uuvana (*Diapensia lapponica*),
tunturikohokki (*Silene acaulis*), sammalvarpio (*Harrimanella hypnoides*), kurjenkanerva
(*Phyllodoce caerulea*), sielikkö (*Kalmia procumbens*), vaivaispaju (*Salix herbacea*),
verkkolehtipaju (*Salix reticulata*), riekonmarja (*Arctous alpina*), jääleinikki (*Ranunculus
glacialis*), hapro (*Oxyria digyna*), ruusujuuri (*Rhodiola rosea*), lääte (*Saussurea alpina*),
tunturivihvilä (*Juncus trifidus*), nurmitatar (*Bistorta vivipara*), kullero (*Trollius
europaeus*), päivänkakkara (*Leucanthemum vulgare*), niittyleinikki (*Ranunculus acris*),
kissankello (*Campanula rotundifolia*), siankärsämö (*Achillea millefolium*), koiranputki
(*Anthriscus sylvestris*), särmäkuisma (*Hypericum maculatum*), ruusuruoho (*Knautia arvensis*),
niittynätkelmä (*Lathyrus pratensis*), puna-apila (*Trifolium pratense*)

</details>

## Where the numbers come from

- The pine's growth: Perttunen, Sievänen, Nikinmaa, Salminen, Saarenmaa, Väkevä 1996, *LIGNUM: a
  tree model based on simple structural units*, Annals of Botany 77, 87–98; for older trees
  Sievänen, Perttunen, Nikinmaa, Kaitaniemi 2008, Functional Plant Biology 35, 964–975.
- The spruce's limbs, crown and girth: Kantola 2008, *The structure of Norway spruce (Picea abies
  [L.] Karst.) stems in relation to wood properties of sawn timber*, Dissertationes Forestales 70;
  its whorls and the angles of its limbs: W. Kurth's empirical growth grammar of young spruces
  (wkurth.grogra.de).
- Heights, ages and leaf sizes: UPM, *Metsiemme puita*; Suomen Metsäyhdistys, *Betulasta
  Pinukseen*.
- Heights and leaves of the floor's plants: LuontoPortti; Wikipedia in Finnish, German and
  English; Go Botany (plants of New England) and Biota of New Zealand where those give none.
  Where no source gives a size (about half of the 165 lack one number or more, mostly how wide
  a leaf is), it is that of plants built alike.
- What grows on which soil: Luonnontieteellinen keskusmuseo, *Metsätyyppien määrittäminen*.

How often a species is met where it can grow, and where on the scales of soil and water its
limits lie, is set by hand from those descriptions. Of trees, `often` is set so that woods made by
`packages/worldgen` have shares near those of Finland's forests; it is no measured number.

## Tests

`tests/flora_test.sh` runs the checks of `tests/check.nu`, once with the sanitizers.
`tests/look.nu` draws species side by side with `packages/pathtrace`.
