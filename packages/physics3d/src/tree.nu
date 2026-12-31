// physics3d/tree.nu — a tree over boxes: which of them a box meets, which a ray.
//
// SceneNode k has its box in `box` (six numbers) and in `link` either its first
// child, the second behind it, or -1 - i for item i. Children come after their
// parent, so a loop from the back finds both before it. No node is more than 100
// below the root, whatever the boxes are like: TREE_STACK places are enough to
// walk it.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `num.nu`

: Tree {
    ( Vec f ) box
    ( Vec i ) link
    ( Vec i ) leaf  // which node item i is in; -1: none
    ( Vec i ) up  // the parent of a node
    ( Vec i ) work  // the items while a tree is built, and what is left to cut
    ( Vec f ) bins
    ( Vec f ) cost  // the surface when it was built, and now
}

: i TREE_BINS 16

: i TREE_STACK 256

@ tree_new → Tree {
    ^ @ Tree { ( vec_new [f] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_zeroed [f] * 14 TREE_BINS ) ( vec_zeroed [f] 2 ) }
}

inline @ tree_len Tree t → i { ^ ( vec_len [i] . t link ) }

inline @ __half_area f ax f ay f az f bx f by f bz → f {
    : f x - bx ax
    : f y - by ay
    : f z - bz az
    ^ + + * x y * y z * z x
}

// A tree over the items named in `items`, whose boxes are in `boxes` (six
// numbers each, by item). `all` is how many items there are to name.
@ tree_build Tree t ( Vec i ) items ( Vec f ) boxes i all → v {
    : i n ( vec_len [i] items )
    ( vec_clear [f] . t box ) ( vec_clear [i] . t link ) ( vec_clear [i] . t up )
    ( vec_clear [i] . t work )
    : ~ i k 0
    ? != ( vec_len [i] . t leaf ) all { ( vec_clear [i] . t leaf ) ( more_i . t leaf all ) } {}
    : ( Slice i ) leaf ( slice_from_vec [i] . t leaf )
    ~ < k all { ( slice_put [i] leaf k -1 ) = k + k 1 }
    ( vec_put [f] . t cost 0 0.0 ) ( vec_put [f] . t cost 1 0.0 )
    ? == n 0 { ^ } {}
    ( more_f . t box * 6 - * 2 n 1 )
    ( more_i . t link - * 2 n 1 )
    ( more_i . t up - * 2 n 1 )
    // items, then four numbers for each piece still to cut: node, from, to, depth
    ( more_i . t work + n 800 )
    : ( Slice i ) wk ( slice_from_vec [i] . t work )
    : ( Slice i ) it ( slice_window [i] wk 0 n )
    : ( Slice i ) todo ( slice_window [i] wk n 800 )
    : ( Slice f ) bx ( slice_from_vec [f] boxes )
    : ( Slice f ) nb ( slice_from_vec [f] . t box )
    : ( Slice i ) link ( slice_from_vec [i] . t link )
    : ( Slice i ) up ( slice_from_vec [i] . t up )
    : ( Slice f ) bins ( slice_from_vec [f] . t bins )
    = k 0
    ~ < k n { ( slice_put [i] it k ( vec_at [i] items k ) ) = k + k 1 }
    : ~ i used 1
    ( slice_put [i] up 0 -1 )
    : ~ i left 1
    ( slice_put [i] todo 0 0 ) ( slice_put [i] todo 1 0 ) ( slice_put [i] todo 2 n ) ( slice_put [i] todo 3 0 )
    ~ > left 0 {
        = left - left 1
        : i node ( slice_at [i] todo * 4 left )
        : i from ( slice_at [i] todo + * 4 left 1 )
        : i to ( slice_at [i] todo + * 4 left 2 )
        : i depth ( slice_at [i] todo + * 4 left 3 )
        : ~ Box3 all_of ( box3_none )
        : ~ Box3 mids ( box3_none )
        = k from
        ~ < k to {
            : Box3 b ( getbox bx * 6 ( slice_at [i] it k ) )
            = all_of ( box3_join all_of b )
            = mids ( box3_grow mids ( v3_add . b lo . b hi ) )
            = k + k 1
        }
        ( setbox nb * 6 node all_of )
        ? == - to from 1 {
            : i x ( slice_at [i] it from )
            ( slice_put [i] link node - -1 x )
            ( slice_put [i] leaf x node )
        } {
            : V3 sz ( v3_sub . mids hi . mids lo )
            : i ax ? & >= . sz x . sz y >= . sz x . sz z 0 ? >= . sz y . sz z 1 2
            : f lo ? == ax 0 . . mids lo x ? == ax 1 . . mids lo y . . mids lo z
            : f wide ? == ax 0 . sz x ? == ax 1 . sz y . sz z
            : ~ i cut -1
            ? & & > wide 0.0 > - to from 2 < depth 64 {
                : f per / * 0.999 # f TREE_BINS wide
                ( _tree_bins bx it bins from to ax lo per )
                : i at ( _tree_best bins )
                ? >= at 0 {
                    // the items of the first bins to the front
                    : ~ i a from
                    : ~ i b to
                    ~ < a b {
                        : i x ( slice_at [i] it a )
                        : f m + ( slice_at [f] bx + * 6 x ax ) ( slice_at [f] bx + + * 6 x 3 ax )
                        ? <= # i * - m lo per at { = a + a 1 } {
                            = b - b 1
                            ( slice_put [i] it a ( slice_at [i] it b ) )
                            ( slice_put [i] it b x )
                        }
                    }
                    ? & > a from < a to { = cut a } {}
                } {}
            } {}
            ? < cut 0 { = cut + from / - to from 2 } {}
            : i kids used
            = used + used 2
            ( slice_put [i] link node kids )
            ( slice_put [i] up kids node ) ( slice_put [i] up + kids 1 node )
            // the larger piece is kept for later, so that what waits stays short
            : b first > - cut from - to cut
            ( slice_put [i] todo * 4 left ? first kids + kids 1 )
            ( slice_put [i] todo + * 4 left 1 ? first from cut )
            ( slice_put [i] todo + * 4 left 2 ? first cut to )
            ( slice_put [i] todo + * 4 left 3 + depth 1 )
            ( slice_put [i] todo + * 4 left 4 ? first + kids 1 kids )
            ( slice_put [i] todo + * 4 left 5 ? first cut from )
            ( slice_put [i] todo + * 4 left 6 ? first to cut )
            ( slice_put [i] todo + * 4 left 7 + depth 1 )
            = left + left 2
        }
    }
    : f c ( __tree_cost nb )
    ( vec_put [f] . t cost 0 c ) ( vec_put [f] . t cost 1 c )
}

