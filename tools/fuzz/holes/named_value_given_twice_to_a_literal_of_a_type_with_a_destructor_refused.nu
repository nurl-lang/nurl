// named_value_given_twice_to_a_literal_of_a_type_with_a_destructor_refused: …given to two such literals, one after the other
// The literal released the value, and the name after it
// map: §7.6 | A2 | rejected | - | AGORA-2274: a literal of a type with a destructor owns what it is given, and a name that gave it is moved
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: H { i n String s }

% Drop H { @ drop H h → v {} }

@ mk i n → H { ^ @ H { n ( string_from `a text that is long enough` ) } }

@ see [A] A x → i { ^ 1 }

: U { H h i z }

% Drop U { @ drop U u → v {} }

@ main → i {
    : H l ( mk 5 )
    ( nurl_println_int ( see [U] @ U { l 2 } ) )
    ( nurl_println_int ( see [U] @ U { l 3 } ) )
    ^ 0
}
