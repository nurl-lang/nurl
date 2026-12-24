// zip_find in archives of every size around the one from which it goes by hash:
// each entry is found where it is, the first of two with one name is the one
// found, and a name that is not there is not found.

$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/ext/zip.nu`

@ name i k → String { : String o ( string_from `dir/entry-` ) ( string_push_int o k ) ^ o }

@ add Zip z s name → v {
    ?? ( zip_add_stored z name ( bytes_from_str name ) ) { T _ → {} F _ → { ( nurl_panic `not added` ) } }
}

// `n` entries, and after them the first one's name again when `twice`.
@ archive i n b twice → ( Vec u ) {
    : Zip z ( zip_new )
    : ~ i k 0
    ~ < k n { ( add z ( string_data ( name k ) ) ) = k + k 1 }
    ? twice { ( add z ( string_data ( name 0 ) ) ) } {}
    ^ ( zip_finish z )
}

@ holds i n b twice → b {
    ^ ?? ( zip_open ( archive n twice ) ) {
        T a → {
            : ~ b ok == ( zip_count a ) + n ? twice 1 0
            : ~ i k 0
            ~ < k n {
                ? != ( zip_find a ( string_data ( name k ) ) ) k { = ok F } {}
                = k + k 1
            }
            ? != ( zip_find a ( string_data ( name + n 1 ) ) ) -1 { = ok F } {}
            ? != ( zip_find a `` ) -1 { = ok F } {}
            ? != ( zip_find a `dir/entry` ) -1 { = ok F } {}
            ok
        }
        F _ → F
    }
}

@ main → i {
    : ~ b ok T
    : ~ i n 0
    ~ < n 140 { ? & ( holds n F ) | == n 0 ( holds n T ) {} { = ok F } = n + n 1 }
    ( nurl_println ? ok `every size from none to 140: ok` `every size from none to 140: FAILED` )
    ( nurl_println ? ( holds 3000 T ) `3000 entries: ok` `3000 entries: FAILED` )
    ^ 0
}