@ __tree_cost ( Slice f ) nb → f {
    : ~ f c 0.0
    : ~ i k 0
    ~ < k ( slice_len [f] nb ) {
        : ( Slice f ) w ( slice_window [f] nb k 6 )
        = c + c ( __half_area ( slice_at [f] w 0 ) ( slice_at [f] w 1 ) ( slice_at [f] w 2 ) ( slice_at [f] w 3 ) ( slice_at [f] w 4 ) ( slice_at [f] w 5 ) )
        = k + k 6
    }
    ^ c
}

// Each bin: count, box; behind the bins the same added up from the back.
@ _tree_bins ( Slice f ) bx ( Slice i ) it ( Slice f ) bins i from i to i ax f lo f per → v {
    : ~ i k 0
    ~ < k TREE_BINS {
        ( slice_put [f] bins * 7 k 0.0 )
        ( setbox bins + * 7 k 1 ( box3_none ) )
        = k + k 1
    }
    = k from
    ~ < k to {
        : ( Slice f ) w ( slice_window [f] bx * 6 ( slice_at [i] it k ) 6 )
        : f m + ( slice_at [f] w ax ) ( slice_at [f] w + 3 ax )
        : ( Slice f ) o ( slice_window [f] bins * 7 # i * - m lo per 7 )
        ( slice_put [f] o 0 + ( slice_at [f] o 0 ) 1.0 )
        ( setbox o 1 ( box3_join ( getbox o 1 ) ( getbox w 0 ) ) )
        = k + k 1
    }
}

// The bin after which to cut; -1: nowhere.
@ _tree_best ( Slice f ) bins → i {
    : ~ Box3 b ( box3_none )
    : ~ f n 0.0
    : ~ i k - TREE_BINS 1
    ~ > k 0 {
        = b ( box3_join b ( getbox bins + * 7 k 1 ) )
        = n + n ( slice_at [f] bins * 7 k )
        ( slice_put [f] bins + * 7 + TREE_BINS k 0 ? > n 0.0 * n ( __half_area . . b lo x . . b lo y . . b lo z . . b hi x . . b hi y . . b hi z ) -1.0 )
        = k - k 1
    }
    = b ( box3_none )
    = n 0.0
    : ~ f best 1.0e300
    : ~ i at -1
    ~ < k - TREE_BINS 1 {
        = b ( box3_join b ( getbox bins + * 7 k 1 ) )
        = n + n ( slice_at [f] bins * 7 k )
        : f right ( slice_at [f] bins * 7 + + TREE_BINS k 1 )
        ? & > n 0.0 >= right 0.0 {
            : f c + right * n ( __half_area . . b lo x . . b lo y . . b lo z . . b hi x . . b hi y . . b hi z )
            ? < c best { = best c = at k } {}
        } {}
        = k + k 1
    }
    ^ at
}

// The boxes of the items have changed: so do those of the nodes.
@ tree_refit Tree t ( Slice f ) boxes → v {
    : ( Slice f ) nb ( slice_from_vec [f] . t box )
    : ( Slice i ) link ( slice_from_vec [i] . t link )
    : ( Slice i ) leaf ( slice_from_vec [i] . t leaf )
    : ~ f c 0.0
    : ~ i k - ( slice_len [i] link ) 1
    ~ >= k 0 {
        : i l ( slice_at [i] link k )
        : ( Slice f ) o ( slice_window [f] nb * 6 k 6 )
        ? < l 0 {
            // (an item that was taken out has no box any more)
            : i x - -1 l
            ( setbox o 0 ? == k ( slice_at [i] leaf x ) ( getbox boxes * 6 x ) ( box3_none ) )
        } {
            : ( Slice f ) w ( slice_window [f] nb * 6 l 12 )
            ( setbox o 0 ( box3_join ( getbox w 0 ) ( getbox w 6 ) ) )
        }
        ? <= ( slice_at [f] o 0 ) ( slice_at [f] o 3 ) { = c + c ( __half_area ( slice_at [f] o 0 ) ( slice_at [f] o 1 ) ( slice_at [f] o 2 ) ( slice_at [f] o 3 ) ( slice_at [f] o 4 ) ( slice_at [f] o 5 ) ) } {}
        = k - k 1
    }
    ( vec_put [f] . t cost 1 c )
}

// Item i has the box b now: the nodes above it grow as far as it needs.
@ tree_grow Tree t i item Box3 b → v {
    : ( Slice f ) nb ( slice_from_vec [f] . t box )
    : ( Slice i ) up ( slice_from_vec [i] . t up )
    ? >= item ( vec_len [i] . t leaf ) { ^ } {}
    : ~ i k ( vec_at [i] . t leaf item )
    ? < k 0 { ^ } {}
    ( setbox nb * 6 k b )
    = k ( slice_at [i] up k )
    ~ >= k 0 {
        : Box3 o ( getbox nb * 6 k )
        ? ( box3_holds o b ) { ^ } {}
        ( setbox nb * 6 k ( box3_join o b ) )
        = k ( slice_at [i] up k )
    }
}

// Item i is no more.
@ tree_drop Tree t i item → v {
    ? >= item ( vec_len [i] . t leaf ) { ^ } {}
    : i k ( vec_at [i] . t leaf item )
    ? < k 0 { ^ } {}
    ( setbox ( slice_from_vec [f] . t box ) * 6 k ( box3_none ) )
    ( vec_put [i] . t leaf item -1 )
}

// How many times the cost of a tree just built this one has.
@ tree_wear Tree t → f {
    : f a ( vec_at [f] . t cost 0 )
    ^ ? > a 0.0 / ( vec_at [f] . t cost 1 ) a 1.0
}

// The items whose boxes meet b, at the end of `out`. `stack` is room to work in.
@ tree_meets Tree t Box3 b ( Vec i ) out ( Vec i ) stack → v {
    ? == ( vec_len [i] . t link ) 0 { ^ } {}
    : ( Slice f ) nb ( slice_from_vec [f] . t box )
    : ( Slice i ) link ( slice_from_vec [i] . t link )
    : ( Slice i ) st ( slice_from_vec [i] stack )
    ? ( box3_meet b ( getbox nb 0 ) ) {} { ^ }
    : ~ i n 1
    ( slice_put [i] st 0 0 )
    ~ > n 0 {
        = n - n 1
        : i l ( slice_at [i] link ( slice_at [i] st n ) )
        ? < l 0 { ( vec_push [i] out - -1 l ) } {
            : ( Slice f ) w ( slice_window [f] nb * 6 l 12 )
            ? ( box3_meet b ( getbox w 6 ) ) { ( slice_put [i] st n + l 1 ) = n + n 1 } {}
            ? ( box3_meet b ( getbox w 0 ) ) { ( slice_put [i] st n l ) = n + n 1 } {}
        }
    }
}

// Where a ray (as its start and one over its direction) enters a box, at most
// `far` away; above 1.0e300 where it does not.
inline @ ray_box Box3 b V3 o V3 inv f far → f {
    : f x0 * - . . b lo x . o x . inv x
    : f x1 * - . . b hi x . o x . inv x
    : f y0 * - . . b lo y . o y . inv y
    : f y1 * - . . b hi y . o y . inv y
    : f z0 * - . . b lo z . o z . inv z
    : f z1 * - . . b hi z . o z . inv z
    : f a ( f_max ( f_max ( f_min x0 x1 ) ( f_min y0 y1 ) ) ( f_max ( f_min z0 z1 ) 0.0 ) )
    : f c ( f_min ( f_min ( f_max x0 x1 ) ( f_max y0 y1 ) ) ( f_min ( f_max z0 z1 ) far ) )
    ^ ? <= a c a 1.0e301
}

// One over a number, with a large one for zero.
inline @ one_over f x → f { ^ ? > ( float_abs x ) 1.0e-200 / 1.0 x ? < x 0.0 -1.0e200 1.0e200 }

inline @ v3_over V3 d → V3 { ^ @ V3 { ( one_over . d x ) ( one_over . d y ) ( one_over . d z ) } }
