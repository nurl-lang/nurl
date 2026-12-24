// AGORA-1569: a text with a zero byte in it is copied and compared whole:
// json_clone cut it there, and json_eq then called the copy another value. The
// name of a member ends there (std/dict.nu), so a YAML mapping that names `a\0b`
// and `a` names one key twice.
$ `stdlib/ext/yaml.nu`

@ yaml s text → v {
    ?? ( yaml_parse text ) { T j → { ( nurl_println ( string_data ( json_stringify j ) ) ) } F e → { ( nurl_println ( yaml_err_name e ) ) } }
}

@ main → i {
    ?? ( json_parse `{"a":["c\\u0000d"]}` ) {
        T x → { : Json y ( json_clone x ) ( nurl_print ( string_data ( json_stringify y ) ) ) ( nurl_println ? ( json_eq x y ) ` equal` ` not equal` ) }
        F _ → {}
    }
    // two texts that differ after a zero byte are not equal
    ?? ( json_parse `["a\\u0000b"]` ) {
        T x → { ?? ( json_parse `["a\\u0000c"]` ) { T y → { ( nurl_println ? ( json_eq x y ) `equal` `not equal` ) } F _ → {} } }
        F _ → {}
    }
    ( yaml `a: "b\\0c"\n` )
    ( yaml `"a\\0b": 1\na: 2\n` )
    ( yaml `{"a\\0b": 1, a: 2}\n` )
    ^ 0
}
