// An object of thousands of members is built, read back from each format a
// Json is written in, copied, compared and changed: the members stay in the
// order they were set in, a name finds the first member it has, and is all of
// its bytes in every format.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/cbor.nu`
$ `stdlib/ext/msgpack.nu`
$ `stdlib/ext/yaml.nu`

@ check s label b ok → v {
    ( nurl_print label )
    ( nurl_print ? ok `: ok\n` `: FAILED\n` )
}

@ name i k → String { ^ ( string_from ( nurl_str_cat `member-` ( nurl_str_int k ) ) ) }

@ built i n → Json {
    : Json o ( json_obj_new )
    : ~ i k 0
    ~ < k n {
        : String m ( name k )
        : b _set ( json_obj_set o ( string_data m ) ( json_int k ) )
        = k + k 1
    }
    ^ o
}

@ value_of Json o s m → i { ^ ?? ( json_obj_get o m ) { T v → ( json_as_int v ) F _ → -1 } }

// The members of `o` are those of `( built n )`: in order, and by name.
@ holds Json o i n → b {
    : ( Vec String ) names ( json_obj_keys o )
    ? != ( vec_len [String] names ) n { ^ F } {}
    : ~ i k 0
    ~ < k n {
        : String m ( name k )
        ? ! ( string_eq m ( vec_at [String] names k ) ) { ^ F } {}
        ? != ( value_of o ( string_data m ) ) k { ^ F } {}
        = k + k 1
    }
    ^ & ! ( json_obj_has o `member-` ) ! ( json_obj_has o `` )
}

@ through_formats i n → v {
    : Json o ( built n )
    ( check `built` ( holds o n ) )
    : String text ( json_stringify o )
    ?? ( json_parse ( string_data text ) ) { T j → ( check `JSON` & ( holds j n ) ( json_eq j o ) ) F _ → ( check `JSON` F ) }
    : String pretty ( json_pretty o )
    ?? ( json_parse ( string_data pretty ) ) { T j → ( check `JSON, indented` ( holds j n ) ) F _ → ( check `JSON, indented` F ) }
    ?? ( cbor_encode o ) {
        T bytes → ?? ( cbor_decode bytes ) { T j → ( check `CBOR` ( json_eq j o ) ) F _ → ( check `CBOR` F ) }
        F _ → ( check `CBOR` F )
    }
    ?? ( msgpack_encode o ) {
        T bytes → ?? ( msgpack_decode bytes ) { T j → ( check `MessagePack` ( json_eq j o ) ) F _ → ( check `MessagePack` F ) }
        F _ → ( check `MessagePack` F )
    }
    : String yaml ( yaml_stringify o )
    ?? ( yaml_parse ( string_data yaml ) ) { T j → ( check `YAML` ( json_eq j o ) ) F _ → ( check `YAML` F ) }
    : Json copy ( json_clone o )
    : b _set ( json_obj_set copy `member-0` ( json_str_lit `changed` ) )
    : Json was ?? ( json_obj_get copy `member-0` ) { T v → v F _ → ( json_null ) }
    ( check `a copy is its own` & & ( holds o n ) ! ( json_eq copy o ) ( json_is_str was ) )
}

// The first of several members of one name, wherever the others are; one
// that is set again keeps its place.
@ repeated i more → b {
    : String t ( string_from `{"a":1,"b":2,"a":3` )
    : ~ i k 0
    ~ < k more {
        ( string_push_str t `,"` )
        ( string_push_str t ( string_data ( name k ) ) )
        ( string_push_str t `":0` )
        = k + k 1
    }
    ( string_push_str t `,"a":4}` )
    ?? ( json_parse ( string_data t ) ) {
        T o → {
            : b first & == ( value_of o `a` ) 1 == ( value_of o `b` ) 2
            : b _set ( json_obj_set o `a` ( json_int 9 ) )
            : String back ( json_stringify o )
            ^ & & first ( string_starts_with back `{"a":9,"b":2,"a":3` ) ( string_ends_with back `,"a":4}` )
        }
        F _ → { ^ F }
    }
}

// `"a\u0000b"` is not the member "a": listed and written whole, and a set of "a"
// adds one.
@ zero_byte i more → b {
    : String t ( string_from `{"a\\u0000b":7` )
    : ~ i k 0
    ~ < k more {
        ( string_push_str t `,"` )
        ( string_push_str t ( string_data ( name k ) ) )
        ( string_push_str t `":0` )
        = k + k 1
    }
    ( string_push_str t `}` )
    ?? ( json_parse ( string_data t ) ) {
        T o → {
            ? ( json_obj_has o `a` ) { ^ F } {}
            : String listed ( vec_at [String] ( json_obj_keys o ) 0 )
            ? != ( string_len listed ) 3 { ^ F } {}
            : b _set ( json_obj_set o `a` ( json_int 8 ) )
            ? != ( value_of o `a` ) 8 { ^ F } {}
            ^ & == ( vec_len [String] ( json_obj_keys o ) ) + more 2 ( string_starts_with ( json_stringify o ) `{"a\\u0000b":7` )
        }
        F _ → { ^ F }
    }
}

// A text keeps what is behind its zero byte, and so does a name; in every format.
@ zero_byte_tail → b {
    : Json names ( parsed `[{"a":1},{"a\\u0000b":1}]` )
    : Json texts ( parsed `["a","a\\u0000b"]` )
    : b ok & ! ( json_eq ( item names 0 ) ( item names 1 ) ) ! ( json_eq ( item texts 0 ) ( item texts 1 ) )
    // The map {"a\0b": 1} as MessagePack and as CBOR.
    : Json mp ?? ( msgpack_decode ( hex `81a361006201` ) ) { T j → j F _ → @ Json { JNull } }
    : Json cb ?? ( cbor_decode ( hex `a16361006201` ) ) { T j → j F _ → @ Json { JNull } }
    ^ & ok & ( json_eq mp ( item names 1 ) ) ( json_eq cb ( item names 1 ) )
}

@ hex s digits → ( Vec u ) { ^ ?? ( bytes_from_hex digits ) { T v → v F _ → ( vec_new [u] ) } }

@ parsed s text → Json { ^ ?? ( json_parse text ) { T j → j F _ → @ Json { JNull } } }

@ item Json arr i k → Json { ^ ?? arr { JArr v → ( vec_at [Json] v k ) _ → @ Json { JNull } } }

@ main → i {
    ( through_formats 12 )
    ( through_formats 3000 )
    ( check `a name that repeats, few members` ( repeated 3 ) )
    ( check `a name that repeats, many` ( repeated 300 ) )
    ( check `a zero byte in a name, few members` ( zero_byte 3 ) )
    ( check `a zero byte in a name, many` ( zero_byte 300 ) )
    ( check `a zero byte in a text, and in a name of every format` ( zero_byte_tail ) )
    ^ 0
}
