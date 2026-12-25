// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// vec_range_version.nu — loops whose Vec accesses run unchecked in a copy
// of the loop, entered only when every index the loop can form is inside
// its Vec (AGORA-1182), and loops that keep their checks: an index read
// from another Vec, a counter that steps by 2, a guard that fails (the
// bound is past the end) and the loop as it was runs. vec_range_version_ir.sh
// checks which loops are copied, and that a loop that shrinks its Vec
// still stops at the first index past the new end.
// A row-major column — the counter times a stride, plus an offset — is
// copied too, its guard testing the column's first and last index
// (AGORA-1198).
// A loop nest is copied whole, one guard for all of it: each index has a
// range over every counter of the nest (AGORA-1267). Not a nest that
// calls a function of the program's: its inner loop is copied alone. A
// `~ <=` loop is copied too, and so is a loop whose index is bounded by
// what the branches on the way to its access say, or by a range the loop
// keeps. A scalar element is read or written in the copy as it is; any
// other stays a call (AGORA-1276).
// Prints 1000, 45, 3, -1, 190, 20, 21, 480, 4, -1, 1017, 36, 8, -1, 6, 360,
// 0, 105, 27, 19, 630, 8, 2, 43, 19, 30780, 30, 552 and 300.

$ `stdlib/core/vec.nu`

// the counter plus an offset fixed for the loop (row * w + c): copied
@ fill ( Vec i ) px i w i row i c → v {
    : ~ i x 0
    ~ < x w {
        ( vec_put [i] px + * row w x + c x )
        = x + x 1
    }
}

// an offset below the counter (x - 1, x from 1): copied
@ sum_prev ( Vec i ) v i n → i {
    : ~ i s 0
    : ~ i x 1
    : i m + n 1
    ~ < x m {
        = s + s ( vec_at [i] v - x 1 )
        = x + x 1
    }
    ^ s
}

// the bound may be past the end: then the copy is not entered, and the
// loop as it was returns before its index leaves the Vec
@ first_at_least ( Vec i ) v i n i t → i {
    : ~ i x 0
    ~ < x n {
        ? >= ( vec_at [i] v x ) t { ^ x } {}
        = x + x 1
    }
    ^ -1
}

// an index read from another Vec: that access keeps its check, the one
// reading the index list goes unchecked in the copy
@ gather ( Vec i ) lut ( Vec i ) idx i n → i {
    : ~ i s 0
    : ~ i x 0
    ~ < x n {
        = s + s ( vec_at [i] lut ( vec_at [i] idx x ) )
        = x + x 1
    }
    ^ s
}

// the counter times a stride plus an offset (y * w + x): copied, the
// guard testing the first and the last index of the column
@ col_sum ( Vec i ) v i w i h i x → i {
    : ~ i s 0
    : ~ i y 0
    ~ < y h {
        = s + s ( vec_at [i] v + * y w x )
        = y + y 1
    }
    ^ s
}

// the column may run past the end: then the copy is not entered, and the
// loop as it was returns before its index leaves the Vec
@ col_find ( Vec i ) v i w i h i x i t → i {
    : ~ i y 0
    ~ < y h {
        ? >= ( vec_at [i] v + x * w y ) t { ^ y } {}
        = y + y 1
    }
    ^ -1
}

// a block of n × n cells at (x0, y0) in a grid of width w: the nest is
// copied whole, the guard testing the least and the greatest index
@ paint ( Vec i ) fb i w i x0 i y0 i n i c → v {
    : ~ i y 0
    ~ < y n {
        : i row * + y0 y w
        : ~ i x 0
        ~ < x n {
            ( vec_put [i] fb + + row x0 x c )
            = x + x 1
        }
        = y + y 1
    }
}

// the same block searched: it may run past the end, then the copy is not
// entered and the nest as it was returns before its index leaves the Vec
@ block_find ( Vec i ) v i w i x0 i y0 i n i t → i {
    : ~ i y 0
    ~ < y n {
        : ~ i x 0
        ~ < x n {
            : i k + * + y0 y w + x0 x
            ? >= ( vec_at [i] v k ) t { ^ k } {}
            = x + x 1
        }
        = y + y 1
    }
    ^ -1
}

// (a function of the program's, named like the library's Vec helpers)
@ vec_weight i c → i { ^ + c 1 }

// a nest that calls a function of the program's: not copied whole, its
// inner loop alone is
@ paint_weighted ( Vec i ) fb i w i n → i {
    : ~ i s 0
    : ~ i y 0
    ~ < y n {
        : i wt ( vec_weight y )
        : ~ i x 0
        ~ < x n {
            = s + s * wt ( vec_at [i] fb + * y w x )
            = x + x 1
        }
        = y + y 1
    }
    ^ s
}

