// physics3d/solid.nu — the shapes bodies are made of.
//
// A `Solid` is a few numbers: a kind and its sizes, or the number of a hull, a
// mesh or a field of heights that was put into the world before. Solids stand
// upright: a capsule and a cylinder along +Y. What a solid is made of is a
// `Matter`.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/floatbits.nu`
$ `num.nu`
$ `hull.nu`
$ `tree.nu`
$ `convex.nu`

: Solid { i kind f a f b f c i geo }

@ solid_ball f radius → Solid { ^ @ Solid { K_BALL radius 0.0 0.0 -1 } }

// Half of its sizes.
@ solid_box V3 half → Solid { ^ @ Solid { K_BOX . half x . half y . half z -1 } }

// `half`: from the middle to the centre of either round end.
@ solid_capsule f radius f half → Solid { ^ @ Solid { K_CAPSULE radius half 0.0 -1 } }

@ solid_cylinder f radius f half → Solid { ^ @ Solid { K_CYLINDER radius half 0.0 -1 } }

// What phys_hull, phys_mesh and phys_field gave the number of.
@ solid_hull i geo → Solid { ^ @ Solid { K_HULL 0.0 0.0 0.0 geo } }

@ solid_mesh i geo → Solid { ^ @ Solid { K_MESH 0.0 0.0 0.0 geo } }

@ solid_field i geo → Solid { ^ @ Solid { K_FIELD 0.0 0.0 0.0 geo } }

// `density` in kg/m³; `friction` the coefficient (of two that touch: the root of
// their product); `bounce` 0 … 1 (the larger of the two); `roll`: resistance of
// what is round to rolling, a share of its radius: with 0 a ball rolls for ever,
// and the pile it lies in never comes to rest.
: Matter { f density f friction f bounce f roll }

// …with a little resistance to rolling, 0.002.
@ matter f density f friction f bounce → Matter { ^ @ Matter { density friction bounce 0.002 } }

// ── what hulls, meshes and fields are kept as ──

: i GEO_INTS 12

: i GEO_NUMS 24

: SolidGeo {
    // kind; hull: first vertex, count, first plane, count, first loop, first
    // start; mesh: first vertex, count, first triangle, count, its tree;
    // field: first height, across, along, first flag
    ( Vec i ) info
    // box (6), volume, middle (3), inertia (6), core's slack, core's shrink;
    // field: its steps, its lowest and highest
    ( Vec f ) num
    ( Vec f ) core
    ( Vec f ) full
    ( Vec f ) plane
    ( Vec i ) loops
    ( Vec i ) starts
    ( Vec f ) mv
    ( Vec i ) mt  // three corners and the flags of the edges
    ( Vec Tree ) trees
    ( Vec f ) high
    ( Vec i ) hf  // flags of a field's triangles
}

@ solid_geo_new → SolidGeo {
    ^ @ SolidGeo {
        ( vec_new [i] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [f] ) ( vec_new [i] ) ( vec_new [Tree] ) ( vec_new [f] ) ( vec_new [i] )
    }
}

@ geo_count SolidGeo g → i { ^ / ( vec_len [i] . g info ) GEO_INTS }

inline @ _gi SolidGeo g i k i a → i { ^ ( vec_at [i] . g info + * GEO_INTS k a ) }

@ __no_geo s why → !i String { ^ @ !i String { F ( string_from why ) } }

@ __geo_add SolidGeo g i kind → i {
    : i k ( geo_count g )
    ( more_i . g info GEO_INTS )
    ( more_f . g num GEO_NUMS )
    ( vec_put [i] . g info * GEO_INTS k kind )
    ^ k
}

// Half the margin of a shape whose smallest half size is x: how much smaller
// its core is.
@ core_shrink f x → f { ^ ( f_min * 0.1 x 0.02 ) }

