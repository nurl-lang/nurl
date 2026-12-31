// scene3d/pose.nu — a scene at a moment.
//
//   ( scene_length sc a )     → f      how long animation a lasts, s
//   ( pose_at sc a t )        → Pose   where every node is at t (a: -1 for the
//                                      scene as it stands)
//   ( pose_all sc t )         → Pose   all animations at once, those that loop over
//                                      and over
//   ( pose_part sc p n k )    → Part   part k of node n's mesh, bent by its
//                                      morph targets and skin, in world space
//                                      when it has a skin, else in the node's
//
// The scene is not changed, so frames can be made side by side.

$ `stdlib/core/vec.nu`
$ `scene.nu`

: Pose {
    ( Vec Aff ) world  // of every node
    ( Vec ( Vec f ) ) weights  // of its morph targets
    ( Vec b ) hidden  // it, or a node above it
}

@ anim_length Anim a → f {
    : ~ f t 0.0
    ~ m . a motions {
        : i n ( vec_len [f] . m times )
        ? > n 0 { = t ( f_max t ( vec_at [f] . m times - n 1 ) ) } {}
    }
    ^ t
}

@ scene_length Scene sc i anim → f {
    ^ ?? ( vec_get [Anim] . sc anims anim ) { T a → ( anim_length a ) F → 0.0 }
}

// The numbers of motion m at t, `n` of them; none where it has too few keys.
@ motion_at Motion m f t i n → ( Vec f ) {
    : ~ ( Vec f ) out ( vec_with_cap [f] n )
    : i keys ( vec_len [f] . m times )
    : i per ?? . m how { Cubic → * 3 n _ → n }
    ? | | == keys 0 < n 1 < ( vec_len [f] . m values ) * keys per { ^ out } {}
    : ( Slice f ) v ( slice_from_vec [f] . m values )
    : i off ?? . m how { Cubic → n _ → 0 }  // the value inside a key
    : i a ( keys_find . m times t )
    : f ta ( vec_at [f] . m times a )
    : ~ i c 0
    ? | <= t ta >= + a 1 keys {
        ~ < c n { ( vec_push [f] out ( slice_at [f] v + + * a per off c ) ) = c + c 1 }
        ^ out
    } {}
    : f d - ( vec_at [f] . m times + a 1 ) ta
    : f x ? > d 0.0 / - t ta d 0.0
    : i ka * a per
    : i kb + ka per
    ?? . m how {
        Step → { ~ < c n { ( vec_push [f] out ( slice_at [f] v + ka c ) ) = c + c 1 } }
        Linear → {
            : b turn ?? . m what { Turn → == n 4 _ → F }
            ? turn {
                : Quat q ( quat_slerp ( __quat_at v ka ) ( __quat_at v kb ) x )
                ( vec_push [f] out . q x ) ( vec_push [f] out . q y ) ( vec_push [f] out . q z ) ( vec_push [f] out . q w )
            } { ~ < c n { ( vec_push [f] out ( f_lerp ( slice_at [f] v + ka c ) ( slice_at [f] v + kb c ) x ) ) = c + c 1 } }
        }
        Cubic → {
            ~ < c n {
                : f p ( slice_at [f] v + + ka n c )
                : f mo * d ( slice_at [f] v + + ka * 2 n c )
                : f q ( slice_at [f] v + + kb n c )
                : f mi * d ( slice_at [f] v + kb c )
                ( vec_push [f] out ( hermite p mo q mi x ) )
                = c + c 1
            }
        }
    }
    ^ out
}

@ __quat_at ( Slice f ) v i k → Quat {
    ^ @ Quat { ( slice_at [f] v k ) ( slice_at [f] v + k 1 ) ( slice_at [f] v + k 2 ) ( slice_at [f] v + k 3 ) }
}

@ __v3_of ( Vec f ) v → V3 { ^ @ V3 { ( vec_at [f] v 0 ) ( vec_at [f] v 1 ) ( vec_at [f] v 2 ) } }

