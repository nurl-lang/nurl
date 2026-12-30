// model3d/flat.nu — what the formats without a tree share: a scene as parts in
// the world, polygons cut into triangles, files beside a file.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`

// A file that goes beside the model's own.
: SideFile { String name ( Vec u ) bytes }

// A model as files: its own bytes, and what they name.
: ModelFiles { ( Vec u ) own ( Vec SideFile ) beside }

// Part `part` of mesh `mesh` as node `node` shows it (-1: one of a crowd),
// placed by `at`.
: FlatPart { i node i mesh i part Aff at String name }

@ __is_one Aff a → b {
    : Aff o ( aff_one )
    ^ == 0.0 + + + ( v3_dist . a x . o x ) ( v3_dist . a y . o y ) ( v3_dist . a z . o z ) ( v3_len . a t )
}

// Every part that is to be seen, in the order of the nodes; the pose is the
// scene's as it stands.
@ _flat_parts Scene sc Pose pose → ( Vec FlatPart ) {
    : ~ ( Vec FlatPart ) out ( vec_new [FlatPart] )
    : ~ i k 0
    ~ n . sc nodes {
        ? & >= . n mesh 0 ! ( vec_at [b] . pose hidden k ) {
            : Mesh m ( vec_at [Mesh] . sc meshes . n mesh )
            // (a skin places its vertices in the world by itself)
            : Aff at ? >= . n skin 0 ( aff_one ) ( vec_at [Aff] . pose world k )
            : ~ i j 0
            ~ < j ( vec_len [Part] . m parts ) {
                : String name ? > ( string_len . n name ) 0 ( string_clone . n name ) ( string_clone . m name )
                ( vec_push [FlatPart] out @ FlatPart { k . n mesh j at name } )
                = j + j 1
            }
        } {}
        = k + k 1
    }
    ~ s . sc scatters {
        : Mesh m ( vec_at [Mesh] . sc meshes . s mesh )
        : b seen ? < . s parent 0 T ! ( vec_at [b] . pose hidden . s parent )
        ? seen {
            : Aff up ? < . s parent 0 ( aff_one ) ( vec_at [Aff] . pose world . s parent )
            : ~ i c 0
            ~ < c ( scatter_len s ) {
                : Aff at ( aff_mul up ( scatter_at s c ) )
                : ~ i j 0
                ~ < j ( vec_len [Part] . m parts ) {
                    ( vec_push [FlatPart] out @ FlatPart { -1 . s mesh j at ( string_clone . m name ) } )
                    = j + j 1
                }
                = c + c 1
            }
        } {}
    }
    ^ out
}

// The part itself, bent and in the world. One that stands where it was made
// keeps every number.
@ _flat_part Scene sc Pose pose FlatPart f → Part {
    : Part src ( vec_at [Part] . ( vec_at [Mesh] . sc meshes . f mesh ) parts . f part )
    : ~ Part p ? | > ( vec_len [Morph] . src morphs ) 0 > ( vec_len [i32] . src joints ) 0 ? >= . f node 0 ( pose_part sc pose . f node . f part ) ( mem_dup src ) ( mem_dup src )
    ? ( __is_one . f at ) { ^ p } {}
    ( _part_move p . f at )
    ^ p
}

@ _part_move inout Part p Aff m → v {
    : i n ( part_vertices p )
    : b nrm == ( vec_len [f32] . p nrm ) * 3 n
    : ~ i k 0
    ~ < k n {
        ( put3 . p pos k ( aff_point m ( at3 . p pos k ) ) )
        ? nrm { ( put3 . p nrm k ( aff_normal m ( at3 . p nrm k ) ) ) } {}
        = k + k 1
    }
    ? < ( aff_det m ) 0.0 {
        // a mirror turns the front to the back
        = k 0
        ~ < k ( part_triangles p ) {
            : u32 a ( vec_at [u32] . p idx + * 3 k 1 )
            ( vec_put [u32] . p idx + * 3 k 1 ( vec_at [u32] . p idx + * 3 k 2 ) )
            ( vec_put [u32] . p idx + * 3 k 2 a )
            = k + k 1
        }
    } {}
}

