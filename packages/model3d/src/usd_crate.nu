// model3d/usd_crate.nu — a USD crate file (usdc), versions 0.4 to 0.10 and what
// later ones leave as it was: its tables, made into a `UsLayer`.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `usd_names.nu`
$ `usd_lz4.nu`
$ `usd_layer.nu`

: UsSection { i at i len }

@ us_is_crate ( Slice u ) b → b {
    ^ & >= ( slice_len [u] b ) 88 ( slice_bytes_eq ( slice_window [u] b 0 8 ) ( slice_of_str `PXR-USDC` ) )
}

@ us_read_crate ( Slice u ) b i file inout UsNames n inout UsState e → UsLayer {
    : ~ UsLayer l ( us_layer file T )
    : i len ( slice_len [u] b )
    : i major ( slice_byte b 8 )
    : i minor ( slice_byte b 9 )
    = . l version minor
    ? | != major 0 | < minor 4 > minor 13 {
        ( us_fail e `a crate file of a version that is not read (0.4 to 0.13 are)` )
        ^ l
    } {}
    : i toc ( slice_u64_le b 16 )
    ? | < toc 0 > toc - len 8 { ( us_fail e `the table of contents lies outside the file` ) ^ l } {}
    : i ns ( slice_u64_le b toc )
    ? | < ns 0 > ns / - - len toc 8 32 { ( us_fail e `the table of contents is cut off` ) ^ l } {}
    : UsSection tokens ( __section b toc ns `TOKENS` e )
    : UsSection strings ( __section b toc ns `STRINGS` e )
    : UsSection fields ( __section b toc ns `FIELDS` e )
    : UsSection sets ( __section b toc ns `FIELDSETS` e )
    : UsSection paths ( __section b toc ns `PATHS` e )
    : UsSection specs ( __section b toc ns `SPECS` e )
    ? ( us_bad e ) { ^ l } {}
    ( __tokens ( slice_window [u] b . tokens at . tokens len ) . l tokens n e )
    ( __strings ( slice_window [u] b . strings at . strings len ) . l strings e )
    ? ( us_bad e ) { ^ l } {}
    ( __paths ( slice_window [u] b . paths at . paths len ) l n e )
    ? ( us_bad e ) { ^ l } {}
    ( __specs b ( slice_window [u] b . fields at . fields len ) ( slice_window [u] b . sets at . sets len ) ( slice_window [u] b . specs at . specs len ) l n e )
    ^ l
}

@ __section ( Slice u ) b i toc i count s name inout UsState e → UsSection {
    : ( Slice u ) want ( slice_of_str name )
    : i nw ( slice_len [u] want )
    : ~ i k 0
    ~ < k count {
        : i at + + toc 8 * 32 k
        ? & ( slice_bytes_eq ( slice_window [u] b at nw ) want ) == 0 ( slice_byte b + at nw ) {
            : i from ( slice_u64_le b + at 16 )
            : i len ( slice_u64_le b + at 24 )
            ? | | < from 0 < len 0 > from - ( slice_len [u] b ) len { ( us_fail e `a table lies outside the file` ) ^ @ UsSection { 0 0 } } {}
            ^ @ UsSection { from len }
        } {}
        = k + k 1
    }
    ( us_fail e `a table is missing` )
    ^ @ UsSection { 0 0 }
}

// A table being read: its bytes and how far.
: UsCursor { ( Slice u ) b i at }

@ __count inout UsCursor c → i {
    ? > + . c at 8 ( slice_len [u] . c b ) { ^ -1 } {}
    : i x ( slice_u64_le . c b . c at )
    = . c at + . c at 8
    ^ x
}

// A stretch that has its length before it; empty where it does not fit.
@ __stretch inout UsCursor c → ( Slice u ) {
    : i n ( __count c )
    : i left - ( slice_len [u] . c b ) . c at
    ? | < n 0 > n left { ^ ( slice_window [u] . c b 0 0 ) } {}
    : i from . c at
    = . c at + from n
    ^ ( slice_window [u] . c b from n )
}

