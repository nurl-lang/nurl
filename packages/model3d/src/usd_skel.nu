// model3d/usd_skel.nu — UsdSkel: skeletons as nodes, the animation that moves
// them, the meshes tied to them and their blend shapes.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `fbx_poly.nu`
$ `fbx_keys.nu`
$ `usd_names.nu`
$ `usd_layer.nu`
$ `usd_stage.nu`
$ `usd_prim.nu`
$ `usd_mesh.nu`

// A skeleton in the scene: its joints are the nodes first … first + n - 1, in
// the order of `joints`.
: UsBones { i path i node i first ( Vec i ) joints ( Vec f ) bind }

// How time codes become seconds, and how long a unit is in metres.
: UsClock { f start f rate f unit }

@ us_seconds UsClock c f t → f { ^ / - t . c start . c rate }

@ __index_of ( Vec i ) list i x → i {
    : ~ i k 0
    ~ < k ( vec_len [i] list ) { ? == ( vec_at [i] list k ) x { ^ k } {} = k + k 1 }
    ^ -1
}

// For each of `want` its place in `have`, -1 for none.
@ us_places ( Vec i ) want ( Vec i ) have → ( Vec i ) {
    : ( HashMap i i ) m ( map_new [i i] )
    : ~ i k 0
    ~ < k ( vec_len [i] have ) { ( _fb_put m ( vec_at [i] have k ) k ) = k + k 1 }
    // bounded: one for each joint that is named
    : ( Vec i ) out ( vec_with_cap [i] ( vec_len [i] want ) )
    ~ x want { ( vec_push [i] out ( _fb_get m x ) ) }
    ^ out
}

// The joints of a Skeleton as nodes under `node`, moved by its animation.
@ us_skeleton inout UsStage s UsPrim p i anim i node UsClock clock inout Scene sc ( Vec Motion ) into → UsBones {
    : ( Vec i ) joints ( us_words_of s ( us_attr s p US_JOINTS ) 0.0 )
    : i n ( vec_len [i] joints )
    : ( Vec f ) rest ( us_nums_at s ( us_attr s p US_REST_TRANSFORMS ) 0.0 )
    : ( Vec f ) bind ( us_nums_at s ( us_attr s p US_BIND_TRANSFORMS ) 0.0 )
    : i first ( vec_len [SceneNode] . sc nodes )
    // (each joint is a node and a place, once more for every skeleton that is the same)
    ? ( us_stage_may s n 700 ) {} { ^ @ UsBones { . p path node first ( vec_new [i] ) ( vec_new [f] ) } }
    : ( HashMap i i ) places ( map_new [i i] )
    : ~ i k 0
    ~ < k n { ( _fb_put places ( vec_at [i] joints k ) k ) = k + k 1 }
    = k 0
    ~ < k n {
        // a joint hangs under the one whose name is the start of its own
        : String t ( us_text . s names ( vec_at [i] joints k ) )
        : ~ i len ( string_len t )
        : ~ i up -1
        : i whole len
        ~ & > len 0 < up 0 {
            = len - len 1
            ? == 47 ( string_get t len ) {
                // (each start of a long name is read through)
                ? ( us_stage_may s len 1 ) {} { ^ @ UsBones { . p path node first ( vec_new [i] ) ( vec_new [f] ) } }
                : i known ( us_name_said . s names ( slice_window [u] ( string_bytes t ) 0 len ) )
                ? > known 0 { = up ( _fb_get places known ) } {}
            } {}
        }
        : ~ i cut whole
        ~ & > cut 0 != 47 ( string_get t - cut 1 ) { = cut - cut 1 }
        ? ( us_stage_may s ( _tx_name_room - whole cut ) 1 ) {} { ^ @ UsBones { . p path node first ( vec_new [i] ) ( vec_new [f] ) } }
        // bounded: asked for just now
        : ~ SceneNode nd ( scene_node_new ( string_data ( _tx_name ( slice_window [u] ( string_bytes t ) cut - whole cut ) ) ) ? >= up 0 + first up node ( nothing ) )
        : ~ Aff m ? >= ( vec_len [f] rest ) * 16 + k 1 ( us_aff_of rest * 16 k ) ( __from_bind bind k up )
        = . m t ( v3_scale . m t . clock unit )
        ( node_place nd m )
        : i _n ( scene_node sc nd )
        = k + k 1
    }
    ? != anim 0 { ( __animate s ( us_prim_at s anim ) joints first clock sc into ) } {}
    ^ @ UsBones { . p path node first joints bind }
}

// A joint's place without rest transforms: from how it was tied.
@ __from_bind ( Vec f ) bind i k i up → Aff {
    : Aff own ( us_aff_of bind * 16 k )
    ? < up 0 { ^ own } {}
    ^ ?? ( aff_inverse ( us_aff_of bind * 16 up ) ) { T r → ( aff_mul r own ) F → own }
}