// Has the scene a vertex that is nowhere (not finite)?
@ _is_wild Scene sc → b {
    ~ m . sc meshes {
        ~ p . m parts {
            : ( Slice f32 ) v ( slice_from_vec [f32] . p pos )
            : ~ f32 sum # f32 0.0
            : ~ i k 0
            ~ < k ( slice_len [f32] v ) { = sum + sum * # f32 0.0 ( slice_at [f32] v k ) = k + k 1 }
            ? == # f sum 0.0 {} { ^ T }
        }
    }
    ^ F
}

// ── polygons ──

inline @ __turn V2 a V2 b V2 c → f { ^ - * - . b x . a x - . c y . a y * - . b y . a y - . c x . a x }

// The polygon `line` as triangles, three numbers of corners each into `out`:
// any flat shape that does not cross itself; one that does, or has more than
// 4096 corners, comes out as well as it goes. Only corners that turn inwards
// can lie in an ear.
@ _polygon_cut ( Vec V3 ) line ( Vec i ) out → v {
    : i n ( vec_len [V3] line )
    ? < n 3 { ^ } {}
    ? | == n 3 > n 4096 {
        : ~ i k 2
        ~ < k n { ( vec_push [i] out 0 ) ( vec_push [i] out - k 1 ) ( vec_push [i] out k ) = k + k 1 }
        ^
    } {}
    : V3 o ( vec_at [V3] line 0 )
    : ~ V3 nr ( v3_zero )
    : ~ i k 1
    ~ < + k 1 n {
        = nr ( v3_add nr ( v3_cross ( v3_sub ( vec_at [V3] line k ) o ) ( v3_sub ( vec_at [V3] line + k 1 ) o ) ) )
        = k + k 1
    }
    : V3 u ( v3_unit nr )
    : V3 ax ( v3_basis_x u )
    : V3 ay ( v3_basis_y u )
    : ( Vec V2 ) p ( vec_with_cap [V2] n )
    ~ x line { : V3 d ( v3_sub x o ) ( vec_push [V2] p @ V2 { ( v3_dot d ax ) ( v3_dot d ay ) } ) }
    : ( Vec i ) next ( vec_with_cap [i] n )
    : ( Vec i ) prev ( vec_with_cap [i] n )
    : ( Vec b ) inward ( vec_with_cap [b] n )
    = k 0
    : ~ b any F
    ~ < k n {
        ( vec_push [i] next % + k 1 n )
        ( vec_push [i] prev % + k - n 1 n )
        : b in <= ( __turn ( vec_at [V2] p % + k - n 1 n ) ( vec_at [V2] p k ) ( vec_at [V2] p % + k 1 n ) ) 0.0
        ( vec_push [b] inward in )
        = any | any in
        = k + k 1
    }
    ? ! any {
        = k 2
        ~ < k n { ( vec_push [i] out 0 ) ( vec_push [i] out - k 1 ) ( vec_push [i] out k ) = k + k 1 }
        ^
    } {}
    : ~ i left n
    : ~ i at 0
    : ~ i idle 0
    // (a shape that crosses itself may have no ears for long: it gets as many
    // looks as a sound one could need, and is then cut on all the same)
    : ~ i looks + 1000 * n n
    ~ > left 3 {
        : i a ( vec_at [i] prev at )
        : i c ( vec_at [i] next at )
        : V2 pa ( vec_at [V2] p a )
        : V2 pb ( vec_at [V2] p at )
        : V2 pc ( vec_at [V2] p c )
        : ~ b ear > ( __turn pa pb pc ) 0.0
        ? & ear > looks 0 {
            : ~ i q ( vec_at [i] next c )
            ~ & ear != q a {
                = looks - looks 1
                ? ( vec_at [b] inward q ) {
                    : V2 pq ( vec_at [V2] p q )
                    ? & & >= ( __turn pa pb pq ) 0.0 >= ( __turn pb pc pq ) 0.0 >= ( __turn pc pa pq ) 0.0 {
                        // (a corner in the very place of one of these is no hindrance)
                        : b same | | & == . pq x . pa x == . pq y . pa y & == . pq x . pb x == . pq y . pb y & == . pq x . pc x == . pq y . pc y
                        ? same {} { = ear F }
                    } {}
                } {}
                = q ( vec_at [i] next q )
            }
        } {}
        ? | | ear > idle left < looks 1 {
            ( vec_push [i] out a ) ( vec_push [i] out at ) ( vec_push [i] out c )
            ( vec_put [i] next a c )
            ( vec_put [i] prev c a )
            ( vec_put [b] inward a <= ( __turn ( vec_at [V2] p ( vec_at [i] prev a ) ) pa pc ) 0.0 )
            ( vec_put [b] inward c <= ( __turn pa pc ( vec_at [V2] p ( vec_at [i] next c ) ) ) 0.0 )
            = left - left 1
            = idle 0
            // (the next cut starts further on: a fan from one corner makes slivers)
            = at ( vec_at [i] next c )
        } { = at c = idle + idle 1 }
    }
    ( vec_push [i] out ( vec_at [i] prev at ) ) ( vec_push [i] out at ) ( vec_push [i] out ( vec_at [i] next at ) )
}
