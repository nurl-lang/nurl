// A function whose name goes on from a runtime function's with `__` is the
// program's own, as any other: safe code calls it, and a call of it ends no
// view of what it was handed.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ nurl_free__count ( Vec String ) v → i { ^ ( vec_len [String] v ) }

@ nurl_block_free__count ( Vec String ) v → i { ^ + 1 ( vec_len [String] v ) }

@ nurl_memcpy__count ( Vec String ) v → i { ^ + 2 ( vec_len [String] v ) }

@ nurl_realloc__count ( Vec String ) v → i { ^ + 3 ( vec_len [String] v ) }

@ counts ( Vec String ) v → i {
    ^ + + + ( nurl_free__count v ) ( nurl_block_free__count v ) ( nurl_memcpy__count v ) ( nurl_realloc__count v )
}

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `kept` ) )
    ?? ( vec_get [String] v 0 ) {
        T x → {
            ( nurl_println ( nurl_str_int ( nurl_free__count v ) ) )
            ( nurl_println ( nurl_str_int ( nurl_block_free__count v ) ) )
            ( nurl_println ( nurl_str_int ( nurl_memcpy__count v ) ) )
            ( nurl_println ( nurl_str_int ( nurl_realloc__count v ) ) )
            ( nurl_println ( nurl_str_int ( counts v ) ) )
            ( nurl_println ( string_data x ) )
        }
        F _ → {}
    }
    ^ 0
}
