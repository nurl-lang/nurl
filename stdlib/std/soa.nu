// stdlib/std/soa.nu — a list of records kept field by field.
//
// A ( Vec P ) has its records whole, one after the other: the way to go where
// whole records are what is read. A ( Soa P ) has a column for each field, all
// the first fields together, then all the second: a loop over two fields of eight
// reads a quarter of the memory, and a CPU does four or eight of its steps at
// once.
//
//   : Point { u64 id f x f y }
//
//   : ~ ( SoaMaker Point ) m ( soa_maker [Point] )
//   ( soa_add [Point] m @ Point { 7 0.5 1.5 } )
//   : ( Soa Point ) ps ( soa_made [Point] m )
//   : ( Slice f ) x ( soa_f [Point] ps ( mem_field [Point] x ) )
//
// `P` is a struct of 1 to 55 fields that are all numbers of eight bytes (`i`,
// `u64`, `f`), with no `% Drop`, which the compiler checks. `( mem_field [P] x )` is the number of its field
// `x`, a constant. A column is a view of the list, to read and to write, for as
// long as nothing is pushed.
//
//   ( soa_new      [P] )           → ( Soa P )
//   ( soa_len      [P] t )         → i
//   ( soa_push     [P] t p )       a record more
//   ( soa_at       [P] t i )       → P             the i-th record, put together;
//                                  panics where there is none, as the next does
//   ( soa_put      [P] t i p )     …replaced
//   ( soa_truncate [P] t n )       the first n of them stay
//   ( soa_f        [P] t k )       → ( Slice f )   the column of field k, an `f`;
//                                  panics where that is no such field
//   ( soa_i        [P] t k )       → ( Slice i )   …an `i` or a `u64`
//   ( soa_u64      [P] t k )       → ( Slice u64 ) …the same
//
// Many records are better pushed through a SoaMaker, twice as fast: it takes
// them whole and turns 256 at a time into columns.
//
//   ( soa_maker    [P] )           → ( SoaMaker P )
//   ( soa_add      [P] m p )       `m` is changed: a `: ~` binding
//   ( soa_made     [P] m )         → ( Soa P )     all of them; `m` is used up

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Soa [P] {
    ( Vec ( Vec u64 ) ) cols  // a column a field, all as long: the bits of its numbers
}

@ soa_new [P] → ( Soa P ) {
    : i fields & ( mem_field_kinds [P] Soa ) 255
    : ( Vec ( Vec u64 ) ) cols ( vec_with_cap [( Vec u64 )] fields )
    : ~ i k 0
    ~ < k fields { ( vec_push [( Vec u64 )] cols ( vec_new [u64] ) ) = k + k 1 }
    ^ @ ( Soa P ) { cols }
}

@ soa_len [P] ( Soa P ) t → i { ^ ( vec_len [u64] ( vec_at [( Vec u64 )] . t cols 0 ) ) }

@ soa_push [P] ( Soa P ) t P p → v {
    : i fields & ( mem_field_kinds [P] Soa ) 255
    : ~ i k 0
    ~ < k fields {
        ( vec_push [u64] ( vec_at [( Vec u64 )] . t cols k ) ( mem_field_bits [P] p k ) )
        = k + k 1
    }
}

@ __soa_no_place i at i len → v { ( nurl_panic ( nurl_str_cat4 `Soa: there is no record ` ( nurl_str_int at ) ` among ` ( nurl_str_int len ) ) ) }

@ soa_put [P] ( Soa P ) t i at P p → v {
    ? >= # u64 at # u64 ( soa_len [P] t ) { ( __soa_no_place at ( soa_len [P] t ) ) } {}
    : i fields & ( mem_field_kinds [P] Soa ) 255
    : ~ i k 0
    ~ < k fields {
        ( vec_put [u64] ( vec_at [( Vec u64 )] . t cols k ) at ( mem_field_bits [P] p k ) )
        = k + k 1
    }
}