@ geo_add_hull SolidGeo g ( Vec V3 ) pts → !i String {
    ?? ( hull_of pts 128 ) {
        F e → { ^ @ !i String { F e } }
        T h → {
            : Bulk bulk ( hull_bulk h )
            : i nv ( vec_len [V3] . h verts )
            : i nf ( vec_len [V3] . h normals )
            : ~ Box3 bx ( box3_none )
            : ~ f inner 1.0e300
            : ~ i k 0
            ~ < k nv { = bx ( box3_grow bx ( vec_at [V3] . h verts k ) ) = k + k 1 }
            = k 0
            ~ < k nf { = inner ( f_min inner - ( vec_at [f] . h offsets k ) ( v3_dot ( vec_at [V3] . h normals k ) . bulk mid ) ) = k + k 1 }
            : V3 sz ( box3_size bx )
            ? & > inner 1.0e-4 > . bulk volume 0.0 {} { ^ ( __no_geo `the hull is thinner than a fifth of a millimetre` ) }
            : i id ( __geo_add g K_HULL )
            : i at * GEO_INTS id
            : ( Slice i ) info ( slice_from_vec [i] . g info )
            ( slice_put [i] info + at 1 / ( vec_len [f] . g full ) 3 )
            ( slice_put [i] info + at 2 nv )
            ( slice_put [i] info + at 3 / ( vec_len [f] . g plane ) 4 )
            ( slice_put [i] info + at 4 nf )
            ( slice_put [i] info + at 5 ( vec_len [i] . g loops ) )
            ( slice_put [i] info + at 6 ( vec_len [i] . g starts ) )
            : f shrink ( core_shrink inner )
            : f scale - 1.0 / shrink inner
            : ~ f slack 0.0
            = k 0
            ~ < k nv {
                : V3 p ( vec_at [V3] . h verts k )
                : V3 d ( v3_sub p . bulk mid )
                : V3 q ( v3_mad . bulk mid d scale )
                = slack ( f_max slack ( v3_dist p q ) )
                ( vec_push [f] . g full . p x ) ( vec_push [f] . g full . p y ) ( vec_push [f] . g full . p z )
                ( vec_push [f] . g core . q x ) ( vec_push [f] . g core . q y ) ( vec_push [f] . g core . q z )
                = k + k 1
            }
            = k 0
            ~ < k nf {
                : V3 n ( vec_at [V3] . h normals k )
                ( vec_push [f] . g plane . n x ) ( vec_push [f] . g plane . n y ) ( vec_push [f] . g plane . n z ) ( vec_push [f] . g plane ( vec_at [f] . h offsets k ) )
                = k + k 1
            }
            ~ x . h loops { ( vec_push [i] . g loops x ) }
            ~ x . h starts { ( vec_push [i] . g starts x ) }
            : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . g num ) * GEO_NUMS id GEO_NUMS )
            ( setbox w 0 bx )
            ( slice_put [f] w 6 . bulk volume )
            ( set3 w 7 . bulk mid )
            ( set6 w 10 . bulk inertia )
            ( slice_put [f] w 16 slack )
            ( slice_put [f] w 17 shrink )
            ( slice_put [f] w 18 inner )
            ^ @ !i String { T id }
        }
    }
}

// Edge k of a triangle with the normal n can be hit from the side unless the
// neighbour's far corner lies in its plane or in front of it.
@ __sticks_out V3 n V3 on V3 far f size → b { ^ < ( v3_dot n ( v3_sub far on ) ) * -1.0e-3 size }

