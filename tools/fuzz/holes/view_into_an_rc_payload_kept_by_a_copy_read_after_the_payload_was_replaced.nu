// view_into_an_rc_payload_kept_by_a_copy_read_after_the_payload_was_replaced: AGORA-869 — a struct holding an Rc and a view into its payload, copied whole into a literal; the payload replaced through the source's handle (rc_set), then the copy's view read (ASan heap-use-after-free)
// map: §6.5 | A2 | rejected | - | AGORA-869: a view into an Rc payload kept by a copy of its holder, read after the payload was replaced through the other handle (UAF)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: Tk { ( Vec String ) arena }
: H { ( Rc Tk ) a }
: W { H h s v }
: M { W w }

@ mk → !M String {
    : Tk t @ Tk { ( vec_new [String] ) }
    ( vec_push [String] . t arena ( string_from `the first key, long enough for the heap` ) )
    : H h @ H { ( rc_new [Tk] t ) }
    : s v ( string_data ( vec_at [String] . ( rc_get [Tk] . h a ) arena 0 ) )
    ^ @ !M String { T @ M { @ W { h v } } }
}

@ main → i {
    ?? ( mk ) {
        T m → {
            : ?W keep @ ?W { T . m w }
            ( rc_set [Tk] . . . m w h a @ Tk { ( vec_new [String] ) } )
            ?? keep { T k → { ( nurl_println . k v ) } F → {} }
        }
        F e → { ^ 1 }
    }
    ^ 0
}