@ soa_at [P] ( Soa P ) t i at → P {
    ? >= # u64 at # u64 ( soa_len [P] t ) { ( __soa_no_place at ( soa_len [P] t ) ) } {}
    : i fields & ( mem_field_kinds [P] Soa ) 255
    : ~ P p ( mem_zero_fields [P] )
    : ~ i k 0
    ~ < k fields {
        = p ( mem_with_field_bits [P] p k ( vec_at [u64] ( vec_at [( Vec u64 )] . t cols k ) at ) )
        = k + k 1
    }
    ^ p
}

@ soa_truncate [P] ( Soa P ) t i n → v {
    ? | < n 0 >= n ( soa_len [P] t ) { ^ v } {}
    : ~ i k 0
    ~ < k ( vec_len [( Vec u64 )] . t cols ) {
        ( vec_truncate [u64] ( vec_at [( Vec u64 )] . t cols k ) n )
        = k + k 1
    }
}

// ── Built from a run of records ──────────────────────────────────────

: SoaMaker [P] {
    ( Soa P ) made
    ( Vec u64 ) kept  // the last records, up to 256, whole…
    ( Vec u64 ) turned  // …and by column, 256 words apart
    i n  // how many they are
}

@ soa_maker [P] → ( SoaMaker P ) {
    : i words * 256 & ( mem_field_kinds [P] Soa ) 255
    ^ @ ( SoaMaker P ) { ( soa_new [P] ) ( vec_zeroed [u64] words ) ( vec_zeroed [u64] words ) 0 }
}

// Column `k` of the records in `kept`, `fields` words each, to `to`.
simd @ __soa_one ( Slice u64 ) kept i fields i k ( Slice u64 ) to → v {
    : i n ( slice_len [u64] to )
    : ~ i j 0
    ~ < j n {
        ( slice_put [u64] to j ( slice_at [u64] kept + * j fields k ) )
        = j + j 1
    }
}

// The four from `k` on: four words of four records at a time.
simd @ __soa_four ( Slice u64 ) kept i fields i k ( Slice u64 ) a ( Slice u64 ) b ( Slice u64 ) c ( Slice u64 ) d → v {
    : i n ( slice_len [u64] a )
    ? | | != ( slice_len [u64] b ) n != ( slice_len [u64] c ) n != ( slice_len [u64] d ) n { ^ } {}
    : ~ i j 0
    ~ <= j - n 4 {
        : i at + * j fields k
        // (Halves of the first record and the third in one register, of the second
        // and the fourth in another: then one step makes two columns.)
        : V128x4 x ( slice_v128x4_u64 kept at fields )
        : V128x4 y ( slice_v128x4_u64 kept + at 2 fields )
        : v256 x02 ( nurl_v256_join128 . x a . x c )
        : v256 x13 ( nurl_v256_join128 . x b . x d )
        : v256 y02 ( nurl_v256_join128 . y a . y c )
        : v256 y13 ( nurl_v256_join128 . y b . y d )
        ( slice_put_v256_u64 a j ( nurl_v256_unpacklo64 x02 x13 ) )
        ( slice_put_v256_u64 b j ( nurl_v256_unpackhi64 x02 x13 ) )
        ( slice_put_v256_u64 c j ( nurl_v256_unpacklo64 y02 y13 ) )
        ( slice_put_v256_u64 d j ( nurl_v256_unpackhi64 y02 y13 ) )
        = j + j 4
    }
    ~ < j n {
        : i at + * j fields k
        ( slice_put [u64] a j ( slice_at [u64] kept at ) )
        ( slice_put [u64] b j ( slice_at [u64] kept + at 1 ) )
        ( slice_put [u64] c j ( slice_at [u64] kept + at 2 ) )
        ( slice_put [u64] d j ( slice_at [u64] kept + at 3 ) )
        = j + j 1
    }
}

