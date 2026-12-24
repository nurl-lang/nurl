// AGORA-1569: YAML's plain text and mappings, where yaml.nu went wrong
// against PyYAML (tools/fuzz/libdiff.py).
$ `stdlib/ext/yaml.nu`

@ show s text → v {
    ?? ( yaml_parse text ) {
        T j → { ( nurl_println ( string_data ( json_stringify j ) ) ) }
        F e → { ( nurl_println ( yaml_err_name e ) ) }
    }
}

@ write s json → v {
    ?? ( json_parse json ) {
        T j → {
            : String y ( yaml_stringify j )
            ( nurl_print ( string_data y ) )
            ?? ( yaml_parse ( string_data y ) ) {
                T k → { ( nurl_println ? ( string_eq ( json_stringify j ) ( json_stringify k ) ) `  read back` `  DIFFERS` ) }
                F _ → { ( nurl_println `  REFUSED` ) }
            }
        }
        F _ → { ( nurl_println `bad test` ) }
    }
}

@ main → i {
    // a quote inside plain text is a character like another
    ( show `don't: 1\n` )
    ( show `it's: x\nd: 1\n` )
    ( show `msg: it's fine # note\n` )
    ( show `a: 5' 6" # tall\n` )
    ( show `k: [it's, "b, c", 'd''e']\n` )
    ( show `- - 'a: b'\n  - c # d\n- e: 'f # g'\n` )
    // …after a colon inside plain text too; after a quoted key a token starts
    ( show `[foo:'bar] # note\n` )
    ( show `{"a":'x # y'} # z\n` )
    // nothing after a value is dropped
    ( show `"a":1\n` )
    ( show `a: 'x' y\n` )
    ( show `a: [1, 2] 3\n` )
    ( show `a: [1, 2,]\nb: {c: 1,}\n` )
    ( show `a : 1\n` )
    // escapes
    ( show `a: "\\x41\\u00e9\\U0001F600\\ud83d\\ude00\\e\\_\\0z"\n` )
    ( show `a: "\\q"\n` )
    ( show `a: "\\ud83d"\n` )
    // a key given twice, few keys and many
    ( show `a: 1\nb: 2\na: 3\n` )
    ( show `{a: 1, a: 3}\n` )
    : String many ( string_new )
    : ~ i k 0
    ~ < k 100 { ( string_push_char many 107 ) ( string_push_int many k ) ( string_push_str many `: 1\n` ) = k + k 1 }
    ?? ( yaml_parse ( string_data many ) ) { T j → { ( nurl_println_int ( vec_len [String] ( json_obj_keys j ) ) ) } F e → { ( nurl_println ( yaml_err_name e ) ) } }
    ( string_push_str many `k42: 2\n` )
    ( show ( string_data many ) )
    // what another reader takes for something else than text is quoted
    ( write `["0x1f",".inf","no","On","12:30","2024-01-01","1_000","+1",".5","=","<<","..."]` )
    ( write `["a1","1a b","v1.2","-","x: y","it's","on call"]` )
    ( write `{"\\u0001":"\\u0000x\\u007f","a\\u0002b":1,"a\\u0003c":2}` )
    ^ 0
}