// a `~ <=` loop: copied
@ sum_to ( Vec i ) v i n → i {
    : ~ i s 0
    : ~ i x 0
    ~ <= x n {
        = s + s ( vec_at [i] v x )
        = x + x 1
    }
    ^ s
}

// an index narrowed by the branches on the way to it (doomfire's spread):
// dst = src - w - r + 1 with r = s % 3, within [-2, 2], is read only when
// 0 ≤ x - r + 1 < w, which bounds r by x and so dst by 0 from below. The
// loop is copied, its guard testing the range those facts leave
@ spread ( Vec i ) v i w i h i x i seed → i {
    : ~ i s seed
    : ~ i t 0
    : ~ i y 1
    ~ < y h {
        : i src + * y w x
        = s + * s 7 3
        : i r % s 3
        : i dx + - x r 1
        : i dst + - - src w r 1
        ? & >= dx 0 < dx w { = t + t ( vec_at [i] v dst ) } {}
        = y + y 1
    }
    ^ t
}

// an index the loop keeps in a range (pixels_demo's table walk): i steps
// by 7 and wraps at 10, so it stays in [0, 9] each round if it starts
// there. Copied, the guard testing where it starts: from 12 the test fails
// and the loop as it was runs
@ wrap_sum ( Vec i ) lut i start i steps → i {
    : ~ i i0 start
    : ~ i s 0
    : ~ i x 0
    ~ < x steps {
        = s + s ( vec_at [i] lut i0 )
        = i0 + i0 7
        ? >= i0 10 { = i0 - i0 10 } {}
        = x + x 1
    }
    ^ s
}

// an access inside a branch whose fact the guard cannot use (x < 2^62: no
// end of a range reaches it) keeps its check, and the read before it still
// runs unchecked: a range the guard does not take adds no test to it
@ gather_guarded ( Vec i ) lut ( Vec i ) idx i n → i {
    : ~ i s 0
    : ~ i x 0
    ~ < x n {
        : i k ( vec_at [i] idx x )
        ? < x 4611686018427387904 { = s + s ( vec_at [i] lut k ) } {}
        = x + x 1
    }
    ^ s
}

// a nest whose outer read the guard cannot bound (an offset read from a
// Vec): not copied whole; its inner loop is, with that offset fixed
@ rows_sum ( Vec i ) data ( Vec i ) offs i n i w → i {
    : ~ i s 0
    : ~ i y 0
    ~ < y n {
        : i base ( vec_at [i] offs y )
        : ~ i x 0
        ~ < x w { = s + s ( vec_at [i] data + base x ) = x + x 1 }
        = y + y 1
    }
    ^ s
}

// a counter that steps by 2: not copied
// a scalar element (an f64 here) is read in the copy as it is: the
// call and its check go (AGORA-1276)
@ fsum ( Vec f ) v i n → i {
    : ~ f s 0.0
    : ~ i k 0
    ~ < k n {
        = s + s ( vec_at [f] v k )
        = k + k 1
    }
    ^ # i s
}