@ __animate inout UsStage s UsPrim a ( Vec i ) joints i first UsClock clock inout Scene sc ( Vec Motion ) into → v {
    : ( Vec i ) moved ( us_words_of s ( us_attr s a US_JOINTS ) 0.0 )
    : ( Vec i ) at ( us_places moved joints )
    ( __channel s ( us_attr s a US_TRANSLATIONS ) @ Moves { Place } 3 at first clock . clock unit sc into )
    ( __channel s ( us_attr s a US_ROTATIONS ) @ Moves { Turn } 4 at first clock 1.0 sc into )
    ( __channel s ( us_attr s a US_SCALES ) @ Moves { Size } 3 at first clock 1.0 sc into )
}

// One of the three lists of a SkelAnimation: the joints stand as it says at the
// start, and move where it has more than one sample.
@ __channel inout UsStage s UsAttr a Moves what i width ( Vec i ) at i first UsClock clock f unit inout Scene sc ( Vec Motion ) into → v {
    ? ( us_has a ) {} { ^ }
    : i nj ( vec_len [i] at )
    : i samples ( vec_len [f] . a t )
    : b turn == width 4
    : ( Vec f ) now ? turn ( us_quats_at s a . clock start ) ( us_nums_at s a . clock start )
    ? < ( vec_len [f] now ) * width nj { ^ } {}
    : ~ i j 0
    ~ < j nj {
        : i node ( vec_at [i] at j )
        ? >= node 0 {
            : ~ SceneNode nd ( vec_at [SceneNode] . sc nodes + first node )
            : f x ( vec_at [f] now * width j )
            : f y ( vec_at [f] now + * width j 1 )
            : f z ( vec_at [f] now + * width j 2 )
            ? turn { = . nd r ( quat_unit @ Quat { x y z ( vec_at [f] now + * width j 3 ) } ) } {
                ? == # i what 0 { = . nd t ( v3_scale ( v3 x y z ) unit ) } { = . nd s ( v3 x y z ) }
            }
            = . nd trs T
            ( vec_put [SceneNode] . sc nodes + first node nd )
        } {}
        = j + j 1
    }
    ? | < samples 2 ! ( us_may . s state * * samples nj width 8 ) { ^ } {}
    // all samples, one after the other
    // bounded: asked for just now
    : ( Vec f ) t ( vec_with_cap [f] samples )
    // bounded: asked for just now
    : ( Vec f ) all ( vec_with_cap [f] * * samples nj width )
    : ~ i k 0
    ~ < k samples {
        : UsField fd ( vec_at [UsField] . a v k )
        : ( Vec f ) v ? turn ( us_quats_of s a fd ) ( us_nums_of s a fd )
        ? >= ( vec_len [f] v ) * width nj {
            ( vec_push [f] t ( us_seconds clock ( vec_at [f] . a t k ) ) )
            ( vec_extend_range [f] all v 0 * width nj )
        } {}
        = k + k 1
    }
    : i m ( vec_len [f] t )
    = j 0
    ~ < j nj {
        ? >= ( vec_at [i] at j ) 0 {
            // bounded: asked for above, a joint at a time
            : ( Vec f ) v ( vec_with_cap [f] * m width )
            : ~ b still T
            = k 0
            ~ < k m {
                : i from * width + * k nj j
                : ~ i c 0
                ~ < c width {
                    : f x ( vec_at [f] all + from c )
                    ? != x ( vec_at [f] all + * width j c ) { = still F } {}
                    ( vec_push [f] v * unit x )
                    = c + c 1
                }
                = k + k 1
            }
            // bounded: asked for above, with its numbers
            ? still {} { ( vec_push [Motion] into @ Motion { + first ( vec_at [i] at j ) what @ Between { Linear } ( vec_clone [f] t ) v } ) }
        } {}
        = j + j 1
    }
}

// ── meshes on a skeleton ──

// Which joints hold each point how strongly, and the joints as the mesh knows
// them (empty: as the skeleton does). `n` 0: the mesh is tied to none. Joint 0 of
// the bonds is the skeleton itself, for points no joint holds; the mesh's joint k
// is k + 1.
: UsTies { i n Bonds bonds ( Vec i ) joints Aff bind }

@ us_ties_none → UsTies { ^ @ UsTies { 0 ( bonds_new 0 ) ( vec_new [i] ) ( aff_one ) } }

