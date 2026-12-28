// slice_element_at_an_index_called_len_kept_past_its_text: `. names len` of a `[ s` is the element at the index `len` holds, a view of a text, and not the slice's length. Handed to a function that keeps it, it makes the parameter it was read out of one that escapes: `k` holds views of `name`, which ends in the loop, and is read after it.
// Before the review of github#3996 the walk took the element for a number and left the record out; the ownership engine still refused it.
// map: §2.7 | A2 | rejected | - | an index named as a slice's field is an index
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

: Keep { ( Vec s ) v }

@ put Keep k s x → v { ( vec_push [s] . k v x ) }

@ add Keep k [s names i len → v { ( put k . names len ) }

@ main → i {
    : Keep k @ Keep { ( vec_new [s] ) }
    : ~ i n 0
    ~ < n 2 {
        : String name ( string_from `a name long enough` )
        ( string_push_int name n )
        : [s one [s | ( string_data name ) ( string_data name )]
        ( add k one 1 )
        = n + n 1
    }
    ( nurl_println ( vec_at [s] . k v 0 ) )
    ^ 0
}