// scalar puts in place: a double and a float element, each a computed
// value, and a number as it is (AGORA-1276)
@ scale ( Vec f ) v ( Vec f32 ) w ( Vec i ) c i n → v {
    : ~ i k 0
    ~ < k n {
        ( vec_put [f] v k * 0.5 # f k )
        ( vec_put [f32] w k # f32 * 2.0 # f k )
        ( vec_put [i] c k 7 )
        = k + k 1
    }
}

// a read at a number's index (`lut[0]`) stays a call that checks, and
// the read the guard takes is still in place (CodeRabbit, github#2896)
@ first_plus ( Vec i ) lut ( Vec i ) idx i n → i {
    : ~ i t 0
    : ~ i x 0
    ~ < x n {
        = t + + t ( vec_at [i] idx x ) ( vec_at [i] lut 0 )
        = x + x 1
    }
    ^ t
}

// a bool element stays a call, told its index is in range: only an
// integer or a float element is read in place
@ bsum ( Vec b ) v i n → i {
    : ~ i t 0
    : ~ i k 0
    ~ < k n {
        ? ( vec_at [b] v k ) { = t + t 1 } {}
        = k + k 1
    }
    ^ t
}

// A leaf — its only calls are its Vec accesses — called in a nest is
// inlined where it is called, and the nest is versioned whole: the guard
// bounds the leaf's wrapped indices, a phi of three ways, by the caller's
// counters (AGORA-1276). `around` is gameoflife's `neighbours`.
: i LW 6
: i LH 4

@ around ( Vec i ) g i x i y → i {
    : ~ i s 0
    : ~ i dy -1
    ~ <= dy 1 {
        : ~ i dx -1
        ~ <= dx 1 {
            : i yy0 + y dy
            : i xx0 + x dx
            : i yy ? < yy0 0 + yy0 LH ? >= yy0 LH - yy0 LH yy0
            : i xx ? < xx0 0 + xx0 LW ? >= xx0 LW - xx0 LW xx0
            = s + s ( vec_at [i] g + * yy LW xx )
            = dx + dx 1
        }
        = dy + dy 1
    }
    ^ s
}

@ blur ( Vec i ) g ( Vec i ) o → v {
    : ~ i y 0
    ~ < y LH {
        : ~ i x 0
        ~ < x LW {
            ( vec_put [i] o + * y LW x ( around g x y ) )
            = x + x 1
        }
        = y + y 1
    }
}

// a leaf with no loop (no `.ctl`: it takes the Vec itself) is inlined
// as well into a loop with an access of its own, and both reads are in
// place (CodeRabbit)
@ cell ( Vec i ) g i k → i { ^ ( vec_at [i] g k ) }

@ sum_cells ( Vec i ) g i n → i {
    : ~ i t 0
    : ~ i k 0
    ~ < k n {
        = t + + t ( cell g k ) ( vec_at [i] g k )
        = k + k 1
    }
    ^ t
}

// a leaf that writes through the Vec it takes keeps the write, inlined
// or not (CodeRabbit): each cell is bumped, then read
@ set_cell ( Vec i ) g i k i x → v { ( vec_put [i] g k x ) }

@ bump_all ( Vec i ) g i n → i {
    : ~ i t 0
    : ~ i k 0
    ~ < k n {
        ( set_cell g k + ( vec_at [i] g k ) 1 )
        = t + t ( vec_at [i] g k )
        = k + k 1
    }
    ^ t
}

// a parameter spelled like a type (`%Vec__i64`): its register is not, so the
// leaf is one like any other
@ cell_named ( Vec i ) g i Vec__i64 → i { ^ ( vec_at [i] g Vec__i64 ) }

@ sum_named ( Vec i ) g i n → i {
    : ~ i t 0
    : ~ i k 0
    ~ < k n {
        = t + + t ( cell_named g k ) ( vec_at [i] g k )
        = k + k 1
    }
    ^ t
}

// a call the leaf cannot be inlined into stays, and the search goes on:
// the call of cell after it is inlined (CodeRabbit); the loop reads g
// itself, so it is versioned
@ half i v → i { ^ / v 2 }

@ halved ( Vec i ) g i x → i { ^ ( half ( vec_at [i] g x ) ) }

@ sum_mixed ( Vec i ) g i n → i {
    : ~ i t 0
    : ~ i k 0
    ~ < k n {
        = t + + + t ( halved g k ) ( cell g k ) ( vec_at [i] g k )
        = k + k 1
    }
    ^ t
}

// not a leaf: it calls a function of the program's, and stays a call
@ twice i v → i { ^ * v 2 }

@ doubled ( Vec i ) g i x → i { ^ ( twice ( vec_at [i] g x ) ) }

@ sum_doubled ( Vec i ) g i n → i {
    : ~ i t 0
    : ~ i x 0
    ~ < x n {
        = t + t ( doubled g x )
        = x + x 1
    }
    ^ t
}

@ every_other ( Vec i ) v → i {
    : ~ i s 0
    : ~ i x 0
    ~ < x ( vec_len [i] v ) {
        = s + s ( vec_at [i] v x )
        = x + x 2
    }
    ^ s
}

@ main → i {
    : ( Vec i ) px ( vec_zeroed [i] 100 )
    : ~ i r 0
    ~ < r 10 { ( fill px 10 r + r 1 ) = r + r 1 }
    : ~ i t 0
    = r 0
    ~ < r 100 { = t + t ( vec_at [i] px r ) = r + r 1 }
    ( nurl_println ( nurl_str_int t ) )
    : ( Vec i ) v ( vec_new [i] )
    = r 0
    ~ < r 10 { ( vec_push [i] v r ) = r + r 1 }
    ( nurl_println ( nurl_str_int ( sum_prev v 10 ) ) )
    ( nurl_println ( nurl_str_int ( first_at_least v 1000 3 ) ) )
    ( nurl_println ( nurl_str_int ( first_at_least v 10 50 ) ) )
    : ( Vec i ) idx ( vec_new [i] )
    ( vec_push [i] idx 9 ) ( vec_push [i] idx 9 ) ( vec_push [i] idx 1 )
    ( nurl_println ( nurl_str_int * 10 ( gather v idx 3 ) ) )
    ( nurl_println ( nurl_str_int ( every_other v ) ) )
    ( nurl_println ( nurl_str_int + ( vec_at [i] px 99 ) 2 ) )
    : ( Vec i ) g ( vec_new [i] )
    = r 0
    ~ < r 100 { ( vec_push [i] g r ) = r + r 1 }
    ( nurl_println ( nurl_str_int ( col_sum g 10 10 3 ) ) )
    ( nurl_println ( nurl_str_int ( col_find g 10 1000 3 43 ) ) )
    ( nurl_println ( nurl_str_int ( col_find g 10 10 3 1000 ) ) )
    : ( Vec i ) fb ( vec_zeroed [i] 64 )
    ( paint fb 8 2 3 3 1 )
    ( paint fb 8 6 6 2 3 )
    = t 0
    = r 0
    ~ < r 64 { = t + t * ( vec_at [i] fb r ) r = r + r 1 }
    ( nurl_println ( nurl_str_int t ) )
    ( nurl_println ( nurl_str_int ( block_find g 10 6 3 9 36 ) ) )
    ( nurl_println ( nurl_str_int ( paint_weighted fb 8 4 ) ) )
    ( nurl_println ( nurl_str_int ( block_find g 10 1 1 2 99 ) ) )
    ( nurl_println ( nurl_str_int ( sum_to v 3 ) ) )
    ( nurl_println ( nurl_str_int ( spread g 10 10 0 1 ) ) )
    ( nurl_println ( nurl_str_int ( spread g 10 10 9 -5 ) ) )
    ( nurl_println ( nurl_str_int ( wrap_sum g 3 25 ) ) )
    ( nurl_println ( nurl_str_int ( wrap_sum g 12 3 ) ) )
    ( nurl_println ( nurl_str_int ( gather_guarded v idx 3 ) ) )
    : ( Vec i ) offs ( vec_new [i] )
    ( vec_push [i] offs 10 ) ( vec_push [i] offs 40 ) ( vec_push [i] offs 70 )
    ( nurl_println ( nurl_str_int ( rows_sum g offs 3 5 ) ) )
    : ( Vec f ) fv ( vec_new [f] )
    ( vec_push [f] fv 1.5 ) ( vec_push [f] fv 2.5 ) ( vec_push [f] fv 4.0 )
    ( nurl_println ( nurl_str_int ( fsum fv 3 ) ) )
    : ( Vec b ) bv ( vec_new [b] )
    ( vec_push [b] bv T ) ( vec_push [b] bv F ) ( vec_push [b] bv T )
    ( nurl_println ( nurl_str_int ( bsum bv 3 ) ) )
    : ( Vec f ) sv ( vec_zeroed [f] 4 )
    : ( Vec f32 ) sw ( vec_zeroed [f32] 4 )
    : ( Vec i ) sc ( vec_zeroed [i] 4 )
    ( scale sv sw sc 4 )
    : ~ f st 0.0
    = r 0
    ~ < r 4 {
        = st + + + st ( vec_at [f] sv r ) # f ( vec_at [f32] sw r ) # f ( vec_at [i] sc r )
        = r + r 1
    }
    ( nurl_println ( nurl_str_int # i st ) )
    ( nurl_println ( nurl_str_int ( first_plus v idx 3 ) ) )
    : ( Vec i ) bg ( vec_new [i] )
    = r 0
    ~ < r * LW LH { ( vec_push [i] bg r ) = r + r 1 }
    : ( Vec i ) bo ( vec_zeroed [i] * LW LH )
    ( blur bg bo )
    = t 0
    = r 0
    // (weighted by the index: a cell written to the wrong place shows)
    ~ < r * LW LH { = t + t * r ( vec_at [i] bo r ) = r + r 1 }
    ( nurl_println ( nurl_str_int t ) )
    ( nurl_println ( nurl_str_int ( sum_doubled bg LW ) ) )
    ( nurl_println ( nurl_str_int ( sum_cells bg * LW LH ) ) )
    ( nurl_println ( nurl_str_int ( sum_named bg * LW LH ) ) )
    ( nurl_println ( nurl_str_int ( sum_mixed bg * LW LH ) ) )
    : ( Vec i ) bz ( vec_new [i] )
    = r 0
    ~ < r * LW LH { ( vec_push [i] bz r ) = r + r 1 }
    ( nurl_println ( nurl_str_int ( bump_all bz * LW LH ) ) )
    ^ 0
}