// Triangles of a surface that does not move, their fronts counter-clockwise.
// `both`: they stop what comes from behind as well.
@ geo_add_mesh SolidGeo g ( Vec V3 ) pts ( Vec i ) idx b both → !i String {
    : i nv ( vec_len [V3] pts )
    : i nt / ( vec_len [i] idx ) 3
    ? == nt 0 { ^ ( __no_geo `a mesh needs a triangle` ) } {}
    ? > nt 8000000 { ^ ( __no_geo `more than eight million triangles in one mesh` ) } {}
    : ~ i k 0
    ~ < k nv {
        ? ( v3_within ( vec_at [V3] pts k ) 1.0e6 ) {} { ^ ( __no_geo `a corner of the mesh is not a number, or further than 1000 km away` ) }
        = k + k 1
    }
    = k 0
    ~ < k * 3 nt {
        : i x ( vec_at [i] idx k )
        ? & >= x 0 < x nv {} { ^ ( __no_geo `a triangle of the mesh names a corner that is not there` ) }
        = k + k 1
    }
    // triangles without an area are left out
    : ( Vec i ) keep ( vec_new [i] )
    : ( Vec f ) boxes ( vec_new [f] )
    : ( Vec i ) items ( vec_new [i] )
    : ~ Box3 all ( box3_none )
    = k 0
    ~ < k nt {
        : V3 a ( vec_at [V3] pts ( vec_at [i] idx * 3 k ) )
        : V3 p ( vec_at [V3] pts ( vec_at [i] idx + * 3 k 1 ) )
        : V3 c ( vec_at [V3] pts ( vec_at [i] idx + * 3 k 2 ) )
        : V3 u ( v3_sub p a )
        : V3 v ( v3_sub c a )
        : f big ( f_max ( v3_dot u u ) ( v3_dot v v ) )
        ? > ( v3_len ( v3_cross u v ) ) * 1.0e-9 big {
            : Box3 t ( box3_grow ( box3_grow @ Box3 { a a } p ) c )
            = all ( box3_join all t )
            ( vec_push [i] items ( vec_len [i] keep ) )
            ( vec_push [i] keep k )
            ( more_f boxes 6 )
            ( setbox ( slice_from_vec [f] boxes ) - ( vec_len [f] boxes ) 6 t )
        } {}
        = k + k 1
    }
    : i n ( vec_len [i] keep )
    ? == n 0 { ^ ( __no_geo `no triangle of the mesh has an area` ) } {}
    : i id ( __geo_add g K_MESH )
    : ( Slice i ) info ( slice_window [i] ( slice_from_vec [i] . g info ) * GEO_INTS id GEO_INTS )
    : i v0 / ( vec_len [f] . g mv ) 3
    : i t0 / ( vec_len [i] . g mt ) 4
    ( slice_put [i] info 1 v0 ) ( slice_put [i] info 2 nv ) ( slice_put [i] info 3 t0 ) ( slice_put [i] info 4 n ) ( slice_put [i] info 5 ( vec_len [Tree] . g trees ) )
    ~ p pts { ( vec_push [f] . g mv . p x ) ( vec_push [f] . g mv . p y ) ( vec_push [f] . g mv . p z ) }
    = k 0
    ~ < k n {
        : i t ( vec_at [i] keep k )
        ( vec_push [i] . g mt ( vec_at [i] idx * 3 t ) ) ( vec_push [i] . g mt ( vec_at [i] idx + * 3 t 1 ) ) ( vec_push [i] . g mt ( vec_at [i] idx + * 3 t 2 ) )
        ( vec_push [i] . g mt ? both 8 0 )
        = k + k 1
    }
    ( __mesh_edges g t0 n v0 )
    : Tree tree ( tree_new )
    ( tree_build tree items boxes n )
    ( vec_push [Tree] . g trees tree )
    ( setbox ( slice_from_vec [f] . g num ) * GEO_NUMS id all )
    ^ @ !i String { T id }
}

// Sorts the edges of the triangles by their corners' places to find which two
// triangles share one, and marks those that stick out or have one side only.
@ __mesh_edges SolidGeo g i t0 i n i v0 → v {
    : ( Slice f ) mv ( slice_from_vec [f] . g mv )
    : ( Slice i ) mt ( slice_from_vec [i] . g mt )
    // a table from an edge's two places to the first triangle that has it
    : ~ i size 64
    ~ < size * 6 n { = size * size 2 }
    : ( Vec i ) table ( vec_new [i] )
    : ~ i k 0
    ~ < k size { ( vec_push [i] table -1 ) = k + k 1 }
    = k 0
    ~ < k * 3 n {
        : i t + t0 / k 3
        : i e % k 3
        : V3 p ( get3 mv * 3 + v0 ( slice_at [i] mt + * 4 t e ) )
        : V3 q ( get3 mv * 3 + v0 ( slice_at [i] mt + * 4 t % + e 1 3 ) )
        : ~ i h & ( __place_hash p q ) - size 1
        : ~ b done F
        ~ ! done {
            : i o ( vec_at [i] table h )
            ? < o 0 {
                ( vec_put [i] table h k )
                ( slice_put [i] mt + * 4 t 3 | ( slice_at [i] mt + * 4 t 3 ) << 1 e )
                = done T
            } {
                : i ot + t0 / o 3
                : i oe % o 3
                : V3 op ( get3 mv * 3 + v0 ( slice_at [i] mt + * 4 ot oe ) )
                : V3 oq ( get3 mv * 3 + v0 ( slice_at [i] mt + * 4 ot % + oe 1 3 ) )
                ? & == 0.0 ( v3_dist op q ) == 0.0 ( v3_dist oq p ) {
                    // the other way round: neighbours that face the same way
                    : V3 r ( get3 mv * 3 + v0 ( slice_at [i] mt + * 4 t % + e 2 3 ) )
                    : V3 or ( get3 mv * 3 + v0 ( slice_at [i] mt + * 4 ot % + oe 2 3 ) )
                    : V3 nrm ( v3_unit ( v3_cross ( v3_sub oq op ) ( v3_sub or op ) ) )
                    ? ( __sticks_out nrm op r ( v3_dist r op ) ) {
                        ( slice_put [i] mt + * 4 t 3 | ( slice_at [i] mt + * 4 t 3 ) << 1 e )
                    } {
                        : i m ( slice_at [i] mt + * 4 ot 3 )
                        ( slice_put [i] mt + * 4 ot 3 & m - 15 << 1 oe )
                    }
                    = done T
                } { = h & + h 1 - size 1 }
            }
        }
        = k + k 1
    }
}

