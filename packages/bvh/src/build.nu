// bvh/build.nu — a binary tree over boxes, by the surface area heuristic.
//
//   : ~ Boxes b ( boxes_new n )      room for n
//   ( boxes_push b lo hi )           one after the other: they are numbers 0, 1, …
//   : Bvh2 t ( bvh2_build b 3 12 )   at most 3 in a leaf, on 12 threads
//
// Where a node is cut is tried at the borders of up to 32 bins along each axis. The
// tree depends on the boxes alone, not on the number of threads.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/par.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/vmath/src/vec.nu`

// lo x y z, hi x y z, one box after the other.
: Boxes { ( Vec f32 ) v }

@ boxes_new i n → Boxes { ^ @ Boxes { ( vec_with_cap [f32] * 6 ? < n 0 0 n ) } }

@ boxes_push inout Boxes b V3 lo V3 hi → v {
    ( vec_push [f32] . b v ( _f32_below . lo x ) ) ( vec_push [f32] . b v ( _f32_below . lo y ) ) ( vec_push [f32] . b v ( _f32_below . lo z ) )
    ( vec_push [f32] . b v ( _f32_above . hi x ) ) ( vec_push [f32] . b v ( _f32_above . hi y ) ) ( vec_push [f32] . b v ( _f32_above . hi z ) )
}

@ boxes_len Boxes b → i { ^ / ( vec_len [f32] . b v ) 6 }

// The nearest f32 that is not above (below) x: a box stays around what it holds.
@ _f32_below f x → f32 {
    : f32 r # f32 x
    ? > # f r x {
        : i b ( f32_to_bits r )
        ^ ( bits_to_f32 ? > # f r 0.0 - b 1 ? == # f r 0.0 0x80000001 + b 1 )
    } {}
    ^ r
}

