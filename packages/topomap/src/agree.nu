// topomap/agree.nu — whole numbers that agree with each other as well as they can.
//
// Each of `n` regions is to get a level, and for every two that have to do with each other it is known what it costs when
// the one lies so and so much higher than the other. All of it together is made small with messages that go through the
// regions in turn, there and back: each tells its neighbours what each of their levels would cost on its side. What goes
// round in rings comes back stronger than it was, so a region tells on only a share of what it was told; no share is the
// best for all sheets, so a few are tried and the cheapest outcome is taken.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`

// So many levels there are, and two regions that are further apart than APART all cost the same.
: i LEVELS_MANY 72

: i APART 6

: i __WIDTH 13

// `apart`: for each pair 13 costs, of `b` lying -6 … 6 levels above `a`; `far`: of all else.
: Pairs { ( Vec i32 ) a ( Vec i32 ) b ( Vec f32 ) apart ( Vec f32 ) far }

@ pairs_new → Pairs { ^ @ Pairs { ( vec_new [i32] ) ( vec_new [i32] ) ( vec_new [f32] ) ( vec_new [f32] ) } }

// A pair of regions with nothing known yet: its number.
@ pairs_add inout Pairs p i a i b → i {
    : i at ( vec_len [i32] . p a )
    ( vec_push [i32] . p a # i32 a )
    ( vec_push [i32] . p b # i32 b )
    ( vec_push [f32] . p far # f32 0.0 )
    : ~ i d 0
    ~ < d __WIDTH { ( vec_push [f32] . p apart # f32 0.0 ) = d + d 1 }
    ^ at
}

// It costs `much` more that the second lies `d` above the first; what is further apart than APART is as if it were that.
@ pairs_cost inout Pairs p i at i d f much → v {
    : i q + * at __WIDTH + d APART
    ( vec_put [f32] . p apart q # f32 + much # f ( vec_at [f32] . p apart q ) )
}

// What the pairs of each region cost, one after another: `first`: where those of each begin; `other`: who the other is;
// `row`: where its 13 costs are, and whether they are to be read backwards.
: _Ties { ( Vec i32 ) first ( Vec i32 ) other ( Vec i32 ) pair ( Vec u ) back }

@ __ties_of i n Pairs p → _Ties {
    : i m ( vec_len [i32] . p a )
    : ~ ( Vec i32 ) first ( vec_zeroed [i32] + n 2 )
    : ~ i e 0
    ~ < e m {
        : i a # i ( vec_at [i32] . p a e )
        : i b2 # i ( vec_at [i32] . p b e )
        ( vec_put [i32] first + a 2 # i32 + 1 # i ( vec_at [i32] first + a 2 ) )
        ( vec_put [i32] first + b2 2 # i32 + 1 # i ( vec_at [i32] first + b2 2 ) )
        = e + e 1
    }
    : ~ i k 2
    ~ < k + n 2 { ( vec_put [i32] first k # i32 + # i ( vec_at [i32] first k ) # i ( vec_at [i32] first - k 1 ) ) = k + k 1 }
    : ~ _Ties t @ _Ties { first ( vec_zeroed [i32] * 2 m ) ( vec_zeroed [i32] * 2 m ) ( vec_zeroed [u] * 2 m ) }
    = e 0
    ~ < e m {
        : i a # i ( vec_at [i32] . p a e )
        : i b2 # i ( vec_at [i32] . p b e )
        : ~ i turn 0
        ~ < turn 2 {
            : i me ? == turn 0 a b2
            : i at # i ( vec_at [i32] . t first + me 1 )
            ( vec_put [i32] . t other at # i32 ? == turn 0 b2 a )
            ( vec_put [i32] . t pair at # i32 e )
            ( vec_put [u] . t back at # u turn )
            ( vec_put [i32] . t first + me 1 # i32 + at 1 )
            = turn + turn 1
        }
        = e + e 1
    }
    ^ t
}

// What was agreed on, and what all of it costs.
: Agreed { ( Vec i ) level f cost }

// What tie `q` costs when its own region lies at `x` and the other at `y`.
inline @ __tie_cost ( Slice f32 ) apart ( Slice f32 ) far ( Slice i32 ) pair ( Slice u ) back i q i x i y → f {
    : i e # i ( slice_at [i32] pair q )
    : i d ? == # i ( slice_at [u] back q ) 0 - y x - x y
    ^ ? | < d - 0 APART > d APART # f ( slice_at [f32] far e ) # f ( slice_at [f32] apart + * e __WIDTH + d APART )
}

// The levels, each 0 … LEVELS_MANY - 1. `own`: what each level costs a region by itself, LEVELS_MANY for each; `share`: how
// much of what it is told a region tells on; `keeps`: how much of its last message each new one keeps; `turns`: how often
// the messages go round.
@ agreed i n ( Vec f32 ) own Pairs p f share f keeps i turns → Agreed {
    : i ks LEVELS_MANY
    : i m ( vec_len [i32] . p a )
    : _Ties t ( __ties_of n p )
    : ( Slice i32 ) first ( slice_from_vec [i32] . t first )
    : ( Slice i32 ) other ( slice_from_vec [i32] . t other )
    : ( Slice i32 ) pair ( slice_from_vec [i32] . t pair )
    : ( Slice u ) back ( slice_from_vec [u] . t back )
    : ( Slice f32 ) apart ( slice_from_vec [f32] . p apart )
    : ( Slice f32 ) far ( slice_from_vec [f32] . p far )
    : ( Slice f32 ) mine ( slice_from_vec [f32] own )
    // what the first of each pair was told, and after all those, what the second was
    : ~ ( Vec f32 ) told ( vec_zeroed [f32] * * 2 m ks )
    : ( Slice f32 ) msg ( slice_from_vec [f32] told )
    : ~ ( Vec f32 ) sum ( vec_zeroed [f32] ks )
    : ( Slice f32 ) all ( slice_from_vec [f32] sum )
    : ~ ( Vec f32 ) rest ( vec_zeroed [f32] ks )
    : ( Slice f32 ) h ( slice_from_vec [f32] rest )
    : ~ ( Vec f32 ) fresh ( vec_zeroed [f32] ks )
    : ( Slice f32 ) new ( slice_from_vec [f32] fresh )
    : ~ ( Vec i ) best ( vec_zeroed [i] n )
    : ~ ( Vec i ) now ( vec_zeroed [i] n )
    : ~ f least 1.0e18
    : ~ i turn 0
    ~ < turn turns {
        : ~ i way 0
        ~ < way 2 {
            : ~ i step 0
            ~ < step n {
                : i r ? == way 0 step - - n 1 step
                : i q0 # i ( slice_at [i32] first r )
                : i q1 # i ( slice_at [i32] first + r 1 )
                ( __heard mine msg first pair back r m all )
                : ~ i q q0
                ~ < q q1 {
                    ? == > # i ( slice_at [i32] other q ) r == way 0 {
                        : i e # i ( slice_at [i32] pair q )
                        : b turned == # i ( slice_at [u] back q ) 1
                        ( __tell ( slice_window [f32] msg * ks + e ? turned m 0 ks ) ( slice_window [f32] msg * ks + e ? turned 0 m ks ) ( slice_window [f32] apart * e __WIDTH __WIDTH ) # f ( slice_at [f32] far e ) turned all h new share keeps )
                    } {}
                    = q + q 1
                }
                = step + step 1
            }
            = way + way 1
        }
        // the levels as they look now: each region in its turn, with those before it as they were chosen
        : ~ i r 0
        ~ < r n {
            : i q0 # i ( slice_at [i32] first r )
            : i q1 # i ( slice_at [i32] first + r 1 )
            : ~ i k 0
            ~ < k ks { ( slice_put [f32] all k ( slice_at [f32] mine + * r ks k ) ) = k + k 1 }
            : ~ i q q0
            ~ < q q1 {
                : i o # i ( slice_at [i32] other q )
                = k 0
                ? < o r {
                    : i l ( vec_at [i] now o )
                    ~ < k ks { ( slice_put [f32] all k # f32 + # f ( slice_at [f32] all k ) ( __tie_cost apart far pair back q k l ) ) = k + k 1 }
                } {
                    : i from * ks + # i ( slice_at [i32] pair q ) ? == # i ( slice_at [u] back q ) 1 m 0
                    ~ < k ks { ( slice_put [f32] all k # f32 + # f ( slice_at [f32] all k ) # f ( slice_at [f32] msg + from k ) ) = k + k 1 }
                }
                = q + q 1
            }
            : ~ i which 0
            = k 1
            ~ < k ks { ? < # f ( slice_at [f32] all k ) # f ( slice_at [f32] all which ) { = which k } {} = k + k 1 }
            ( vec_put [i] now r which )
            = r + r 1
        }
        : f cost ( __settled mine apart far first other pair back n now )
        ? < cost - least 0.001 { = least cost = best ( mem_dup now ) } {}
        = turn + turn 1
    }
    ^ @ Agreed { best least }
}

// All that a region knows of its levels: its own costs and what it was told.
@ __heard ( Slice f32 ) mine ( Slice f32 ) msg ( Slice i32 ) first ( Slice i32 ) pair ( Slice u ) back i r i m ( Slice f32 ) all → v {
    : i ks LEVELS_MANY
    : ~ i k 0
    ~ < k ks { ( slice_put [f32] all k ( slice_at [f32] mine + * r ks k ) ) = k + k 1 }
    : i end # i ( slice_at [i32] first + r 1 )
    : ~ i q # i ( slice_at [i32] first r )
    ~ < q end {
        : ( Slice f32 ) in ( slice_window [f32] msg * ks + # i ( slice_at [i32] pair q ) ? == # i ( slice_at [u] back q ) 1 m 0 ks )
        = k 0
        ~ < k ks { ( slice_put [f32] all k # f32 + # f ( slice_at [f32] all k ) # f ( slice_at [f32] in k ) ) = k + k 1 }
        = q + q 1
    }
}

// What a region tells the other of a pair: `in` is what it was told by it, `out` where its message goes.
@ __tell ( Slice f32 ) in ( Slice f32 ) out ( Slice f32 ) apart f far b turned ( Slice f32 ) all ( Slice f32 ) h ( Slice f32 ) new f share f keeps → v {
    : i ks LEVELS_MANY
    : ~ f low 1.0e18
    : ~ i k 0
    ~ < k ks {
        : f v - * share # f ( slice_at [f32] all k ) # f ( slice_at [f32] in k )
        ( slice_put [f32] h k # f32 v )
        = low ( f_min low v )
        = k + k 1
    }
    : f32 most # f32 + low far
    = k 0
    ~ < k ks { ( slice_put [f32] new k most ) = k + k 1 }
    : ~ i d 0
    ~ < d __WIDTH {
        // the other lies `up` above this one
        : i up - d APART
        : f32 c ( slice_at [f32] apart ? turned - - __WIDTH 1 d d )
        : i from ? < up 0 - 0 up 0
        : i many - ks ? < up 0 - 0 up up
        : ( Slice f32 ) a ( slice_window [f32] h from many )
        : ( Slice f32 ) o ( slice_window [f32] new + from up many )
        = k 0
        ~ < k many { : f32 v + ( slice_at [f32] a k ) c : f32 w ( slice_at [f32] o k ) ( slice_put [f32] o k ? < v w v w ) = k + k 1 }
        = d + d 1
    }
    // (only how they differ matters)
    : ~ f base 1.0e18
    = k 0
    ~ < k ks { = base ( f_min base # f ( slice_at [f32] new k ) ) = k + k 1 }
    = k 0
    ~ < k ks { ( slice_put [f32] out k # f32 + * keeps # f ( slice_at [f32] out k ) * - 1.0 keeps - # f ( slice_at [f32] new k ) base ) = k + k 1 }
}

// Each region on the level that is the cheapest for it as the others lie, until none moves any more; and what all costs.
@ __settled ( Slice f32 ) mine ( Slice f32 ) apart ( Slice f32 ) far ( Slice i32 ) first ( Slice i32 ) other ( Slice i32 ) pair ( Slice u ) back i n inout ( Vec i ) level → f {
    : ~ b moved T
    : ~ i turn 0
    : ~ f cost 0.0
    ~ & moved < turn 40 {
        = moved F
        = cost 0.0
        : ~ i r 0
        ~ < r n {
            : i q0 # i ( slice_at [i32] first r )
            : i q1 # i ( slice_at [i32] first + r 1 )
            : i was ( vec_at [i] level r )
            : ~ i to was
            : ~ f low 0.0
            : ~ f ties 0.0
            // (a level near one of its neighbours', or none is better)
            : ~ i k ? < was 7 0 - was 7
            : i end ? > was - LEVELS_MANY 8 LEVELS_MANY + was 8
            ~ < k end {
                : ~ f here 0.0
                : ~ i q q0
                ~ < q q1 { = here + here ( __tie_cost apart far pair back q k ( vec_at [i] level # i ( slice_at [i32] other q ) ) ) = q + q 1 }
                : f whole + here # f ( slice_at [f32] mine + * r LEVELS_MANY k )
                ? | == k ? < was 7 0 - was 7 < whole - low 0.0001 { = low whole = ties here = to k } {}
                = k + k 1
            }
            ? != to was { ( vec_put [i] level r to ) = moved T } {}
            = cost + cost - low * 0.5 ties
            = r + r 1
        }
        = turn + turn 1
    }
    ^ cost
}

// A whole hill may have come to lie some steps too high, with all in it in order: one after the other each region is moved
// by a few steps, or by `every` of them, together with all that would rather go along than stay, and where that costs less
// it is left so.
@ agreed_in_whole i n ( Vec f32 ) own Pairs p Agreed found i every → Agreed {
    : _Ties t ( __ties_of n p )
    : ( Slice i32 ) first ( slice_from_vec [i32] . t first )
    : ( Slice i32 ) other ( slice_from_vec [i32] . t other )
    : ( Slice i32 ) pair ( slice_from_vec [i32] . t pair )
    : ( Slice u ) back ( slice_from_vec [u] . t back )
    : ( Slice f32 ) apart ( slice_from_vec [f32] . p apart )
    : ( Slice f32 ) far ( slice_from_vec [f32] . p far )
    : ( Slice f32 ) mine ( slice_from_vec [f32] own )
    : ~ ( Vec i ) level ( mem_dup . found level )
    : ~ ( Vec i32 ) along ( vec_zeroed [i32] n )
    : ~ i moves 0
    : ~ f cost . found cost
    // (so many ties are looked at at most)
    : ~ i work 400000000
    : ~ b better T
    : ~ i round 0
    ~ & better < round 6 {
        = better F
        : ~ i k 0
        ~ & < k * 6 n > work 0 {
            : i me / k 6
            : i by ?? % k 6 { 0 → every 1 → - 0 every 2 → 1 3 → -1 4 → 2 _ → -2 }
            = moves + moves 1
            : ~ ( Vec i ) them ( vec_new [i] )
            ( vec_push [i] them me )
            ( vec_put [i32] along me # i32 moves )
            : ~ f more 0.0
            : ~ b inside T
            : ~ i at 0
            ~ & inside < at ( vec_len [i] them ) {
                : i r ( vec_at [i] them at )
                : i l ( vec_at [i] level r )
                : i l2 + l by
                ? | < l2 0 >= l2 LEVELS_MANY { = inside F } {
                    : ~ i q # i ( slice_at [i32] first r )
                    : i end # i ( slice_at [i32] first + r 1 )
                    = work - work - end q
                    ~ < q end {
                        : i o # i ( slice_at [i32] other q )
                        ? == # i ( vec_at [i32] along o ) moves {} {
                            : i m ( vec_at [i] level o )
                            ? > - ( __tie_cost apart far pair back q l2 m ) ( __tie_cost apart far pair back q l m ) 0.15 { ( vec_put [i32] along o # i32 moves ) ( vec_push [i] them o ) } {}
                        }
                        = q + q 1
                    }
                }
                = at + at 1
            }
            ? & inside < ( vec_len [i] them ) n {
                ~ r them {
                    : i l ( vec_at [i] level r )
                    = more + more - # f ( slice_at [f32] mine + * r LEVELS_MANY + l by ) # f ( slice_at [f32] mine + * r LEVELS_MANY l )
                    : ~ i q # i ( slice_at [i32] first r )
                    : i end # i ( slice_at [i32] first + r 1 )
                    = work - work - end q
                    ~ < q end {
                        : i o # i ( slice_at [i32] other q )
                        ? == # i ( vec_at [i32] along o ) moves {} { : i m ( vec_at [i] level o ) = more + more - ( __tie_cost apart far pair back q + l by m ) ( __tie_cost apart far pair back q l m ) }
                        = q + q 1
                    }
                }
                ? < more -0.01 { ~ r them { ( vec_put [i] level r + by ( vec_at [i] level r ) ) } = cost + cost more = better T } {}
            } {}
            = k + k 1
        }
        : f settled ( __settled mine apart far first other pair back n level )
        = cost settled
        = round + round 1
    }
    ^ @ Agreed { level cost }
}