@ _num_bits f x → i { ^ ( f64_to_bits + x 0.0 ) }

// The same for (p, q) and (q, p).
@ __place_hash V3 p V3 q → i { ^ >> # u64 + ( __point_hash p ) ( __point_hash q ) 8 }

@ __point_hash V3 p → i {
    ^ ( mix_bits + ( _num_bits . p x ) * 31 ( mix_bits + ( _num_bits . p y ) * 31 ( mix_bits ( _num_bits . p z ) ) ) )
}

// (splitmix64's finaliser)
inline @ mix_bits i x → i {
    : u64 a * ^^ # u64 x >> # u64 x 30 # u64 0xBF58476D1CE4E5B9
    : u64 b * ^^ a >> a 27 # u64 0x94D049BB133111EB
    ^ # i ^^ b >> b 31
}

// Heights over the ground: nx × nz of them, x running fastest, `step` apart, the
// first at the origin. Each cell is cut from (x+1, z) to (x, z+1).
@ geo_add_field SolidGeo g i nx i nz V2 step ( Vec f ) heights → !i String {
    ? & >= nx 2 >= nz 2 {} { ^ ( __no_geo `a field needs two heights each way` ) }
    ? & < nx 3000 < nz 3000 {} { ^ ( __no_geo `a field has at most 2999 heights each way` ) }
    ? == ( vec_len [f] heights ) * nx nz {} { ^ ( __no_geo `a field needs nx times nz heights` ) }
    ? & & >= . step x 1.0e-3 >= . step y 1.0e-3 & <= . step x 1.0e4 <= . step y 1.0e4 {} { ^ ( __no_geo `the steps of a field are between a millimetre and ten kilometres` ) }
    : ~ f lo 1.0e300
    : ~ f hi -1.0e300
    ~ h heights {
        ? <= ( float_abs h ) 1.0e6 {} { ^ ( __no_geo `a height of the field is not a number, or above 1000 km` ) }
        = lo ( f_min lo h )
        = hi ( f_max hi h )
    }
    : i id ( __geo_add g K_FIELD )
    : ( Slice i ) info ( slice_window [i] ( slice_from_vec [i] . g info ) * GEO_INTS id GEO_INTS )
    ( slice_put [i] info 1 ( vec_len [f] . g high ) ) ( slice_put [i] info 2 nx ) ( slice_put [i] info 3 nz ) ( slice_put [i] info 4 ( vec_len [i] . g hf ) )
    ~ h heights { ( vec_push [f] . g high h ) }
    : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . g num ) * GEO_NUMS id GEO_NUMS )
    ( setbox w 0 @ Box3 { @ V3 { 0.0 lo 0.0 } @ V3 { * . step x # f - nx 1 hi * . step y # f - nz 1 } } )
    ( slice_put [f] w 16 . step x ) ( slice_put [f] w 17 . step y )
    // which edges stick out
    : i cells * - nx 1 - nz 1
    : i f0 ( vec_len [i] . g hf )
    ( more_i . g hf * 2 cells )
    : ~ i t 0
    ~ < t * 2 cells {
        : i cell / t 2
        : i x % cell - nx 1
        : i z / cell - nx 1
        : Tri3 me ( field_triangle g id t )
        : V3 n ( v3_unit ( v3_cross ( v3_sub . me b . me a ) ( v3_sub . me c . me a ) ) )
        : f size ( f_max . step x . step y )
        : ~ i flags 0
        ? == & t 1 0 {
            // corners (x,z) (x,z+1) (x+1,z): edges along -x, the cut, along -z
            ? | == x 0 ( __sticks_out n . me a ( _field_point g id - x 1 + z 1 ) size ) { = flags | flags 1 } {}
            ? ( __sticks_out n . me b ( _field_point g id + x 1 + z 1 ) size ) { = flags | flags 2 } {}
            ? | == z 0 ( __sticks_out n . me a ( _field_point g id + x 1 - z 1 ) size ) { = flags | flags 4 } {}
        } {
            // corners (x+1,z+1) (x+1,z) (x,z+1): edges along +x, the cut, along +z
            ? | == x - nx 2 ( __sticks_out n . me a ( _field_point g id + x 2 z ) size ) { = flags | flags 1 } {}
            ? ( __sticks_out n . me b ( _field_point g id x z ) size ) { = flags | flags 2 } {}
            ? | == z - nz 2 ( __sticks_out n . me a ( _field_point g id x + z 2 ) size ) { = flags | flags 4 } {}
        }
        ( vec_put [i] . g hf + f0 t flags )
        = t + t 1
    }
    ^ @ !i String { T id }
}

@ _field_point SolidGeo g i id i x0 i z0 → V3 {
    : i nx ( _gi g id 2 )
    : i nz ( _gi g id 3 )
    : i x ? < x0 0 0 ? >= x0 nx - nx 1 x0
    : i z ? < z0 0 0 ? >= z0 nz - nz 1 z0
    : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . g num ) * GEO_NUMS id GEO_NUMS )
    ^ @ V3 { * ( slice_at [f] w 16 ) # f x ( vec_at [f] . g high + ( _gi g id 1 ) + * z nx x ) * ( slice_at [f] w 17 ) # f z }
}

: Tri3 { V3 a V3 b V3 c i edges }

@ field_triangle SolidGeo g i id i t → Tri3 {
    : i cell / t 2
    : i across - ( _gi g id 2 ) 1
    : i x % cell across
    : i z / cell across
    : i at + ( _gi g id 4 ) t
    : i flags ? < at ( vec_len [i] . g hf ) ( vec_at [i] . g hf at ) 0
    ? == & t 1 0 { ^ @ Tri3 { ( _field_point g id x z ) ( _field_point g id x + z 1 ) ( _field_point g id + x 1 z ) flags } } {}
    ^ @ Tri3 { ( _field_point g id + x 1 + z 1 ) ( _field_point g id + x 1 z ) ( _field_point g id x + z 1 ) flags }
}

@ geo_triangle SolidGeo g i id i t → Tri3 {
    ? == ( _gi g id 0 ) K_FIELD { ^ ( field_triangle g id t ) } {}
    : ( Slice i ) w ( slice_window [i] ( slice_from_vec [i] . g mt ) * 4 + ( _gi g id 3 ) t 4 )
    : i v0 ( _gi g id 1 )
    : ( Slice f ) mv ( slice_from_vec [f] . g mv )
    ^ @ Tri3 { ( get3 mv * 3 + v0 ( slice_at [i] w 0 ) ) ( get3 mv * 3 + v0 ( slice_at [i] w 1 ) ) ( get3 mv * 3 + v0 ( slice_at [i] w 2 ) ) ( slice_at [i] w 3 ) }
}

@ geo_triangles SolidGeo g i id → i {
    ^ ? == ( _gi g id 0 ) K_FIELD * 2 * - ( _gi g id 2 ) 1 - ( _gi g id 3 ) 1 ( _gi g id 4 )
}

// The triangles whose boxes meet b, at the end of `out`.
@ geo_near SolidGeo g i id Box3 b ( Vec i ) out ( Vec i ) stack → v {
    ? == ( _gi g id 0 ) K_MESH { ( tree_meets ( vec_at [Tree] . g trees ( _gi g id 5 ) ) b out stack ) ^ } {}
    : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . g num ) * GEO_NUMS id GEO_NUMS )
    ? ( box3_meet b ( getbox w 0 ) ) {} { ^ }
    : i nx ( _gi g id 2 )
    : i nz ( _gi g id 3 )
    : f sx ( slice_at [f] w 16 )
    : f sz ( slice_at [f] w 17 )
    : i x0 # i ( f_clamp / . . b lo x sx 0.0 # f - nx 2 )
    : i x1 # i ( f_clamp / . . b hi x sx 0.0 # f - nx 2 )
    : i z0 # i ( f_clamp / . . b lo z sz 0.0 # f - nz 2 )
    : i z1 # i ( f_clamp / . . b hi z sz 0.0 # f - nz 2 )
    : ( Slice f ) h ( slice_window [f] ( slice_from_vec [f] . g high ) ( _gi g id 1 ) * nx nz )
    : ~ i z z0
    ~ <= z z1 {
        : ~ i x x0
        ~ <= x x1 {
            : i at + * z nx x
            : f p ( slice_at [f] h at )
            : f q ( slice_at [f] h + at 1 )
            : f r ( slice_at [f] h + at nx )
            : f s ( slice_at [f] h + + at nx 1 )
            : f lo ( f_min ( f_min p q ) ( f_min r s ) )
            : f hi ( f_max ( f_max p q ) ( f_max r s ) )
            ? & <= lo . . b hi y >= hi . . b lo y {
                : i t * 2 + * z - nx 1 x
                ( vec_push [i] out t )
                ( vec_push [i] out + t 1 )
            } {}
            = x + x 1
        }
        = z + z 1
    }
}

