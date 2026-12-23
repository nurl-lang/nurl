// cursor_given_its_own_value_leaves_its_owner_alone: what a cursor hands on once
// it was given a value of its own is that value: the owner it was bound to goes on
// owning its own, and so does the owner of what a call did not lend.
// map: §7.6 | A2 | runs-clean | - | AGORA-1521: the owner's flag was cleared with the cursor's, and its value leaked

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ text → String { ^ ( string_from `a text long enough for the heap` ) }

@ pick String p b c → String { ^ ? c ( text ) p }

@ pushed b c → i {
    : String o ( text )
    : ( Vec String ) v ( vec_new [String] )
    : ~ String a o
    ? c { = a ( text ) } {}
    ( vec_push [String] v a )
    ^ ( string_len ( vec_at [String] v 0 ) )
}

@ given_on b c → i {
    : ~ String x ( text )
    {
        : String o ( text )
        : String b ( pick o c )
        = x b
    }
    {
        : String o ( text )
        : ~ String b o
        ? c { = b ( text ) } {}
        = x b
    }
    ^ ( string_len x )
}

@ main → i {
    ( nurl_println_int + + ( pushed T ) ( pushed F ) + ( given_on T ) ( given_on F ) )
    ^ 0
}
