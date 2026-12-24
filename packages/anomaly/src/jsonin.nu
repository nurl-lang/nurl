// jsonin.nu — JSON text as this package reads it.
//
// A member's name becomes the name of a column, a header, a setting: a C
// string, which ends at its first zero byte. stdlib's json_obj_get compares
// whole names, so a member `a\u0000b` that json_obj_keys lists would not be
// found by the name the list gives. Where some name has a zero byte in it,
// an_json_parse cuts the names there, at every depth, and of the members with
// one name after that the first stays. Any other text is what json_parse
// makes of it.
//
//   ( an_json_parse text )   → !Json JsonError    json_parse, with such names

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/json.nu`

@ an_json_parse s text → !Json JsonError {
    : !Json JsonError r ( json_parse text )
    // (Only this escape makes a zero byte: a bare one is no JSON.)
    ? < ( nurl_str_find text `\\u0000` ) 0 { ^ r } {}
    ^ ?? r {
        T j → @ !Json JsonError { T ? ( __zero_named j ) ( __plain_names j ) j }
        F e → @ !Json JsonError { F e }
    }
}

// Does a member anywhere in `j` have a name with a zero byte in it?
@ __zero_named Json j → b {
    : ~ b found F
    ? ( json_is_obj j ) {
        : ( Vec String ) names ( json_obj_keys j )
        ~ n names { ? != ( string_len n ) ( nurl_str_len ( string_data n ) ) { = found T } {} }
        ( json_obj_each j \ s _name Json v → v { ? ( __zero_named v ) { = found T } {} } )
    } {}
    ? ( json_is_arr j ) { ( json_arr_each j \ Json v → v { ? ( __zero_named v ) { = found T } {} } ) } {}
    ^ found
}

@ __plain_names Json j → Json {
    ? ( json_is_obj j ) {
        : Json out ( json_obj_new )
        ( json_obj_each j \ s name Json v → v {
            ? ! ( json_obj_has out name ) { ( json_obj_set out name ( __plain_names v ) ) } {}
        } )
        ^ out
    } {}
    ? ( json_is_arr j ) {
        : Json out ( json_arr_new )
        ( json_arr_each j \ Json v → v { ( json_arr_push out ( __plain_names v ) ) } )
        ^ out
    } {}
    ^ ( json_clone j )
}
