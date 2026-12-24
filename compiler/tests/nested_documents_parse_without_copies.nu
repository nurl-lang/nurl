// nested_documents_parse_without_copies.nu — a value read goes into the value
// around it as it is, whatever the format: each level of nesting costs a
// parser the same number of heap blocks. Copied on the way, a value was made
// anew at every level around it, and the whole parse took the square of the
// depth.

$ `stdlib/core/string.nu`
$ `stdlib/std/bench.nu`
$ `stdlib/ext/cbor.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/msgpack.nu`
$ `stdlib/ext/xml.nu`
$ `stdlib/ext/yaml.nu`

// `head`, `depth` times `open`, `leaf`, `depth` times `close`.
@ nested s head s open s leaf s close i depth → String {
    : String t ( string_from head )
    : ~ i k 0
    ~ < k depth { ( string_push_str t open ) = k + k 1 }
    ( string_push_str t leaf )
    ~ > k 0 { ( string_push_str t close ) = k - k 1 }
    ^ t
}

// The blocks `parse` allocates for the document of `depth` levels.
@ blocks ( @ b String ) parse s head s open s leaf s close i depth → i {
    : String text ( nested head open leaf close depth )
    ? ! ( parse text ) { ( nurl_print `(not parsed) ` ) } {}
    ^ ( bench_result_allocs_per_op ( bench_run `` 4 \ → v { : b _ok ( parse text ) } ) )
}

@ check s name ( @ b String ) parse s head s open s leaf s close → v {
    : i at20 ( blocks parse head open leaf close 20 )
    : i at40 ( blocks parse head open leaf close 40 )
    : i at80 ( blocks parse head open leaf close 80 )
    ( nurl_print name )
    : i level / - at40 at20 20
    ( nurl_println ? & > level 0 == - at80 at40 * 40 level `: ok` `: more for a deeper level` )
}

@ main → i {
    : ( @ b String ) json \ String t → b { ^ ?? ( json_parse ( string_data t ) ) { T _ → T F _ → F } }
    ( check `JSON arrays` json `` `[1,` `2` `]` )
    ( check `JSON objects` json `` `{"a":1,"b":` `2` `}` )
    : ( @ b String ) yaml \ String t → b { ^ ?? ( yaml_parse ( string_data t ) ) { T _ → T F _ → F } }
    ( check `YAML flow lists` yaml `x: ` `[1, ` `2` `]` )
    ( check `YAML flow maps` yaml `x: ` `{a: ` `2` `}` )
    : ( @ b String ) xml \ String t → b { ^ ?? ( xml_parse ( string_data t ) ) { T _ → T F _ → F } }
    ( check `XML` xml `` `<e a="1">` `text` `</e>` )
    ^ 0
}
