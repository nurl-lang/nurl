// result_with_two_destructors_moved_out_of_its_struct: a result whose value and error both
// have a destructor and no copy leaves nothing behind that drops nothing: its
// struct cannot give it to a `sink` and go on.
// map: §2.2 | A3 | rejected | - | a field with no empty value stays in the struct that drops it
$ `stdlib/core/string.nu`

: Conn { String s i n }
: Fault { String s i n }

% Drop Conn { @ drop Conn r → v { ( nurl_println_int . r n ) } }

% Drop Fault { @ drop Fault r → v { ( nurl_println_int . r n ) } }

: Held { ! Conn Fault f i k }

@ eat sink ! Conn Fault x → i { ^ 1 }

@ main → i {
    : ~ Held h @ Held { @ !Conn Fault { T @ Conn { ( string_from `a text of its own` ) 5 } } 1 }
    ^ ( eat . h f )
}