// The first `n` records in `kept` to the end of the columns.
@ __soa_settle ( Vec ( Vec u64 ) ) cols ( Slice u64 ) kept ( Vec u64 ) turned i n → v {
    : i fields ( vec_len [( Vec u64 )] cols )
    : ( Slice u64 ) to ( slice_from_vec [u64] turned )
    : ~ i k 0
    ~ <= k - fields 4 {
        ( __soa_four kept fields k ( slice_window [u64] to * 256 k n ) ( slice_window [u64] to * 256 + k 1 n ) ( slice_window [u64] to * 256 + k 2 n ) ( slice_window [u64] to * 256 + k 3 n ) )
        = k + k 4
    }
    ~ < k fields {
        ( __soa_one kept fields k ( slice_window [u64] to * 256 k n ) )
        = k + k 1
    }
    // (Columns that are not long yet get room for four times as many: memory that
    // no one touches, given back by soa_made.)
    : i len ( vec_len [u64] ( vec_at [( Vec u64 )] cols 0 ) )
    ? & > + len n ( vec_cap [u64] ( vec_at [( Vec u64 )] cols 0 ) ) < len 262144 {
        = k 0
        ~ < k fields {
            ( vec_reserve [u64] ( vec_at [( Vec u64 )] cols k ) - * 4 + len n len )
            = k + k 1
        }
    } {}
    = k 0
    ~ < k fields {
        ( vec_extend_range [u64] ( vec_at [( Vec u64 )] cols k ) turned * 256 k n )
        = k + k 1
    }
}

@ soa_add [P] inout ( SoaMaker P ) m P p → v {
    ? == . m n 256 { ( __soa_settle . . m made cols ( slice_from_vec [u64] . m kept ) . m turned 256 ) = . m n 0 } {}
    : i fields & ( mem_field_kinds [P] Soa ) 255
    : ( Slice u64 ) to ( slice_window [u64] ( slice_from_vec [u64] . m kept ) * . m n fields fields )
    : ~ i k 0
    ~ < k fields {
        ( slice_put [u64] to k ( mem_field_bits [P] p k ) )
        = k + k 1
    }
    = . m n + . m n 1
}

@ soa_made [P] sink ( SoaMaker P ) m → ( Soa P ) {
    ( __soa_settle . . m made cols ( slice_from_vec [u64] . m kept ) . m turned . m n )
    : ~ i k 0
    ~ < k ( vec_len [( Vec u64 )] . . m made cols ) {
        ( vec_shrink_to_fit [u64] ( vec_at [( Vec u64 )] . . m made cols k ) )
        = k + k 1
    }
    ^ . m made
}

// ── Columns ──────────────────────────────────────────────────────────

@ __soa_no_column i k s kind → v { ( nurl_panic ( nurl_str_cat4 `Soa: field ` ( nurl_str_int k ) ` is not one of ` kind ) ) }

@ __soa_column [P] ( Soa P ) t i k b float s kind → ( Slice u64 ) {
    : i kinds ( mem_field_kinds [P] Soa )
    ? | >= # u64 k # u64 & kinds 255 != float != 0 & 1 >> kinds + 8 k { ( __soa_no_column k kind ) } {}
    ^ ( slice_from_vec [u64] ( vec_at [( Vec u64 )] . t cols k ) )
}

@ soa_u64 [P] ( Soa P ) t i k → ( Slice u64 ) { ^ ( __soa_column [P] t k F `whole numbers` ) }

@ soa_i [P] ( Soa P ) t i k → ( Slice i ) {
    : ( Slice u64 ) w ( __soa_column [P] t k F `whole numbers` )
    // (The same eight bytes, read as another number: every pattern is one.)
    ^ @ ( Slice i ) { # *i . w data . w len }
}

@ soa_f [P] ( Soa P ) t i k → ( Slice f ) {
    : ( Slice u64 ) w ( __soa_column [P] t k T `floats` )
    ^ @ ( Slice f ) { # *f . w data . w len }
}