// ── solids as convex shapes ──

@ solid_flat Solid s → b { ^ | == . s kind K_MESH == . s kind K_FIELD }

@ __cvx SolidGeo g i kind V3 h f r f m f slack → Cvx {
    : ( Slice f ) nf ( slice_window [f] ( slice_from_vec [f] . g full ) 0 0 )
    : ( Slice i ) ni ( slice_window [i] ( slice_from_vec [i] . g loops ) 0 0 )
    ^ @ Cvx { kind h r m slack nf nf nf ni ni ( v3_zero ) ( v3_zero ) ( v3_zero ) ( v3_zero ) 0 }
}

// A convex solid as what convex.nu works on. (Not for a mesh or a field: they are
// their triangles, `cvx_triangle`.)
@ cvx_of SolidGeo g i kind f a f b f c i geo → Cvx {
    ? == kind K_BOX { : f m ( core_shrink ( f_min a ( f_min b c ) ) ) ^ ( __cvx g kind @ V3 { a b c } 0.0 m * 1.7320508075688774 m ) } {}
    ? == kind K_BALL { ^ ( __cvx g kind ( v3_zero ) a 0.0 0.0 ) } {}
    ? == kind K_CAPSULE { ^ ( __cvx g kind @ V3 { 0.0 b 0.0 } a 0.0 0.0 ) } {}
    ? == kind K_CYLINDER { : f m ( core_shrink ( f_min a b ) ) ^ ( __cvx g kind @ V3 { a b 0.0 } 0.0 m * 1.4142135623730951 m ) } {}
    : ( Slice i ) in ( slice_window [i] ( slice_from_vec [i] . g info ) * GEO_INTS geo GEO_INTS )
    : i v0 ( slice_at [i] in 1 )
    : i nv ( slice_at [i] in 2 )
    : i f0 ( slice_at [i] in 3 )
    : i nf ( slice_at [i] in 4 )
    : i l0 ( slice_at [i] in 5 )
    : i s0 ( slice_at [i] in 6 )
    : ( Slice i ) starts ( slice_window [i] ( slice_from_vec [i] . g starts ) s0 + nf 1 )
    ^ @ Cvx {
        K_HULL ( v3_zero ) 0.0 0.0 ( vec_at [f] . g num + * GEO_NUMS geo 16 )
        ( slice_window [f] ( slice_from_vec [f] . g core ) * 3 v0 * 3 nv )
        ( slice_window [f] ( slice_from_vec [f] . g full ) * 3 v0 * 3 nv )
        ( slice_window [f] ( slice_from_vec [f] . g plane ) * 4 f0 * 4 nf )
        starts
        ( slice_window [i] ( slice_from_vec [i] . g loops ) l0 ( slice_at [i] starts nf ) )
        ( get3 ( slice_from_vec [f] . g num ) + * GEO_NUMS geo 7 ) ( v3_zero ) ( v3_zero ) ( v3_zero ) 0
    }
}