@ _f32_above f x → f32 { ^ # f32 - 0.0 # f ( _f32_below - 0.0 x ) }

// Node k: its box, and `a` / `n`. n > 0: a leaf of the n entries of `order` from
// a on. n = 0: its children are nodes a and a + 1. Node 0 is the root; parents
// come before their children.
: Bvh2 { ( Vec f32 ) box ( Vec i32 ) a ( Vec i32 ) n ( Vec i32 ) order }

@ bvh2_len Bvh2 t → i { ^ ( vec_len [i32] . t a ) }

: i _BINS 32

: _Bins { ( Vec f32 ) lo ( Vec f32 ) hi ( Vec i ) n ( Vec f ) right }

@ __bins_new → _Bins { ^ @ _Bins { ( vec_zeroed [f32] * 9 _BINS ) ( vec_zeroed [f32] * 9 _BINS ) ( vec_zeroed [i] * 3 _BINS ) ( vec_zeroed [f] _BINS ) } }

: f32 __FAR 3.0e38

inline @ __mn f32 a f32 b → f32 { ^ ? < a b a b }

inline @ __mx f32 a f32 b → f32 { ^ ? > a b a b }

// The box of the entries [from, to) into row `k` of `out`, and the box of their
// middles (times two) into `mid`.
@ __bound ( Slice f32 ) b ( Slice i32 ) ord i from i to ( Slice f32 ) out i k ( Slice f32 ) mid → v {
    : ~ f32 lx __FAR
    : ~ f32 ly __FAR
    : ~ f32 lz __FAR
    : ~ f32 hx # f32 -3.0e38
    : ~ f32 hy hx
    : ~ f32 hz hx
    : ~ f32 cx __FAR
    : ~ f32 cy __FAR
    : ~ f32 cz __FAR
    : ~ f32 dx hx
    : ~ f32 dy hx
    : ~ f32 dz hx
    : ~ i j from
    ~ < j to {
        : ( Slice f32 ) w ( slice_window [f32] b * 6 # i ( slice_at [i32] ord j ) 6 )
        : f32 ax ( slice_at [f32] w 0 )
        : f32 ay ( slice_at [f32] w 1 )
        : f32 az ( slice_at [f32] w 2 )
        : f32 bx ( slice_at [f32] w 3 )
        : f32 by ( slice_at [f32] w 4 )
        : f32 bz ( slice_at [f32] w 5 )
        = lx ( __mn lx ax ) = ly ( __mn ly ay ) = lz ( __mn lz az )
        = hx ( __mx hx bx ) = hy ( __mx hy by ) = hz ( __mx hz bz )
        : f32 mx + ax bx
        : f32 my + ay by
        : f32 mz + az bz
        = cx ( __mn cx mx ) = cy ( __mn cy my ) = cz ( __mn cz mz )
        = dx ( __mx dx mx ) = dy ( __mx dy my ) = dz ( __mx dz mz )
        = j + j 1
    }
    : ( Slice f32 ) o ( slice_window [f32] out * 6 k 6 )
    ( slice_put [f32] o 0 lx ) ( slice_put [f32] o 1 ly ) ( slice_put [f32] o 2 lz )
    ( slice_put [f32] o 3 hx ) ( slice_put [f32] o 4 hy ) ( slice_put [f32] o 5 hz )
    ( slice_put [f32] mid 0 cx ) ( slice_put [f32] mid 1 cy ) ( slice_put [f32] mid 2 cz )
    ( slice_put [f32] mid 3 dx ) ( slice_put [f32] mid 4 dy ) ( slice_put [f32] mid 5 dz )
}

// A box while it grows.
: _Run { f32 lx f32 ly f32 lz f32 hx f32 hy f32 hz }

inline @ __run0 → _Run { ^ @ _Run { __FAR __FAR __FAR # f32 -3.0e38 # f32 -3.0e38 # f32 -3.0e38 } }

inline @ __run_add _Run r ( Slice f32 ) lo ( Slice f32 ) hi i at → _Run {
    ^ @ _Run {
        ( __mn . r lx ( slice_at [f32] lo at ) ) ( __mn . r ly ( slice_at [f32] lo + at 1 ) ) ( __mn . r lz ( slice_at [f32] lo + at 2 ) )
        ( __mx . r hx ( slice_at [f32] hi at ) ) ( __mx . r hy ( slice_at [f32] hi + at 1 ) ) ( __mx . r hz ( slice_at [f32] hi + at 2 ) )
    }
}

inline @ __run_area _Run r → f {
    : f x - # f . r hx # f . r lx
    : f y - # f . r hy # f . r ly
    : f z - # f . r hz # f . r lz
    ^ + * x y + * y z * z x
}

// Where to cut: the axis, the first bin of the right side, what it costs in
// areas times entries; axis -1 when all middles are in one place.
: _Cut { i axis i bin f cost f origin f scale }

inline @ __bin_of f m f origin f scale i nb → i {
    // (written so that what is no number is in the first; middles as far as 32 bits go)
    : f x * - m origin scale
    ? > x 0.0 {} { ^ 0 }
    ? >= x # f nb { ^ - nb 1 } {}
    : i k # i x
    ^ ? < k 0 0 ? >= k nb - nb 1 k
}

// Bins for a node of n entries: few entries fill few.
@ __bins_for i n → i { ^ ? < n 24 8 ? < n 256 16 _BINS }

@ __scale_of f lo f hi i nb → f { ^ ? > - hi lo 1.0e-30 / * 0.9999 # f nb - hi lo 0.0 }

inline @ __into ( Slice f32 ) lo ( Slice f32 ) hi ( Slice i ) cn i bin f32 ax f32 ay f32 az f32 bx f32 by f32 bz → v {
    : ( Slice f32 ) l ( slice_window [f32] lo * 3 bin 3 )
    : ( Slice f32 ) h ( slice_window [f32] hi * 3 bin 3 )
    ( slice_put [f32] l 0 ( __mn ( slice_at [f32] l 0 ) ax ) ) ( slice_put [f32] l 1 ( __mn ( slice_at [f32] l 1 ) ay ) ) ( slice_put [f32] l 2 ( __mn ( slice_at [f32] l 2 ) az ) )
    ( slice_put [f32] h 0 ( __mx ( slice_at [f32] h 0 ) bx ) ) ( slice_put [f32] h 1 ( __mx ( slice_at [f32] h 1 ) by ) ) ( slice_put [f32] h 2 ( __mx ( slice_at [f32] h 2 ) bz ) )
    ( slice_put [i] cn bin + 1 ( slice_at [i] cn bin ) )
}

@ __cut ( Slice f32 ) b ( Slice i32 ) ord i from i to ( Slice f32 ) mid _Bins bins → _Cut {
    : ( Slice f32 ) lo ( slice_from_vec [f32] . bins lo )
    : ( Slice f32 ) hi ( slice_from_vec [f32] . bins hi )
    : ( Slice i ) cn ( slice_from_vec [i] . bins n )
    : ( Slice f ) right ( slice_from_vec [f] . bins right )
    : i nb ( __bins_for - to from )
    : ~ i k 0
    ~ < k * 9 nb { ( slice_put [f32] lo k __FAR ) ( slice_put [f32] hi k # f32 -3.0e38 ) = k + k 1 }
    = k 0
    ~ < k * 3 nb { ( slice_put [i] cn k 0 ) = k + k 1 }
    : f ox # f ( slice_at [f32] mid 0 )
    : f oy # f ( slice_at [f32] mid 1 )
    : f oz # f ( slice_at [f32] mid 2 )
    : f sx ( __scale_of ox # f ( slice_at [f32] mid 3 ) nb )
    : f sy ( __scale_of oy # f ( slice_at [f32] mid 4 ) nb )
    : f sz ( __scale_of oz # f ( slice_at [f32] mid 5 ) nb )
    : ~ i j from
    ~ < j to {
        : ( Slice f32 ) w ( slice_window [f32] b * 6 # i ( slice_at [i32] ord j ) 6 )
        : f32 ax ( slice_at [f32] w 0 )
        : f32 ay ( slice_at [f32] w 1 )
        : f32 az ( slice_at [f32] w 2 )
        : f32 bx ( slice_at [f32] w 3 )
        : f32 by ( slice_at [f32] w 4 )
        : f32 bz ( slice_at [f32] w 5 )
        ( __into lo hi cn ( __bin_of # f + ax bx ox sx nb ) ax ay az bx by bz )
        ( __into lo hi cn + nb ( __bin_of # f + ay by oy sy nb ) ax ay az bx by bz )
        ( __into lo hi cn + * 2 nb ( __bin_of # f + az bz oz sz nb ) ax ay az bx by bz )
        = j + j 1
    }
    : ~ _Cut best @ _Cut { -1 0 1.0e300 0.0 0.0 }
    : ~ i ax 0
    ~ < ax 3 {
        : f sc ? == ax 0 sx ? == ax 1 sy sz
        ? > sc 0.0 {
            : i row * ax nb
            : ~ _Run r ( __run0 )
            : ~ i m 0
            = k - nb 1
            ~ > k 0 {
                = m + m ( slice_at [i] cn + row k )
                = r ( __run_add r lo hi * 3 + row k )
                ( slice_put [f] right k ? > m 0 * # f m ( __run_area r ) 1.0e300 )
                = k - k 1
            }
            = r ( __run0 )
            = m 0
            = k 1
            ~ < k nb {
                = m + m ( slice_at [i] cn + row - k 1 )
                = r ( __run_add r lo hi * 3 + row - k 1 )
                ? > m 0 {
                    : f c + * # f m ( __run_area r ) ( slice_at [f] right k )
                    ? < c . best cost { = best @ _Cut { ax k c ? == ax 0 ox ? == ax 1 oy oz sc } } {}
                } {}
                = k + k 1
            }
        } {}
        = ax + ax 1
    }
    ^ best
}

// The entries of [from, to) that lie left of the cut to the front, each side in
// the order it had; how many there are.
@ __part ( Slice f32 ) b ( Slice i32 ) ord ( Slice i32 ) tmp i from i to _Cut c → i {
    : i ax . c axis
    : i nb ( __bins_for - to from )
    : ~ i l from
    : ~ i r 0
    : ~ i j from
    ~ < j to {
        : i32 e ( slice_at [i32] ord j )
        : ( Slice f32 ) w ( slice_window [f32] b * 6 # i e 6 )
        : f m # f + ( slice_at [f32] w ax ) ( slice_at [f32] w + ax 3 )
        ? < ( __bin_of m . c origin . c scale nb ) . c bin { ( slice_put [i32] ord l e ) = l + l 1 } { ( slice_put [i32] tmp r e ) = r + r 1 }
        = j + j 1
    }
    = j 0
    ~ < j r { ( slice_put [i32] ord + l j ( slice_at [i32] tmp j ) ) = j + j 1 }
    ^ - l from
}

// A tree while it is made, over the entries of `order`.
: _Grow { Bvh2 t ( Vec i ) todo }

@ __grow_new sink ( Vec i32 ) order → _Grow {
    ^ @ _Grow { @ Bvh2 { ( vec_new [f32] ) ( vec_new [i32] ) ( vec_new [i32] ) order } ( vec_new [i] ) }
}

@ __node_new Bvh2 t → i {
    : i k ( vec_len [i32] . t a )
    ( vec_push [i32] . t a # i32 0 )
    ( vec_push [i32] . t n # i32 0 )
    : ~ i c 0
    ~ < c 6 { ( vec_push [f32] . t box # f32 0.0 ) = c + c 1 }
    ^ k
}

// Cuts nodes until none is left to cut, or, with `stop` > 0, until nodes have at
// most `stop` entries: those are put into `later`, three numbers each: the
// node, from, to.
@ __grow_run ( Slice f32 ) b inout _Grow g i from i to i leaf i stop ( Vec i ) later → v {
    : _Bins bins ( __bins_new )
    : ( Vec i32 ) tmpv ( vec_zeroed [i32] - to from )
    : ( Slice i32 ) tmp ( slice_from_vec [i32] tmpv )
    : ( Vec f32 ) midv ( vec_zeroed [f32] 6 )
    : ( Slice f32 ) mid ( slice_from_vec [f32] midv )
    : i root ( __node_new . g t )
    ( vec_push [i] . g todo root ) ( vec_push [i] . g todo from ) ( vec_push [i] . g todo to )
    ~ > ( vec_len [i] . g todo ) 0 {
        : i top ( vec_len [i] . g todo )
        : i hi ( vec_at [i] . g todo - top 1 )
        : i lo ( vec_at [i] . g todo - top 2 )
        : i k ( vec_at [i] . g todo - top 3 )
        : b _t ( vec_truncate [i] . g todo - top 3 )
        : i n - hi lo
        ? & > stop 0 & <= n stop != k root {
            ( vec_push [i] later k ) ( vec_push [i] later lo ) ( vec_push [i] later hi )
            continue
        } {}
        ( __bound b ( slice_from_vec [i32] . . g t order ) lo hi ( slice_from_vec [f32] . . g t box ) k mid )
        ( vec_put [i32] . . g t a k # i32 lo )
        ( vec_put [i32] . . g t n k # i32 n )
        ? <= n 1 { continue } {}
        : _Cut c ( __cut b ( slice_from_vec [i32] . . g t order ) lo hi mid bins )
        : ~ i left 0
        ? >= . c axis 0 {
            // a leaf that costs no more to try than to go round
            : ( Slice f32 ) bx ( slice_window [f32] ( slice_from_vec [f32] . . g t box ) * 6 k 6 )
            : f area ( __run_area @ _Run { ( slice_at [f32] bx 0 ) ( slice_at [f32] bx 1 ) ( slice_at [f32] bx 2 ) ( slice_at [f32] bx 3 ) ( slice_at [f32] bx 4 ) ( slice_at [f32] bx 5 ) } )
            ? & <= n leaf >= + . c cost area * # f n area { continue } {}
            = left ( __part b ( slice_from_vec [i32] . . g t order ) tmp lo hi c )
        } { ? <= n leaf { continue } {} }
        // (all middles in one place, or a cut that rounding left empty: halves)
        ? | <= left 0 >= left n { = left / n 2 } {}
        : i kid ( __node_new . g t )
        : i kid2 ( __node_new . g t )
        ( vec_put [i32] . . g t a k # i32 kid )
        ( vec_put [i32] . . g t n k # i32 0 )
        ( vec_push [i] . g todo kid2 ) ( vec_push [i] . g todo + lo left ) ( vec_push [i] . g todo hi )
        ( vec_push [i] . g todo kid ) ( vec_push [i] . g todo lo ) ( vec_push [i] . g todo + lo left )
    }
}

@ __iota32 i n → ( Vec i32 ) {
    : ( Vec i32 ) v ( vec_with_cap [i32] n )
    : ~ i k 0
    ~ < k n { ( vec_push [i32] v # i32 k ) = k + k 1 }
    ^ v
}

// A tree with at most `leaf` entries in a leaf, on up to `threads` threads.
@ bvh2_build Boxes b i leaf i threads → Bvh2 {
    : i n ( boxes_len b )
    : i most ? < leaf 1 1 leaf
    : ~ _Grow g ( __grow_new ( __iota32 n ) )
    : ( Vec i ) later ( vec_new [i] )
    ? == n 0 { ^ ( mem_dup . g t ) } {}
    // (the same subtrees whatever the number of threads)
    : i stop ? < n 65536 0 / n 48
    ( __grow_run ( slice_from_vec [f32] . b v ) g 0 n most stop later )
    : i jobs / ( vec_len [i] later ) 3
    ? == jobs 0 { ^ ( mem_dup . g t ) } {}
    : ( Arc ( Vec f32 ) ) shared ( arc_new [( Vec f32 )] ( vec_clone [f32] . b v ) )
    : ( Arc ( Vec i32 ) ) order ( arc_new [( Vec i32 )] ( vec_clone [i32] . . g t order ) )
    : ( Arc ( Vec i ) ) what ( arc_new [( Vec i )] ( vec_clone [i] later ) )
    : ( Vec Bvh2 ) subs ( par_map_index [Bvh2] jobs threads \ i j → Bvh2 {
        : ( Vec i ) w ( arc_get [( Vec i )] what )
        ^ ( __subtree ( arc_get [( Vec f32 )] shared ) ( arc_get [( Vec i32 )] order ) ( vec_at [i] w + * 3 j 1 ) ( vec_at [i] w + * 3 j 2 ) most )
    } )
    : ~ i j 0
    ~ < j jobs {
        ( __graft . g t ( vec_at [Bvh2] subs j ) ( vec_at [i] later * 3 j ) ( vec_at [i] later + * 3 j 1 ) )
        = j + j 1
    }
    ^ ( mem_dup . g t )
}

@ __subtree ( Vec f32 ) b ( Vec i32 ) order i from i to i leaf → Bvh2 {
    : ( Vec i32 ) own ( vec_with_cap [i32] - to from )
    ( vec_extend_range [i32] own order from - to from )
    : ~ _Grow g ( __grow_new own )
    ( __grow_run ( slice_from_vec [f32] b ) g 0 - to from leaf 0 ( vec_new [i] ) )
    ^ ( mem_dup . g t )
}

// `sub` in place of node `at`, its entries from `from` on.
@ __graft Bvh2 t Bvh2 sub i at i from → v {
    : i base - ( bvh2_len t ) 1  // where its node 1 comes to be, less one
    : i m ( bvh2_len sub )
    : ~ i k 0
    ~ < k m {
        : i dst ? == k 0 at ( __node_new t )
        : i sn # i ( vec_at [i32] . sub n k )
        : i sa # i ( vec_at [i32] . sub a k )
        ( vec_put [i32] . t n dst # i32 sn )
        ( vec_put [i32] . t a dst # i32 ? > sn 0 + from sa + base sa )
        : ~ i c 0
        ~ < c 6 { ( vec_put [f32] . t box + * 6 dst c ( vec_at [f32] . sub box + * 6 k c ) ) = c + c 1 }
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [i32] . sub order ) { ( vec_put [i32] . t order + from k ( vec_at [i32] . sub order k ) ) = k + k 1 }
}

// What a ray that meets the root costs on average, in boxes and entries tried.
@ bvh2_cost Bvh2 t → f {
    : i m ( bvh2_len t )
    : ~ f c 0.0
    : ~ f root 1.0
    : ( Slice f32 ) bs ( slice_from_vec [f32] . t box )
    : ~ i k 0
    ~ < k m {
        : ( Slice f32 ) bx ( slice_window [f32] bs * 6 k 6 )
        : f a ( __run_area @ _Run { ( slice_at [f32] bx 0 ) ( slice_at [f32] bx 1 ) ( slice_at [f32] bx 2 ) ( slice_at [f32] bx 3 ) ( slice_at [f32] bx 4 ) ( slice_at [f32] bx 5 ) } )
        ? == k 0 { = root ? > a 0.0 a 1.0 } {}
        : i n # i ( vec_at [i32] . t n k )
        = c + c * a ? > n 0 # f n 1.0
        = k + k 1
    }
    ^ / c root
}
