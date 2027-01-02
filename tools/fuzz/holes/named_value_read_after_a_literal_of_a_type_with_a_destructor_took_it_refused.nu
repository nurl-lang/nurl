// named_value_read_after_a_literal_of_a_type_with_a_destructor_took_it_refused: a value with no copy is named in a literal that a call reads, whose type has a destructor, and read afterwards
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
    ( nurl_println_int . l n )
    ^ 0
}