@ cvx_triangle SolidGeo g Tri3 t → Cvx {
    : ~ Cvx c ( __cvx g K_TRIANGLE ( v3_zero ) 0.0 0.0 0.0 )
    = . c a . t a
    = . c b . t b
    = . c c . t c
    = . c n ( v3_unit ( v3_cross ( v3_sub . t b . t a ) ( v3_sub . t c . t a ) ) )
    = . c edges . t edges
    ^ c
}

// The box around a solid in its own frame.
@ solid_box3 SolidGeo g Solid s → Box3 {
    : i k . s kind
    ? >= k K_HULL { ^ ( getbox ( slice_from_vec [f] . g num ) * GEO_NUMS . s geo ) } {}
    : V3 h ? == k K_BOX @ V3 { . s a . s b . s c } ? == k K_BALL ( v3_all . s a ) ? == k K_CAPSULE @ V3 { . s a + . s a . s b . s a } @ V3 { . s a . s b . s a }
    ^ @ Box3 { ( v3_neg h ) h }
}

// Volume, middle and inertia at density 1; nothing for a mesh and a field.
@ solid_bulk SolidGeo g Solid s → Bulk {
    : i k . s kind
    : f a . s a
    : f h . s b
    ? == k K_BOX {
        : f v * 8.0 * a * h . s c
        : f t / v 3.0
        ^ @ Bulk { v ( v3_zero ) ( sym_diag * t + * h h * . s c . s c * t + * a a * . s c . s c * t + * a a * h h ) }
    } {}
    ? == k K_BALL {
        : f v * 4.1887902047863905 * a * a a
        : f t * 0.4 * v * a a
        ^ @ Bulk { v ( v3_zero ) ( sym_diag t t t ) }
    } {}
    ? == k K_CYLINDER {
        : f v * PI2 * a * a h
        : f t * v + * 0.25 * a a / * h h 3.0
        ^ @ Bulk { v ( v3_zero ) ( sym_diag t * 0.5 * v * a a t ) }
    } {}
    ? == k K_CAPSULE {
        : f vc * PI2 * a * a h
        : f vs * 4.1887902047863905 * a * a a
        : f ty * * a a + * 0.5 vc * 0.4 vs
        : f tx + * vc + * 0.25 * a a / * h h 3.0 * vs + * 0.4 * a a + * h h * 0.75 * h a
        ^ @ Bulk { + vc vs ( v3_zero ) ( sym_diag tx ty tx ) }
    } {}
    ? == k K_HULL {
        : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . g num ) * GEO_NUMS . s geo GEO_NUMS )
        ^ @ Bulk { ( slice_at [f] w 6 ) ( get3 w 7 ) ( get6 w 10 ) }
    } {}
    ^ @ Bulk { 0.0 ( v3_zero ) ( sym_zero ) }
}

