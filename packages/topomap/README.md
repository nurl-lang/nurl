# topomap

The land out of the picture of a topographic map, in pure NURL.

```
$ `deps/topomap/src/topomap.nu`

?? ( image_load `map.png` ) {
    T picture → {
        : TopoMap m ( topo_read picture 0.0 5.0 )      // scale: to be found out; contours every 5 m
        // m.height, m.water, m.ground: one for each of m.w × m.h places; m.metre: how far those are apart
        // m.ways, m.marks: its roads and large stones, in the picture's dots, each m.fine places wide
    }
    F → { ( nurl_eprintln ( image_error ) ) }
}
```

Made for maps drawn like the Finnish Maastokartta: brown contours, blue water, pale blue mires, grey rock, yellow
fields, red and black roads, and a black cross at every kilometre, by which the scale is found.

## How it reads

1. **Inks** (`ink.nu`). Each dot is a mixture of one ground and one ink; the one that comes nearest is what it is. Names
   over water are water. Contours are then followed between the dots, too, where they run two or three apart.
2. **Cliffs** (`cliffs.nu`). A black line with teeth on one side, seen by what stands beside it: a dark speck every few
   dots on one side and hardly any on the other. So it is told from a road, and its teeth tell which way it falls.
3. **Figures** (`figures.nu`). The level printed beside a water: a speck of blue that could be a point says where the
   figures before and after it must stand, leaning to the left as the names of waters do, and how large they are.
4. **Contours** (`contours.nu`). The crests of the brown ink, as pieces: names, roads and cliffs cut them. Which ends seem
   to belong together is found by the cheapest way from one to the other, and kept as a guess.
5. **Heights** (`levels.nu`, `agree.nu`). Whoever walks over the map in a straight line meets one contour after the other:
   two that follow each other are a step apart or as high as each other, and a slope goes on the way it went. One contour
   in four or five is thick, the first round a lake is the first above its printed level, cliffs fall to the side of their
   teeth, mires lie low, and a ring with nothing in it is a hill. Each of those is a cost, and the heights are those that
   cost the least in all: no contour has to be whole, and one that was misread stays the only one.
6. **Surface** (`surface.nu`). A thin plate through the contours that breaks off at cliffs, and there it does so by more than
   anybody climbs.

Besides that, roads (`ways.nu`): where two meet they share a point, short pieces that lead from one to another belong to
them, and they go on under names; and the marks for large stones and for stony ground (`marks.nu`).

## How well

The measure is the shaded relief of the same place as the land survey made it from the air, which topomap does not see: on
a real sheet at two metres to a dot, the shading of what was read has a correlation of 0.85 with it, and 2 % of the land
leans the wrong way. The levels printed beside lakes are read and held to, so they measure only whether all else agrees
with them: on three sheets all of 20 lakes come to lie less than a step from where the map says. At four metres to a dot contours on steep slopes
run into one another, and some are counted short.

`torn` tells how much of the contours could not be made to agree, and `sea` what to take off all heights to have them above
the sea, where a level is printed.

A sheet of one and a half million dots takes some thirty seconds.

`topomap PICTURE OUT.png [SEEN.png [HEIGHTS.txt]]` draws what was read: heights and relief, each contour in the colour of its
height, and the heights as numbers, in decimetres.

Maps have owners. Those of the National Land Survey of Finland are open data under CC BY 4.0: say where yours is from.