// How many morph targets node n's mesh has.
@ node_targets Scene sc SceneNode n → i {
    ^ ?? ( vec_get [Mesh] . sc meshes . n mesh ) {
        T m → {
            : ~ i most 0
            ~ p . m parts { ? > ( vec_len [Morph] . p morphs ) most { = most ( vec_len [Morph] . p morphs ) } {} }
            most
        }
        F → 0
    }
}

// Worlds of all nodes, each worked out once: parents first wherever they
// stand in the list. A node whose parents lead back to itself stands on its own.
@ __worlds ( Vec SceneNode ) nodes ( Vec Aff ) local → ( Vec Aff ) {
    : i n ( vec_len [SceneNode] nodes )
    : ( Vec Aff ) world ( vec_clone [Aff] local )
    : ( Vec i ) done ( vec_zeroed [i] n )
    : ~ ( Vec i ) chain ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        : ~ i at k
        ~ & & >= at 0 < at n == 0 ( vec_at [i] done at ) {
            ( vec_put [i] done at 1 )
            ( vec_push [i] chain at )
            = at . ( vec_at [SceneNode] nodes at ) parent
        }
        // (back at a node of this very chain: it and what was met after it are the ring)
        ? & & >= at 0 < at n == 1 ( vec_at [i] done at ) {
            : ~ i j - ( vec_len [i] chain ) 1
            ~ & >= j 0 != ( vec_at [i] chain j ) at { ( vec_put [i] done ( vec_at [i] chain j ) 3 ) = j - j 1 }
            ( vec_put [i] done at 3 )
        } {}
        ~ > ( vec_len [i] chain ) 0 {
            ?? ( vec_pop [i] chain ) {
                T c → {
                    : i p . ( vec_at [SceneNode] nodes c ) parent
                    ? & & & >= p 0 < p n == 2 ( vec_at [i] done p ) != 3 ( vec_at [i] done c ) { ( vec_put [Aff] world c ( aff_mul ( vec_at [Aff] world p ) ( vec_at [Aff] local c ) ) ) } {}
                    ( vec_put [i] done c 2 )
                }
                F → {}
            }
        }
        = k + k 1
    }
    ^ world
}

// Which nodes are not shown: those that are hidden, and what hangs on them. Each is asked
// once: on the way up from one the answer of a node already known holds for all below it.
@ __hidden_of ( Vec SceneNode ) nodes → ( Vec b ) {
    : i n ( vec_len [SceneNode] nodes )
    : ( Vec b ) hidden ( vec_zeroed [b] n )
    : ( Vec b ) known ( vec_zeroed [b] n )
    : ( Vec i ) chain ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        : ~ i at k
        ~ & & >= at 0 < at n ! ( vec_at [b] known at ) {
            ( vec_put [b] known at T )
            ( vec_push [i] chain at )
            = at . ( vec_at [SceneNode] nodes at ) parent
        }
        // (in a ring the node it closes at is not answered yet, and says no)
        : ~ b h & & >= at 0 < at n ( vec_at [b] hidden at )
        : ~ i j - ( vec_len [i] chain ) 1
        ~ >= j 0 {
            : i c ( vec_at [i] chain j )
            = h | h . ( vec_at [SceneNode] nodes c ) hidden
            ( vec_put [b] hidden c h )
            = j - j 1
        }
        ( vec_clear [i] chain )
        = k + k 1
    }
    ^ hidden
}

@ pose_at Scene sc i anim f t → Pose {
    : ( Vec i ) which ( vec_new [i] )
    ( vec_push [i] which anim )
    ^ ( __pose sc which t F )
}

@ pose_all Scene sc f t → Pose { ^ ( __pose sc ( vec_iota 0 ( vec_len [Anim] . sc anims ) ) t T ) }

