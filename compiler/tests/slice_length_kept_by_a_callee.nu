// A slice's length handed to a function that keeps it is a number: what it
// goes into holds nothing of what the slice views, and the text may end first.
// (Any field of a parameter handed on counted as a pointer into it. The table
// below was taken to view the name each key was copied from, and its use after
// the loop was refused.)
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

: Entry [V] { String key V val }

: Table [V] { ( Vec ( Entry V ) ) entries }

// A String of its own of the `n` bytes at `src`, in one block: the length is
// written into it.
unsafe @ text_of * u src i n → String {
    : s ctl ( nurl_alloc 40 )
    : *u dst # *u + # i ctl 24
    ( nurl_vctl_set ctl 0 # i dst )
    ( nurl_vctl_set ctl 1 n )
    ( nurl_vctl_set ctl 2 16 )
    ( nurl_memcpy dst src n )
    = . dst n # u 0
    ^ @ String { ctl }
}

unsafe @ text_from ( Slice u ) w i n → String { ^ ( text_of ( slice_data [u] w ) n ) }

unsafe @ slot_at [V] ( Vec ( Entry V ) ) v i k → *( Entry V ) {
    ^ # *( Entry V ) + # i ( vec_data [( Entry V )] v ) * k Z ( Entry V )
}

@ table_find [V] ( Table V ) t ( Slice u ) key → i {
    : ~ i k 0
    ~ < k ( vec_len [( Entry V )] . t entries ) {
        ? ( slice_bytes_eq ( string_bytes . ( vec_at [( Entry V )] . t entries k ) key ) key ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ table_set [V] ( Table V ) t s key V val → b { ^ ( table_set_bytes [V] t ( slice_of_str key ) val ) }

unsafe @ table_set_bytes [V] ( Table V ) t ( Slice u ) key V val → b {
    : ( Vec ( Entry V ) ) v . t entries
    : i at ( table_find [V] t key )
    ? >= at 0 {
        : *( Entry V ) e ( slot_at [V] v at )
        = . e val val
        ^ F
    } {}
    ( table_push [V] v @ ( Entry V ) { ( text_from key . key len ) val } )
    ^ T
}

@ table_push [V] ( Vec ( Entry V ) ) v sink ( Entry V ) e → v { ( vec_push [( Entry V )] v e ) }

@ main → i {
    : ( Table i ) t @ ( Table i ) { ( vec_new [( Entry i )] ) }
    : ~ i added 0
    : ~ i k 0
    ~ < k 6 {
        : String name ( string_from `key ` )
        ( string_push_int name % k 4 )
        ? ( table_set [i] t ( string_data name ) k ) { = added + added 1 } {}
        = k + k 1
    }
    ( nurl_println_int added )
    = k 0
    ~ < k ( vec_len [( Entry i )] . t entries ) {
        : ( Entry i ) e ( vec_at [( Entry i )] . t entries k )
        ( nurl_print ( string_data . e key ) ) ( nurl_print `=` ) ( nurl_println_int . e val )
        = k + k 1
    }
    ^ 0
}
