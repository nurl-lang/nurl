// model3d/files.nu — what every format's reader shares: where a model's other
// files (textures, buffers, materials) come from.
//
// A model names files beside it. It is untrusted input: an `Around` opened on a
// directory gives only files under it, whatever the name says.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`

: Around { ( @ ?( Vec u ) s ) open }

@ around_none → Around { ^ @ Around { \ s name → ?( Vec u ) { ^ @ ?( Vec u ) { F } } } }

// Is `name` a plain relative path: no root, no drive, no `..`?
@ _name_stays_inside s name → b {
    : ( Slice u ) n ( slice_of_str name )
    : i len ( slice_len [u] n )
    ? == len 0 { ^ F } {}
    : ~ i start 0
    : ~ i k 0
    ~ <= k len {
        : i c ? < k len ( slice_byte n k ) 47
        ? | == c 58 & == c 47 == k 0 { ^ F } {}
        ? | == c 47 == c 92 {
            ? & & == - k start 2 == ( slice_byte n start ) 46 == ( slice_byte n + start 1 ) 46 { ^ F } {}
            ? == k 0 { ^ F } {}
            = start + k 1
        } {}
        = k + k 1
    }
    ^ T
}

// Files under `dir`. `\` in a name is `/`: exporters on Windows write it.
@ around_dir s dir → Around {
    : String base ( string_from dir )
    ^ @ Around { \ s name → ?( Vec u ) {
            ? ( _name_stays_inside name ) {} { ^ @ ?( Vec u ) { F } }
            : ~ String p ( string_clone base )
            ? > ( string_len p ) 0 { ( string_push_char p 47 ) } {}
            : ( Slice u ) n ( slice_of_str name )
            : ~ i k 0
            ~ < k ( slice_len [u] n ) { : i c ( slice_byte n k ) ( string_push_char p ? == c 92 47 c ) = k + k 1 }
            ^ ?? ( read_file_bytes ( string_data p ) ) { T b → @ ?( Vec u ) { T b } F _ → @ ?( Vec u ) { F } }
        } }
}

@ around_open Around a s name → ?( Vec u ) {
    : ( @ ?( Vec u ) s ) f . a open
    ^ ( f name )
}

@ model_error s format s why → String {
    : ~ String o ( string_from format )
    ( string_push_str o `: ` )
    ( string_push_str o why )
    ^ o
}