@ __ints inout UsCursor c i n inout UsState e → ( Vec i ) {
    : ( Slice u ) s ( __stretch c )
    ? == n 0 { ^ ( vec_new [i] ) } {}
    ? ( us_may e n 8 ) {} { ^ ( vec_new [i] ) }
    : ( Vec i ) v ( us_unpack_ints s n 4 )
    ? != ( vec_len [i] v ) n { ( us_fail e `a table of numbers is damaged` ) } {}
    ^ v
}

@ __tokens ( Slice u ) b ( Vec i ) into inout UsNames n inout UsState e → v {
    : ~ UsCursor c @ UsCursor { b 0 }
    : i count ( __count c )
    : i size ( __count c )
    : ( Slice u ) packed ( __stretch c )
    ? | | < count 0 > count size ! ( us_may e size 2 ) { ( us_fail e `the table of names is damaged` ) ^ } {}
    ? == count 0 { ^ } {}
    : ( Vec u ) text ( us_unpack packed size )
    ? != ( vec_len [u] text ) size { ( us_fail e `the table of names is damaged` ) ^ } {}
    : ( Slice u ) t ( slice_from_vec [u] text )
    : ~ i at 0
    : ~ i k 0
    ~ < k count {
        ? >= at size { ( us_fail e `there are fewer names than there should be` ) ^ } {}
        : i end ( _slice_index_byte t at size 0 )
        ( vec_push [i] into ( us_name n ( slice_window [u] t at - end at ) ) )
        = at + end 1
        = k + k 1
    }
}

@ __strings ( Slice u ) b ( Vec i ) into inout UsState e → v {
    : ~ UsCursor c @ UsCursor { b 0 }
    : i count ( __count c )
    ? | < count 0 > count / ( slice_len [u] b ) 4 { ( us_fail e `the table of texts is damaged` ) ^ } {}
    : ~ i k 0
    ~ & < k count <= + 12 * 4 k ( slice_len [u] b ) { ( vec_push [i] into ( slice_u32_le b + 8 * 4 k ) ) = k + k 1 }
}

// ── paths ──

: UsStep { i at i parent }

@ __paths ( Slice u ) b inout UsLayer l inout UsNames n inout UsState e → v {
    : ~ UsCursor c @ UsCursor { b 0 }
    : i count ( __count c )
    : i m ( __count c )
    // (every path but those that fit in a few bits takes some: 1020 a byte)
    ? | | | < count 0 < m 0 > m count > count * 1020 ( slice_len [u] b ) { ( us_fail e `the table of paths is damaged` ) ^ } {}
    : ( Vec i ) index ( __ints c m e )
    : ( Vec i ) element ( __ints c m e )
    : ( Vec i ) jump ( __ints c m e )
    ? | ( us_bad e ) ! ( us_may e count 8 ) { ^ } {}
    // bounded: asked for just now
    = . l paths ( vec_zeroed [i] count )
    ? == m 0 { ^ } {}
    // bounded: as many as the numbers that `__ints` asked for
    : ( Vec b ) done ( vec_zeroed [b] m )
    : ( Vec UsStep ) todo ( vec_new [UsStep] )
    ( vec_push [UsStep] todo @ UsStep { 0 0 } )
    : i nt ( vec_len [i] . l tokens )
    : ~ b more T
    ~ more {
        ?? ( vec_pop [UsStep] todo ) {
            F → { = more F }
            T s → {
                : ~ i at . s at
                : ~ i parent . s parent
                : ~ b on T
                ~ on {
                    ? | | < at 0 >= at m ( vec_at [b] done ( __held at m ) ) { ( us_fail e `the table of paths goes in circles` ) ^ } {}
                    ( vec_put [b] done at T )
                    : i j ( vec_at [i] jump at )
                    : i t ( vec_at [i] element at )
                    : i tk ? < t 0 - 0 t t
                    : i name ? < tk nt ( vec_at [i] . l tokens tk ) 0
                    : i path ? == parent 0 US_ROOT ? < t 0 ( us_property n parent name ) ( us_child n parent name )
                    : i x ( vec_at [i] index at )
                    ? | | < x 0 >= x count == path 0 { ( us_fail e `the table of paths is damaged` ) ^ } {}
                    ( vec_put [i] . l paths x path )
                    : b kid | > j 0 == j -1
                    : b sibling >= j 0
                    ? & kid sibling { ( vec_push [UsStep] todo @ UsStep { + at j parent } ) } {}
                    ? kid { = parent path } {}
                    = at + at 1
                    = on | kid sibling
                }
            }
        }
    }
}