@ __pose Scene sc ( Vec i ) which f t0 b looping → Pose {
    : i n ( vec_len [SceneNode] . sc nodes )
    : ~ ( Vec Trs ) trs ( vec_with_cap [Trs] n )
    : ~ ( Vec b ) moved ( vec_with_cap [b] n )
    : ~ ( Vec ( Vec f ) ) weights ( vec_with_cap [( Vec f )] n )
    : ~ i k 0
    ~ < k n {
        : SceneNode nd ( vec_at [SceneNode] . sc nodes k )
        ( vec_push [Trs] trs @ Trs { . nd t . nd r . nd s } )
        ( vec_push [b] moved . nd trs )
        ? & == 0 ( vec_len [f] . nd weights ) & >= . nd mesh 0 < . nd mesh ( vec_len [Mesh] . sc meshes ) {
            ( vec_push [( Vec f )] weights ( vec_clone [f] . ( vec_at [Mesh] . sc meshes . nd mesh ) weights ) )
        } { ( vec_push [( Vec f )] weights ( vec_clone [f] . nd weights ) ) }
        = k + k 1
    }
    ~ anim which {
        ?? ( vec_get [Anim] . sc anims anim ) {
            T a → {
                : f len ( anim_length a )
                : f t ? & & looping . a loops > len 0.0 - t0 * len ( float_floor / t0 len ) t0
                ~ m . a motions {
                    ? & >= . m node 0 < . m node n {
                        : i nk . m node
                        : i width ?? . m what { Turn → 4 Shape → ( node_targets sc ( vec_at [SceneNode] . sc nodes nk ) ) _ → 3 }
                        : ( Vec f ) x ( motion_at m t width )
                        ? == ( vec_len [f] x ) width {
                            // (a node placed by a matrix goes on from where that puts it)
                            : ~ Trs r ? ( vec_at [b] moved nk ) ( vec_at [Trs] trs nk ) ( aff_split . ( vec_at [SceneNode] . sc nodes nk ) m )
                            ?? . m what {
                                Place → { = . r t ( __v3_of x ) }
                                Turn → { = . r r ( quat_unit @ Quat { ( vec_at [f] x 0 ) ( vec_at [f] x 1 ) ( vec_at [f] x 2 ) ( vec_at [f] x 3 ) } ) }
                                Size → { = . r s ( __v3_of x ) }
                                Shape → { ( vec_put [( Vec f )] weights nk ( vec_clone [f] x ) ) }
                            }
                            : b shape ?? . m what { Shape → T _ → F }
                            ? shape {} { ( vec_put [Trs] trs nk r ) ( vec_put [b] moved nk T ) }
                        } {}
                    } {}
                }
            }
            F → {}
        }
    }
    : ~ ( Vec Aff ) local ( vec_with_cap [Aff] n )
    = k 0
    ~ < k n {
        : Trs r ( vec_at [Trs] trs k )
        ( vec_push [Aff] local ? ( vec_at [b] moved k ) ( aff_trs . r t . r r . r s ) . ( vec_at [SceneNode] . sc nodes k ) m )
        = k + k 1
    }
    ^ @ Pose { ( __worlds . sc nodes local ) weights ( __hidden_of . sc nodes ) }
}

@ __aff12 ( Vec f32 ) v i k → Aff {
    ^ @ Aff { ( at3 v * 4 k ) ( at3 v + * 4 k 1 ) ( at3 v + * 4 k 2 ) ( at3 v + * 4 k 3 ) }
}

@ __aff_mad Aff a Aff b f w → Aff {
    ^ @ Aff { ( v3_mad . a x . b x w ) ( v3_mad . a y . b y w ) ( v3_mad . a z . b z w ) ( v3_mad . a t . b t w ) }
}

