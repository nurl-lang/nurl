// topomap — the land out of a map's picture.
//
//   : TopoMap m ( topo_read picture 0.0 )      how large it is, it finds out by the map's kilometre crosses
//   . m height                                 metres, at each place of the picture

$ `stdlib/core/vec.nu`
$ `deps/image/src/image.nu`
$ `surface.nu`
$ `ways.nu`
$ `marks.nu`

// w × h places, `fine` of them to a dot of the picture a side; `metre`: how many metres a place is; `height`: of the land,
// and where there is water, of that; `water`: the level of the water there, far below 0 where there is none; `ground`: what
// it is (ink.nu); `ways` and `marks`: in dots; `sea`: what is to be taken off all heights to have them above the sea, or 0
// where no height is printed; `torn`: how much of the contours could not be made to agree, 0 … 1.
: TopoMap { i w i h f metre i fine ( Vec f32 ) height ( Vec f32 ) water ( Vec u ) ground ( Vec MapWay ) ways ( Vec MapMark ) marks f sea f torn }

// Pictures of more dots than this are read as they are, not twice as fine.
: i FINE_MOST 2600000

// The faces of cliffs are bare rock that nothing grows on: the line itself, and what falls from it.
@ __rock_faces inout ( Vec u ) ground MapInks o Cliffs c → v {
    : ~ i k 0
    ~ < k * . o w . o h {
        ? > # i ( vec_at [u] . c on k ) 0 {
            : f dx # f ( vec_at [f32] . c dx k )
            : f dy # f ( vec_at [f32] . c dy k )
            : ~ i s - 0 . o fine
            ~ <= s * 2 . o fine {
                : i x # i + + # f % k . o w * dx # f s 0.5
                : i y # i + + # f / k . o w * dy # f s 0.5
                ? ( _in . o w . o h x y ) { : i q + * y . o w x ? == # i ( vec_at [u] ground q ) GROUND_WATER {} { ( vec_put [u] ground q # u GROUND_CLIFF ) } } {}
                = s + s 1
            }
        } {}
        = k + k 1
    }
}

// What a picture is not read for: the reason, or nothing.
@ topo_refuses Image im → s {
    ? | < . im width 160 < . im height 160 { ^ `a map's picture has at least 160 places a side` } {}
    ? > * . im width . im height 12000000 { ^ `a map's picture has at most twelve million places` } {}
    ^ ``
}

// The land of a map. `metre`: how many metres a place of the picture is, or 0 to find that out; where it is not to be
// found, it is taken for 2. Contours are `step` metres apart.
@ topo_read Image im f metre f step → TopoMap {
    : MapInks dots ( inks_of im )
    : f km ? > metre 0.0 0.0 ( places_a_kilometre dots )
    : f dot ? > metre 0.0 metre ? > km 0.0 / 1000.0 km 2.0
    : Cliffs seen ( cliffs_seen im dots )
    : ( Vec MapWay ) ways ( ways_of dots seen )
    : ( Vec Figure ) figures ( figures_of dots )
    : ( Vec MapMark ) marks ( marks_of dots )
    // (twice as fine, unless the picture is a very large one)
    : MapInks o ? > * . dots w . dots h FINE_MOST dots ( inks_finer dots )
    : Cliffs cliffs ( cliffs_finer seen . o fine )
    : MapContours c ( contours_of o cliffs )
    : MapLevels l ( levels_of o c cliffs figures step )
    // a cliff is as high as nobody gets up without a rope: and steeper than sixty degrees, however far the dots are apart
    : MapLand land ( land_of o c l cliffs step 80.0 ( f_max * 0.95 step * 2.1 dot ) )
    : ~ ( Vec u ) ground ( mem_dup . o ground )
    ( __rock_faces ground o cliffs )
    ^ @ TopoMap { . o w . o h / dot # f . o fine . o fine . land height . land water ground ways marks ? . l known - 80.0 * step # f . l lowest 0.0 . l torn }
}

// How many metres a place of the picture is, by its crosses; 0 where that is not to be found.
@ topo_scale Image im → f { : f km ( places_a_kilometre ( inks_of im ) ) ^ ? > km 0.0 / 1000.0 km 0.0 }