// The smallest distance from the middle to the outside.
@ solid_inner SolidGeo g Solid s → f {
    : i k . s kind
    ? == k K_BOX { ^ ( f_min . s a ( f_min . s b . s c ) ) } {}
    ? == k K_CYLINDER { ^ ( f_min . s a . s b ) } {}
    ? == k K_HULL { ^ ( vec_at [f] . g num + * GEO_NUMS . s geo 18 ) } {}
    ^ . s a
}

// What is wrong with a solid; empty: nothing.
@ solid_problem SolidGeo g Solid s → s {
    : i k . s kind
    ? | < k 0 | == k K_TRIANGLE > k K_FIELD { ^ `there is no such kind of solid` } {}
    ? >= k K_HULL {
        ? & >= . s geo 0 < . s geo ( geo_count g ) {} { ^ `the solid names a hull, mesh or field that is not there` }
        ^ ? == k ( _gi g . s geo 0 ) `` `the solid names geometry of another kind`
    } {}
    ? & >= . s a 5.0e-4 <= . s a 1.0e5 {} { ^ `the size of a solid is between a millimetre and 200 km` }
    ? == k K_BALL { ^ `` } {}
    ? & >= . s b ? == k K_CAPSULE 0.0 5.0e-4 <= . s b 1.0e5 {} { ^ `the size of a solid is between a millimetre and 200 km` }
    ? == k K_BOX { ? & >= . s c 5.0e-4 <= . s c 1.0e5 {} { ^ `the size of a solid is between a millimetre and 200 km` } } {}
    ^ ``
}

@ matter_problem Matter m → s {
    ? & > . m density 0.0 <= . m density 1.0e6 {} { ^ `the density is above 0 and at most a million kg/m³` }
    ? & >= . m friction 0.0 <= . m friction 100.0 {} { ^ `the friction is between 0 and 100` }
    ? & >= . m bounce 0.0 <= . m bounce 1.0 {} { ^ `the bounce is between 0 and 1` }
    ? & >= . m roll 0.0 <= . m roll 100.0 {} { ^ `the resistance to rolling is between 0 and 100` }
    ^ ``
}
