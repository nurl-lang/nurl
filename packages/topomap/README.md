# topomap

The land out of the picture of a topographic map, in pure NURL.

```
$ `deps/topomap/src/topomap.nu`

?? ( image_load `map.png` ) {
    T picture → {
        : TopoMap m ( topo_read picture 0.0 5.0 )      // scale: to be found out; contours every 5 m
        // m.height, m.water, m.ground: one for each place of the picture; m.ways: its roads; m.metre: its scale
    }
    F → { ( nurl_eprintln ( image_error ) ) }
}
```

Made for maps drawn like the Finnish Maastokartta: brown contours, blue water, pale blue mires, grey rock, yellow
fields, red and black roads, and a black cross at every kilometre, by which the scale is found.

## How it reads

1. **Inks** (`ink.nu`). Each place is a mixture of one ground and one ink; the one that comes nearest is what it is.
   Names over water are water.
2. **Contours** (`contours.nu`). Made one place thin, rid of hairs, dashes and figures, and made whole where names,
   roads and cliffs cut them: by the cheapest way from end to end, cheap under ink, dear where the map is bare.
3. **Regions** (`basins.nu`). What lies between contours, found so that a hole in a contour does not make one of its two
   sides: parts that have far more line between them than room stay apart.
4. **Up or down** (`levels.nu`, `cliffs.nu`). A map does not say. Waters, mires and brooks lie low, dry rings are hills,
   slopes go on the way they go, the teeth of cliffs point down. What speaks against a land is added up, and the land
   with the least is sought.
5. **Surface** (`surface.nu`). A thin plate through the contours, between the heights that they allow; where what was read
   does not agree, the land goes over from one to the other instead of breaking off.

## How well

Nothing that is written on the map is read, so heights are known from contours alone, and only against each other. On
three real sheets, compared by the levels printed beside their lakes: 2.7 m off in the middle at two metres to a dot,
about 14 m at four, where contours on steep slopes run into one another and are counted short. Shapes are kept either
way. `torn` tells how much of the contours could not be made to agree.

`topomap PICTURE OUT.png [SEEN.png]` draws what was read: heights and relief, and the contours with what does not agree in
red.

Maps have owners. Those of the National Land Survey of Finland are open data under CC BY 4.0: say where yours is from.