@ us_ties inout UsStage s UsPrim p i points f t → UsTies {
    : UsAttr ia ( us_attr s p US_PRIMVARS_SKEL_JOINT_INDICES )
    : UsAttr wa ( us_attr s p US_PRIMVARS_SKEL_JOINT_WEIGHTS )
    : ( Vec f ) ix ( us_nums_at s ia t )
    : ( Vec f ) w ( us_nums_at s wa t )
    : i n ( vec_len [f] ix )
    ? | == n 0 != n ( vec_len [f] w ) { ^ ( us_ties_none ) } {}
    : b all == ( us_prop_word s p US_PRIMVARS_SKEL_JOINT_INDICES US_INTERPOLATION ) US_CONSTANT
    : i per ? all n ( whole_within ( us_prop_number s p US_PRIMVARS_SKEL_JOINT_INDICES US_ELEMENT_SIZE 1.0 ) 1 100000 )
    : Bonds o ( bonds_new points )
    // (what holds every point the same way is weighed once)
    : Bonds one ( bonds_new 1 )
    : ~ i k 0
    ~ < k n {
        : f j ( vec_at [f] ix k )
        ? & >= j 0.0 < j 1000000.0 { ( bonds_add ? all one o ? all 0 / k per + 1 # i j ( vec_at [f] w k ) ) } {}
        = k + k 1
    }
    ? all {
        = k 0
        ~ < k * 4 points {
            ( vec_put [i32] . o joint k ( vec_at [i32] . one joint & k 3 ) )
            ( vec_put [f32] . o weight k ( vec_at [f32] . one weight & k 3 ) )
            = k + k 1
        }
    } {}
    : ( Vec f ) g ( us_nums_at s ( us_attr s p US_PRIMVARS_SKEL_GEOM_BIND_TRANSFORM ) t )
    ^ @ UsTies { n o ( us_words_of s ( us_attr s p US_SKEL_JOINTS ) t ) ( us_aff_of g 0 ) }
}

// How many joints that skin will have: those the mesh names, or all.
@ us_skin_joints UsTies ties UsBones b → i { : i own ( vec_len [i] . ties joints ) ^ ? > own 0 own ( vec_len [i] . b joints ) }

// The skin of a mesh on a skeleton, its joints in the order the bonds count them.
@ us_skin UsTies ties UsBones b s name f unit inout Scene sc → i {
    : i nb ( vec_len [i] . b joints )
    : b own > ( vec_len [i] . ties joints ) 0
    : ( Vec i ) map ( us_places . ties joints . b joints )
    : i n ? own ( vec_len [i] map ) nb
    // bounded: asked for by the caller
    : ( Vec i ) joints ( vec_with_cap [i] + n 1 )
    // bounded: asked for by the caller
    : ( Vec f32 ) bind ( vec_with_cap [f32] * 12 + n 1 )
    ( vec_push [i] joints . b node )
    ( __push_bind bind . ties bind unit )
    : ~ i k 0
    ~ < k n {
        : i j ? own ( vec_at [i] map k ) k
        ? < j 0 { ( vec_push [i] joints . b node ) ( __push_bind bind . ties bind unit ) } {
            ( vec_push [i] joints + . b first j )
            : Aff undo ?? ( aff_inverse ( us_aff_of . b bind * 16 j ) ) { T r → r F → ( aff_one ) }
            ( __push_bind bind ( aff_mul undo . ties bind ) unit )
        }
        = k + k 1
    }
    ^ ( scene_skin sc @ Skin { ( string_from name ) joints bind . b node } )
}

@ __push_bind ( Vec f32 ) v Aff m f unit → v { ( push3 v . m x ) ( push3 v . m y ) ( push3 v . m z ) ( push3 v ( v3_scale . m t unit ) ) }

// ── blend shapes ──

// One blend shape: its name, its steps (1 is all of it) and for each step the
// changes of all points and normals.
: UsBlend { i name ( Vec f ) full ( Vec ( Vec f32 ) ) pos ( Vec ( Vec f32 ) ) nrm }

// Which shapes those are, as they are composed there: what a mesh's key says of them.
@ us_blends_key inout UsStage s UsPrim p inout String key → v {
    : ( Vec i ) targets ( us_targets s p US_SKEL_BLEND_SHAPE_TARGETS )
    ~ t targets {
        : UsPrim b ( us_prim_at s t )
        : UsIndex ix ( vec_at [UsIndex] . s indexes . b index )
        ( string_push_char key 98 )
        : ~ i k . b from
        ~ < k ( vec_len [UsSite] . ix sites ) {
            : UsSite a ( vec_at [UsSite] . ix sites k )
            ( string_push_int key . a layer ) ( string_push_char key 58 ) ( string_push_int key . a spec ) ( string_push_char key 32 )
            = k + k 1
        }
    }
}

@ us_blends inout UsStage s UsPrim p i points → ( Vec UsBlend ) {
    : ( Vec UsBlend ) out ( vec_new [UsBlend] )
    : ( Vec i ) names ( us_words_of s ( us_attr s p US_SKEL_BLEND_SHAPES ) 0.0 )
    : ( Vec i ) targets ( us_targets s p US_SKEL_BLEND_SHAPE_TARGETS )
    : ~ i k 0
    ~ & < k ( vec_len [i] names ) < k ( vec_len [i] targets ) {
        : UsPrim b ( us_prim_at s ( vec_at [i] targets k ) )
        : ( Vec i32 ) ix ( us_i32s_at s b US_POINT_INDICES 0.0 )
        : UsBlend o @ UsBlend { ( vec_at [i] names k ) ( vec_new [f] ) ( vec_new [( Vec f32 )] ) ( vec_new [( Vec f32 )] ) }
        ( __step_of s b US_OFFSETS US_NORMAL_OFFSETS 1.0 ix points o )
        : ( Vec i ) more ( us_props_like s b `inbetweens:` )
        ~ x more {
            : String t ( us_text . s names x )
            ? ( string_ends_with t `:normalOffsets` ) {} {
                // bounded: one name
                : ~ String nt ( string_clone t )
                ( string_push_str nt `:normalOffsets` )
                : f at ( us_prop_number s b x US_WEIGHT 0.0 )
                ? != at 0.0 { ( __step_of s b x ( us_name . s names ( string_bytes nt ) ) at ix points o ) } {}
            }
        }
        ( vec_push [UsBlend] out o )
        = k + k 1
    }
    ^ out
}

@ __step_of inout UsStage s UsPrim b i offsets i normals f full ( Vec i32 ) ix i points UsBlend into → v {
    ? ( us_may . s state points 48 ) {} { ^ }
    : ( Vec f32 ) d ( __spread ( us_f32s_at s ( us_attr s b offsets ) 0.0 ) ix points )
    : ( Vec f32 ) n ( __spread ( us_f32s_at s ( us_attr s b normals ) 0.0 ) ix points )
    ? == 0 ( vec_len [f32] d ) { ^ } {}
    // the steps grow
    : ~ i at ( vec_len [f] . into full )
    ~ & > at 0 > ( vec_at [f] . into full - at 1 ) full { = at - at 1 }
    : b _a ( vec_insert [f] . into full at full )
    : b _b ( vec_insert [( Vec f32 )] . into pos at d )
    : b _c ( vec_insert [( Vec f32 )] . into nrm at n )
}

// Three numbers for each point listed as three for every point.
@ __spread ( Vec f32 ) v ( Vec i32 ) ix i points → ( Vec f32 ) {
    : i n / ( vec_len [f32] v ) 3
    ? | == n 0 == ( vec_len [i32] ix ) 0 { ^ v } {}
    // bounded: asked for by the caller, once for places and once for normals
    : ( Vec f32 ) out ( vec_zeroed [f32] * 3 points )
    : ~ i k 0
    ~ & < k n < k ( vec_len [i32] ix ) {
        : i p # i ( vec_at [i32] ix k )
        ? & >= p 0 < p points { ( put3 out p ( at3 v k ) ) } {}
        = k + k 1
    }
    ^ out
}

@ us_blend_steps ( Vec UsBlend ) all → i {
    : ~ i n 0
    ~ b all { = n + n ( vec_len [f] . b full ) }
    ^ n
}

// The weights of all steps when the animation's shapes stand at `w`.
@ us_blend_weights ( Vec UsBlend ) all ( Vec i ) at ( Vec f ) w → ( Vec f ) {
    : ( Vec f ) out ( vec_new [f] )
    : ~ i k 0
    ~ < k ( vec_len [UsBlend] all ) {
        : i a ( vec_at [i] at k )
        ( shape_weights . ( vec_at [UsBlend] all k ) full ? >= a 0 ?? ( vec_get [f] w a ) { T x → x F → 0.0 } 0.0 out )
        = k + k 1
    }
    ^ out
}

// The steps as morph targets of every part.
@ us_blends_into inout UsStage s ( Vec UsBlend ) all PolyFrom from Aff place ( Vec Part ) parts → v {
    ~ b all {
        : ~ i k 0
        ~ < k ( vec_len [f] . b full ) {
            : ~ i j 0
            ~ < j ( vec_len [Part] parts ) {
                : ( Vec i32 ) point ( vec_at [( Vec i32 )] . from points j )
                ? & ( us_may . s state ( vec_len [i32] point ) 24 ) ( us_may . s state ( _tx_name_room ( us_text_len . s names . b name ) ) 1 ) {} { ^ }
                : ( Vec f32 ) dn ( vec_at [( Vec f32 )] . b nrm k )
                : Morph m @ Morph {
                    ( us_text_name . s names . b name ) ( poly_deltas ( vec_at [( Vec f32 )] . b pos k ) point place )
                    ? == ( vec_len [f32] dn ) 0 ( vec_new [f32] ) ( poly_deltas dn point ( aff_one ) )
                }
                ( vec_push [Morph] . ( vec_at [Part] parts j ) morphs m )
                = j + j 1
            }
            = k + k 1
        }
    }
}
