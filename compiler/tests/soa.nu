// std/soa.nu against the same records in a Vec: pushed one by one and through a
// SoaMaker, in numbers around the 256 it turns at once, for records of one field
// to nine; read back whole and by column, replaced, cut short. And what a record
// may not be asked for panics.

$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/soa.nu`

: One { i a }

: Three { f a i b u64 c }

: Four { i a i b f c i d }

: Nine { i a f b i c f d u64 e i f1 f g i h f k }

@ mix i j → i { ^ ^^ * + j 1 6364136223846793005 >> * + j 7 1442695040888963407 11 }

@ half i j → f { ^ / # f & ( mix j ) 0xffffff 2.0 }

@ one i j → One { ^ @ One { ( mix j ) } }

@ three i j → Three { ^ @ Three { ( half j ) - 0 ( mix j ) # u64 ( mix + j 1 ) } }

@ four i j → Four { ^ @ Four { ( mix j ) j ( half j ) - 0 j } }

@ nine i j → Nine { ^ @ Nine { ( mix j ) ( half j ) j ( half + j 1 ) # u64 ( mix + j 2 ) - 0 j ( half + j 3 ) ( mix + j 4 ) ( half + j 5 ) } }

// The bits of every field, as they come out of the record.
@ same [P] P a P b → b {
    : ~ i k 0
    ~ < k & ( mem_field_kinds [P] same ) 255 {
        ? != ( mem_field_bits [P] a k ) ( mem_field_bits [P] b k ) { ^ F } {}
        = k + k 1
    }
    ^ == ( mem_field_bits [P] a k ) 0
}

// How many of the first `n` records are not what `rec` makes, from the record as
// a whole and from the column of `field`.
@ wrong [P] ( Soa P ) t i n ( @ P i ) rec → i {
    : ~ i bad ? == ( soa_len [P] t ) n 0 1
    : ~ i j 0
    ~ < j n {
        ? ( same [P] ( soa_at [P] t j ) ( rec j ) ) {} { = bad + bad 1 }
        = j + j 1
    }
    ^ bad
}

@ check [P] s name ( @ P i ) rec → v {
    : [i sizes [i | 0 1 3 4 5 255 256 257 512 1023 1030]
    : ~ i bad 0
    ~ n sizes {
        : ( Soa P ) t ( soa_new [P] )
        : ~ ( SoaMaker P ) m ( soa_maker [P] )
        : ~ i j 0
        ~ < j n {
            ( soa_push [P] t ( rec j ) )
            ( soa_add [P] m ( rec j ) )
            = j + j 1
        }
        : ( Soa P ) u ( soa_made [P] m )
        = bad + bad + ( wrong [P] t n rec ) ( wrong [P] u n rec )
        ? > n 2 {
            // (…pushed to further, cut short, one replaced)
            ( soa_push [P] u ( rec n ) )
            = bad + bad ( wrong [P] u + n 1 rec )
            ( soa_truncate [P] u - n 1 )
            ( soa_put [P] u 1 ( rec 77 ) )
            ? ( same [P] ( soa_at [P] u 1 ) ( rec 77 ) ) {} { = bad + bad 1 }
            ( soa_put [P] u 1 ( rec 1 ) )
            = bad + bad ( wrong [P] u - n 1 rec )
        } {}
    }
    ( nurl_print name ) ( nurl_print ` ` ) ( nurl_println_int bad )
}

@ panics s what ( @ v ) f → v {
    ( nurl_print what ) ( nurl_print `: ` )
    ?? ( recover f ) {
        T _v → { ( nurl_println `no panic` ) }
        F e → { ( nurl_println ( string_data . e msg ) ) }
    }
}

@ main → i {
    ( check [One] `one` \ i j → One { ^ ( one j ) } )
    ( check [Three] `three` \ i j → Three { ^ ( three j ) } )
    ( check [Four] `four` \ i j → Four { ^ ( four j ) } )
    ( check [Nine] `nine` \ i j → Nine { ^ ( nine j ) } )

    // By column: views, to read and to write.
    : ~ ( SoaMaker Four ) m ( soa_maker [Four] )
    : ~ i j 0
    ~ < j 600 { ( soa_add [Four] m ( four j ) ) = j + j 1 }
    : ( Soa Four ) t ( soa_made [Four] m )
    : ( Slice f ) c ( soa_f [Four] t ( mem_field [Four] c ) )
    : ( Slice i ) d ( soa_i [Four] t ( mem_field [Four] d ) )
    : ~ i bad 0
    = j 0
    ~ < j ( slice_len [f] c ) {
        ? | != ( slice_at [f] c j ) ( half j ) != ( slice_at [i] d j ) - 0 j { = bad + bad 1 } {}
        ( slice_put [i] d j * 2 j )
        = j + j 1
    }
    ( nurl_print_int ( slice_len [i] d ) ) ( nurl_print ` ` ) ( nurl_print_int bad ) ( nurl_print ` ` )
    ( nurl_println_int . ( soa_at [Four] t 599 ) d )
    ( nurl_println_int # i ( slice_at [u64] ( soa_u64 [Four] t 1 ) 42 ) )

    // A field by its number: past the last there is none.
    : Four r ( four 5 )
    ( nurl_print_int # i ( mem_field_bits [Four] r 1 ) ) ( nurl_print ` ` )
    ( nurl_print_int # i ( mem_field_bits [Four] r 4 ) ) ( nurl_print ` ` )
    ( nurl_print_int # i ( mem_field_bits [Four] r -1 ) ) ( nurl_print ` ` )
    ( nurl_print_int . ( mem_with_field_bits [Four] r 3 9 ) d ) ( nurl_print ` ` )
    ( nurl_print_int . ( mem_with_field_bits [Four] r 4 9 ) d ) ( nurl_print ` ` )
    ( nurl_print_int . ( mem_zero_fields [Four] ) d ) ( nurl_print ` ` )
    ( nurl_println_int ( mem_field_kinds [Four] main ) )

    ( panics `at` \ → v { : Four _r ( soa_at [Four] t 600 ) } )
    ( panics `at below` \ → v { : Four _r ( soa_at [Four] t -1 ) } )
    ( panics `put` \ → v { ( soa_put [Four] t 600 ( four 0 ) ) } )
    ( panics `f of i` \ → v { : ( Slice f ) _c ( soa_f [Four] t 0 ) } )
    ( panics `i of f` \ → v { : ( Slice i ) _c ( soa_i [Four] t 2 ) } )
    ( panics `no field` \ → v { : ( Slice i ) _c ( soa_i [Four] t 4 ) } )
    ^ 0
}
