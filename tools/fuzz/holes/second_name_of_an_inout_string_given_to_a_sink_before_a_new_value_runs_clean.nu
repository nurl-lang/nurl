// second_name_of_an_inout_string_given_to_a_sink_before_a_new_value_runs_clean: `: String z a  ( eat z )  = a ( text )`, `a` an `inout` parameter, and the caller gives its binding a new value after.
// Guard for AGORA-1868: a type with a copy was taken for one whose place codegen empties, and `= a …` released what the sink had.
// map: §7.6 | A2 | runs-clean | - | a second name of an `inout` value that has a copy, given to a `sink`: the value is released once
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

@ text → String { ^ ( string_from `a text long enough for the heap` ) }

@ eat sink String x → i { ^ ( string_len x ) }

@ f inout String a → i {
    : String z a
    : i r ( eat z )
    = a ( text )
    ^ r
}

@ share → ( Rc String ) { ^ ( rc_new [String] ( text ) ) }

@ hand_on ( Rc String ) x → i { ^ ( eat_share x ) }

@ eat_share sink ( Rc String ) x → i { ^ ( string_len ( rc_get [String] x ) ) }

@ g b c inout ( Rc String ) a → i {
    : ( Rc String ) z { a }
    : i r ? c ( hand_on z ) 0
    = a ( share )
    ^ r
}

@ main → i {
    : ~ String p ( text )
    ( nurl_println_int ( f p ) )
    = p ( string_from `new` )
    ( nurl_println_int ( string_len p ) )
    : ~ ( Rc String ) q ( share )
    ( nurl_println_int ( g T q ) )
    ( nurl_println_int ( g F q ) )
    ^ 0
}
