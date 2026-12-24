// AGORA-1569: a mapping's key with a zero byte in it is not the shorter key:
// json_obj_get, json_obj_has and json_obj_set compare whole keys, whoever read
// the object - JSON, YAML (block and flow) or CBOR - and so does json_eq.
// json_clone copies whole texts.
$ `stdlib/ext/yaml.nu`
$ `stdlib/ext/cbor.nu`
$ `stdlib/std/bytes.nu`

@ look s what Json j → v {
    ( nurl_print what )
    ( nurl_print ? ( json_obj_has j `a` ) ` has a: ` ` has no a: ` )
    ?? ( json_obj_get j `a` ) { T v → { ( nurl_print ( string_data ( json_stringify v ) ) ) } F _ → { ( nurl_print `none` ) } }
    : b _s ( json_obj_set j `a` ( json_num_lit `9` ) )
    ( nurl_print `, ` )
    ( nurl_println ( string_data ( json_stringify j ) ) )
}

@ main → i {
    ?? ( json_parse `{"a\\u0000b":1,"a":2}` ) { T j → { ( look `json` j ) } F _ → { ( nurl_println `json: refused` ) } }
    ?? ( json_parse `{"a\\u0000b":1}` ) { T j → { ( look `json, the long one alone` j ) } F _ → { ( nurl_println `json: refused` ) } }
    ?? ( yaml_parse `"a\\0b": 1\na: 2\n` ) { T j → { ( look `yaml block` j ) } F e → { ( nurl_println ( yaml_err_name e ) ) } }
    ?? ( yaml_parse `{"a\\0b": 1, a: 2}\n` ) { T j → { ( look `yaml flow` j ) } F e → { ( nurl_println ( yaml_err_name e ) ) } }
    ?? ( bytes_from_hex `a26361007801616102` ) {
        T raw → { ?? ( cbor_decode raw ) { T j → { ( look `cbor` j ) } F _ → { ( nurl_println `cbor: refused` ) } } }
        F _ → { ( nurl_println `bad test` ) }
    }
    // a copy is a whole one
    ?? ( json_parse `{"a\\u0000b":["c\\u0000d"]}` ) {
        T x → { : Json y ( json_clone x ) ( nurl_print ( string_data ( json_stringify y ) ) ) ( nurl_println ? ( json_eq x y ) ` equal` ` not equal` ) }
        F _ → {}
    }
    // two texts that differ after a zero byte are not equal
    ?? ( json_parse `["a\\u0000b"]` ) {
        T x → { ?? ( json_parse `["a\\u0000c"]` ) { T y → { ( nurl_println ? ( json_eq x y ) `equal` `not equal` ) } F _ → {} } }
        F _ → {}
    }
    ^ 0
}
