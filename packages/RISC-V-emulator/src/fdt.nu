// src/fdt.nu — writing a flattened device tree, version 17.
//
// Nodes and properties are appended in order; `fdt_done` puts the header
// around them.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Fdt { ( Vec u ) tree ( Vec u ) names ( Vec String ) known ( Vec i ) at }

@ fdt_new → Fdt { ^ @ Fdt { ( vec_new [u] ) ( vec_new [u] ) ( vec_new [String] ) ( vec_new [i] ) } }

@ __be32 ( Vec u ) o i x → v {
    ( vec_push [u] o # u & >> x 24 255 )
    ( vec_push [u] o # u & >> x 16 255 )
    ( vec_push [u] o # u & >> x 8 255 )
    ( vec_push [u] o # u & x 255 )
}

// a string with its zero, padded to a multiple of four
@ __text ( Vec u ) o s t → v {
    : ( Slice u ) from ( slice_of_str t )
    : i n ( slice_len [u] from )
    : ~ i k 0
    ~ < k n { ( vec_push [u] o ( slice_at [u] from k ) ) = k + k 1 }
    ( vec_push [u] o # u 0 )
}

@ __pad ( Vec u ) o → v { ~ != & ( vec_len [u] o ) 3 0 { ( vec_push [u] o # u 0 ) } }

@ fdt_begin Fdt f s name → v { ( __be32 . f tree 1 ) ( __text . f tree name ) ( __pad . f tree ) }

@ fdt_end Fdt f → v { ( __be32 . f tree 2 ) }

// the offset of a property's name in the strings, each once
@ __name_at Fdt f s name → i {
    : i n ( vec_len [String] . f known )
    : ~ i k 0
    ~ < k n {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . f known k ) ) name ) { ^ ( vec_at [i] . f at k ) } {}
        = k + k 1
    }
    : i at ( vec_len [u] . f names )
    ( __text . f names name )
    ( vec_push [String] . f known ( string_from name ) )
    ( vec_push [i] . f at at )
    ^ at
}

@ fdt_prop Fdt f s name ( Vec u ) val → v {
    ( __be32 . f tree 3 )
    ( __be32 . f tree ( vec_len [u] val ) )
    ( __be32 . f tree ( __name_at f name ) )
    ( vec_extend [u] . f tree val )
    ( __pad . f tree )
}

@ fdt_flag Fdt f s name → v { ( fdt_prop f name ( vec_new [u] ) ) }

@ fdt_text Fdt f s name s val → v {
    : ( Vec u ) o ( vec_new [u] )
    ( __text o val )
    ( fdt_prop f name o )
}

// numbers, 32 bits each
@ fdt_cell Fdt f s name i x → v {
    : ( Vec u ) o ( vec_new [u] )
    ( __be32 o x )
    ( fdt_prop f name o )
}

@ fdt_four Fdt f s name i a i c i d i e → v {
    : ( Vec u ) o ( vec_new [u] )
    ( __be32 o a ) ( __be32 o c ) ( __be32 o d ) ( __be32 o e )
    ( fdt_prop f name o )
}

// a number of 64 bits
@ fdt_wide Fdt f s name i x → v {
    : ( Vec u ) o ( vec_new [u] )
    ( __be32 o >> x 32 ) ( __be32 o x )
    ( fdt_prop f name o )
}

// a register range: address and size, 64 bits each
@ fdt_reg Fdt f i base i size → v { ( fdt_four f `reg` >> base 32 base >> size 32 size ) }

// The finished tree, for a hart that starts as number 0.
@ fdt_done Fdt f → ( Vec u ) {
    ( __be32 . f tree 9 )
    : i tree ( vec_len [u] . f tree )
    : i names ( vec_len [u] . f names )
    : ( Vec u ) o ( vec_new [u] )
    ( __be32 o 3490578157 )  // d00dfeed
    ( __be32 o + + 56 tree names )
    ( __be32 o 56 )
    ( __be32 o + 56 tree )
    ( __be32 o 40 )  // the list of reserved memory, empty
    ( __be32 o 17 )
    ( __be32 o 16 )
    ( __be32 o 0 )
    ( __be32 o names )
    ( __be32 o tree )
    : ~ i k 0
    ~ < k 4 { ( __be32 o 0 ) = k + k 1 }
    ( vec_extend [u] o . f tree )
    ( vec_extend [u] o . f names )
    ^ o
}