@ pose_part Scene sc Pose p i node i part → Part {
    : SceneNode nd ( vec_at [SceneNode] . sc nodes node )
    : Part src ( vec_at [Part] . ( vec_at [Mesh] . sc meshes . nd mesh ) parts part )
    : ~ Part out ( mem_dup src )
    : i n ( part_vertices src )
    : ( Vec f ) w ( vec_at [( Vec f )] . p weights node )
    : ~ b bent F
    : ~ i m 0
    ~ & < m ( vec_len [Morph] . src morphs ) < m ( vec_len [f] w ) {
        : f a ( vec_at [f] w m )
        : Morph mo ( vec_at [Morph] . src morphs m )
        ? != a 0.0 {
            ( __add_scaled . out pos . mo pos a )
            ( __add_scaled . out nrm . mo nrm a )
            = bent T
        } {}
        = m + m 1
    }
    ? & bent == ( vec_len [f32] . out nrm ) * 3 n {
        : ~ i v 0
        ~ < v n { : V3 q ( at3 . out nrm v ) ( put3 . out nrm v ( v3_unit_or q q ) ) = v + v 1 }
    } {}
    : ( Vec Morph ) none ( vec_new [Morph] )
    = . out morphs none
    ?? ( vec_get [Skin] . sc skins . nd skin ) {
        T sk → {
            : i nj ( vec_len [i] . sk joints )
            ? & & > nj 0 >= ( vec_len [i32] . src joints ) * 4 n >= ( vec_len [f32] . src weights ) * 4 n {
                : ~ ( Vec Aff ) jm ( vec_with_cap [Aff] nj )
                : ~ i j 0
                ~ < j nj {
                    : Aff wj ?? ( vec_get [Aff] . p world ( vec_at [i] . sk joints j ) ) { T x → x F → ( aff_one ) }
                    ( vec_push [Aff] jm ? >= ( vec_len [f32] . sk bind ) * 12 + j 1 ( aff_mul wj ( __aff12 . sk bind j ) ) wj )
                    = j + j 1
                }
                : b nrm == ( vec_len [f32] . out nrm ) * 3 n
                : b tan == ( vec_len [f32] . out tan ) * 4 n
                : ~ i v 0
                ~ < v n {
                    : ~ Aff b @ Aff { ( v3_zero ) ( v3_zero ) ( v3_zero ) ( v3_zero ) }
                    : ~ f sum 0.0
                    : ~ i c 0
                    ~ < c 4 {
                        : f wt # f ( vec_at [f32] . src weights + * 4 v c )
                        : i ji # i ( vec_at [i32] . src joints + * 4 v c )
                        ? & != wt 0.0 & >= ji 0 < ji nj { = b ( __aff_mad b ( vec_at [Aff] jm ji ) wt ) = sum + sum wt } {}
                        = c + c 1
                    }
                    ? > sum 0.0 {
                        ( put3 . out pos v ( v3_scale ( aff_point b ( at3 . out pos v ) ) / 1.0 sum ) )
                        ? nrm { ( put3 . out nrm v ( aff_normal b ( at3 . out nrm v ) ) ) } {}
                        ? tan {
                            : V3 t0 @ V3 { # f ( vec_at [f32] . out tan * 4 v ) # f ( vec_at [f32] . out tan + * 4 v 1 ) # f ( vec_at [f32] . out tan + * 4 v 2 ) }
                            : V3 t1 ( v3_unit_or ( aff_dir b t0 ) t0 )
                            ( vec_put [f32] . out tan * 4 v # f32 . t1 x ) ( vec_put [f32] . out tan + * 4 v 1 # f32 . t1 y ) ( vec_put [f32] . out tan + * 4 v 2 # f32 . t1 z )
                        } {}
                    } {}
                    = v + v 1
                }
            } {}
        }
        F → {}
    }
    ^ out
}

@ __add_scaled ( Vec f32 ) into ( Vec f32 ) d f a → v {
    ? == ( vec_len [f32] into ) ( vec_len [f32] d ) {} { ^ }
    : ( Slice f32 ) x ( slice_from_vec [f32] into )
    : ( Slice f32 ) y ( slice_from_vec [f32] d )
    : f32 k # f32 a
    : ~ i j 0
    ~ < j ( slice_len [f32] x ) { ( slice_put [f32] x j + ( slice_at [f32] x j ) * k ( slice_at [f32] y j ) ) = j + j 1 }
}
