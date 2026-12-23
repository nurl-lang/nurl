// lend_stored_on_one_path_only: a `: ~` binding that an arm gave a lend read in a block of its own, on one path of the arm only, was taken for a lend on the other as well: given to a `sink`, it was copied there too, and its own value leaked.
// Its flag says which of the two it holds.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: a binding lent on one path of an arm and owned on the other, given to a `sink`
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | Word { None One String Two }

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ eat sink String s → i { ^ ( string_len s ) }

@ size Word w b lent → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( txt ) )
    : ~ String out ( string_from `own` )
    ?? w {
        None → {}
        One a → { = out a }
        Two → { ? T { : String s ( vec_at [String] v 0 ) ? lent { = out s } {} } {} }
    }
    ^ ( eat out )
}

@ main → i {
    ( nurl_println_int ( size @ Word { Two } T ) )
    ( nurl_println_int ( size @ Word { Two } F ) )
    ( nurl_println_int ( size @ Word { None } F ) )
    ^ 0
}