@ __held i x i n → i { ^ ? < x 0 0 ? >= x n - n 1 x }

// ── specs ──

@ __specs ( Slice u ) whole ( Slice u ) fb ( Slice u ) sb ( Slice u ) pb inout UsLayer l inout UsNames n inout UsState e → v {
    // fields: a name and a value each
    : ~ UsCursor c @ UsCursor { fb 0 }
    : i nf ( __count c )
    ? | < nf 0 > nf * 1020 ( slice_len [u] fb ) { ( us_fail e `the table of fields is damaged` ) ^ } {}
    : ( Vec i ) names ( __ints c nf e )
    ? | ( us_bad e ) ! ( us_may e nf 8 ) { ^ } {}
    : ( Vec u ) reps ( us_unpack ( __stretch c ) * 8 nf )
    ? & > nf 0 != ( vec_len [u] reps ) * 8 nf { ( us_fail e `the table of fields is damaged` ) ^ } {}
    : ( Slice u ) rb ( slice_from_vec [u] reps )
    // sets of fields, each ended by a -1
    : ~ UsCursor s @ UsCursor { sb 0 }
    : i nx ( __count s )
    ? | < nx 0 > nx * 1020 ( slice_len [u] sb ) { ( us_fail e `the table of field sets is damaged` ) ^ } {}
    : ( Vec i ) sets ( __ints s nx e )
    : ~ UsCursor p @ UsCursor { pb 0 }
    : i np ( __count p )
    ? | < np 0 > np * 1020 ( slice_len [u] pb ) { ( us_fail e `the table of specs is damaged` ) ^ } {}
    : ( Vec i ) sp ( __ints p np e )
    : ( Vec i ) ss ( __ints p np e )
    : ( Vec i ) st ( __ints p np e )
    ? ( us_bad e ) { ^ } {}
    // prims and variants first, then what belongs to them
    : ~ i k 0
    ~ < k np {
        : i type ( vec_at [i] st k )
        : i path ( __path_at l ( vec_at [i] sp k ) )
        ? == path 0 { ( us_fail e `a spec without a path` ) ^ } {}
        ? & | | == type 6 == type 7 == type 10 ! ( us_is_property n path ) {
            : i spec ( us_spec l path )
            ( __fill l -1 spec type sets ( vec_at [i] ss k ) names rb e )
        } {}
        = k + k 1
    }
    = k 0
    ~ < k np {
        : i type ( vec_at [i] st k )
        : i path ( __path_at l ( vec_at [i] sp k ) )
        ? & | == type 1 == type 8 ( us_is_property n path ) {
            : i spec ( us_spec_at l ( us_above n path ) )
            ? >= spec 0 {
                : i prop ( us_add_prop l spec ( us_last n path ) == type 8 0 )
                ( __fill l prop spec type sets ( vec_at [i] ss k ) names rb e )
            } {}
        } {}
        ? ( us_bad e ) { ^ } {}
        = k + k 1
    }
    // the tree: first in the order that each prim tells, then what is left
    : i many ( vec_len [UsSpec] . l specs )
    // bounded: one for each prim that the file writes
    : ( Vec b ) placed ( vec_zeroed [b] many )
    = k 0
    ~ < k many {
        : i order ( us_spec_field l k US_PRIM_CHILDREN )
        ? >= order 0 {
            : ( Vec i ) kids ( __token_list l . ( vec_at [UsField] . l fields order ) rep whole )
            ~ name kids {
                : i kid ( us_spec_at l ( us_child n . ( vec_at [UsSpec] . l specs k ) path name ) )
                ? & > kid 0 ! ( vec_at [b] placed kid ) { ( vec_put [b] placed kid T ) ( us_add_kid l k kid ) } {}
            }
        } {}
        = k + k 1
    }
    = k 1
    ~ < k many {
        : i path . ( vec_at [UsSpec] . l specs k ) path
        : i up ( us_above n path )
        : i parent ( us_spec_at l up )
        ? & ! ( vec_at [b] placed k ) & >= parent 0 != parent k { ( us_add_kid l parent k ) } {}
        = k + k 1
    }
}

