// jsonin.nu — JSON text as this package reads it.
//
// A member's name becomes the name of a column, a header, a setting: a C
// string, which ends at its first zero byte. stdlib's json_obj_get compares
// whole names, so a member `a\u0000b` that json_obj_keys lists would not be
// found by the name the list gives. an_json_parse cuts each name there, at
// every depth. Every member stays, in its place; of several with one name
// the first is found, as in any object.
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
        T j → {
            : JsonWriter w ( json_writer )
            : ( Vec u ) out ( vec_new [u] )
            ( __write_plain w out j )
            ( json_parse_bytes out )
        }
        F e → @ !Json JsonError { F e }
    }
}

// Writes `j` with each name up to its first zero byte (the name that
// json_obj_each hands over is a C string).
@ __write_plain JsonWriter w ( Vec u ) out Json j → v {
    ? ( json_is_obj j ) {
        ( jw_obj w out )
        ( json_obj_each j \ s name Json v → v { ( jw_key w out name ) ( __write_plain w out v ) } )
        ( jw_end w out )
        ^
    } {}
    ? ( json_is_arr j ) {
        ( jw_arr w out )
        ( json_arr_each j \ Json v → v { ( __write_plain w out v ) } )
        ( jw_end w out )
        ^
    } {}
    ( jw_json w out j )
}
