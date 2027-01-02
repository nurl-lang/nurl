// topomap — the land out of a map's picture.
//
//   : TopoMap m ( topo_read picture 0.0 )      how large it is, it finds out by the map's kilometre crosses
//   . m height                                 metres, at each place of the picture

$ `stdlib/core/vec.nu`
$ `deps/image/src/image.nu`
$ `surface.nu`
$ `ways.nu`

// `metre`: how many metres a place is; `height` of the land, or of the bed of waters as far as that is told: their level;
// `water`: the level of the water there, far below 0 where there is none; `ground`: what it is (ink.nu); `torn`: how much of
// the contours could not be made to agree, 0 … 1.
: TopoMap { i w i h f metre ( Vec f32 ) height ( Vec f32 ) water ( Vec u ) ground ( Vec MapWay ) ways f torn }

// What a picture is not read for: the reason, or nothing.
@ topo_refuses Image im → s {
    ? | < . im width 160 < . im height 160 { ^ `a map's picture has at least 160 places a side` } {}
    ? > * . im width . im height 12000000 { ^ `a map's picture has at most twelve million places` } {}
    ^ ``
}

// The land of a map. `metre`: how many metres a place of the picture is, or 0 to find that out; where it is not to be
// found, it is taken for 2. Contours are `step` metres apart.
@ topo_read Image im f metre f step → TopoMap {
    : MapInks o ( inks_of im )
    : f km ? > metre 0.0 0.0 ( places_a_kilometre o )
    : MapContours c ( contours_of o )
    : MapLevels l ( levels_of o c )
    : MapLand land ( land_of o c l step 80.0 )
    ^ @ TopoMap { . o w . o h ? > metre 0.0 metre ? > km 0.0 / 1000.0 km 2.0 . land height . land water . o ground ( ways_of o ) . l torn }
}

// How many metres a place of the picture is, by its crosses; 0 where that is not to be found.
@ topo_scale Image im → f { : f km ( places_a_kilometre ( inks_of im ) ) ^ ? > km 0.0 / 1000.0 km 0.0 }