// The names of a plain list of tokens in the file `b`.
@ __token_list UsLayer l i rep ( Slice u ) b → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : i at & rep 0xFFFFFFFFFFFF
    : i len ( slice_len [u] b )
    ? | != 41 & >> rep 48 255 > + at 8 len { ^ out } {}
    : i count ( slice_u64_le b at )
    ? | < count 0 > count / - - len at 8 4 { ^ out } {}
    : ~ i k 0
    ~ < k count { ( vec_push [i] out ( us_token l ( slice_u32_le b + + at 8 * 4 k ) ) ) = k + k 1 }
    ^ out
}

@ __path_at UsLayer l i k → i { ^ ? & >= k 0 < k ( vec_len [i] . l paths ) ( vec_at [i] . l paths k ) 0 }

// The fields of a set, put on a property or (prop < 0) on a spec.
@ __fill inout UsLayer l i prop i spec i type ( Vec i ) sets i from ( Vec i ) names ( Slice u ) reps inout UsState e → v {
    : i nx ( vec_len [i] sets )
    : i nf ( vec_len [i] names )
    : ~ i k from
    ? < from 0 { ( us_fail e `a set of fields that is not there` ) ^ } {}
    ? & == prop -1 == type 10 { ( __set_how l spec @ UsHow { UsVariant } ) } {}
    ~ T {
        ? >= k nx { ( us_fail e `a set of fields without an end` ) ^ } {}
        : i f ( vec_at [i] sets k )
        ? == f -1 { ^ } {}
        ? | < f 0 >= f nf { ( us_fail e `a field that is not there` ) ^ } {}
        // (specs may share a set, so a small file may ask for many fields)
        ? ( us_may e 1 32 ) {} { ^ }
        : i t ( vec_at [i] names f )
        : i name ? & >= t 0 < t ( vec_len [i] . l tokens ) ( vec_at [i] . l tokens t ) 0
        : i rep ( slice_u64_le reps * 8 f )
        ? >= prop 0 {
            ? == name US_TYPE_NAME {
                : ~ UsProp p ( vec_at [UsProp] . l props prop )
                = . p type ( us_rep_name l rep )
                ( vec_put [UsProp] . l props prop p )
            } { ( us_add_prop_field l prop name 0 rep ) }
        } {
            ? == name US_SPECIFIER {
                : i h & rep 3
                ? != type 10 { ( __set_how l spec ? == h 0 @ UsHow { UsDef } ? == h 2 @ UsHow { UsClass } @ UsHow { UsOver } ) } {}
            } {
                ? == name US_TYPE_NAME { ( __set_type l spec ( us_rep_name l rep ) ) } { ( us_add_field l spec name 0 rep ) }
            }
        }
        = k + k 1
    }
}

@ __set_how inout UsLayer l i spec UsHow how → v {
    : ~ UsSpec s ( vec_at [UsSpec] . l specs spec )
    = . s how how
    ( vec_put [UsSpec] . l specs spec s )
}

@ __set_type inout UsLayer l i spec i type → v {
    : ~ UsSpec s ( vec_at [UsSpec] . l specs spec )
    = . s type type
    ( vec_put [UsSpec] . l specs spec s )
}

// The name a representation of one token, text or asset stands for, 0 where it
// is something else.
@ us_rep_name UsLayer l i rep → i {
    : i type & >> rep 48 255
    : i x & rep 0xFFFFFFFF
    ? | == 0 & >> rep 62 1 != 0 & >> rep 63 1 { ^ 0 } {}
    ^ ?? type {
        11 | 12 → ( us_token l x )
        10 → ? < x ( vec_len [i] . l strings ) ( us_token l ( vec_at [i] . l strings x ) ) 0
        _ → 0
    }
}

@ us_token UsLayer l i k → i { ^ ? & >= k 0 < k ( vec_len [i] . l tokens ) ( vec_at [i] . l tokens k ) 0 }

@ us_string UsLayer l i k → i { ^ ? & >= k 0 < k ( vec_len [i] . l strings ) ( us_token l ( vec_at [i] . l strings k ) ) 0 }
