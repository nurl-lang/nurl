// config_deep_fiber.nu — YAML and TOML nested as deep as their parsers allow
// (YAML_MAX_DEPTH, TOML_MAX_DEPTH) go through the parse, the text and the drop
// on a FIBER's stack, 64 KB on the freestanding target. One level more is
// refused, and so is a hostile run of dashes, brackets or header keys, at once:
// 100 KB of `- ` used to end the process (AGORA-1420).
$ `stdlib/core/string.nu`
$ `stdlib/std/async.nu`
$ `stdlib/ext/yaml.nu`
$ `stdlib/ext/toml.nu`

// `head`, `n` times `open`, `middle`, `n` times `close`.
@ nested s head i n s open s middle s close → String {
    : String o ( string_from head )
    : ~ i k 0
    ~ < k n { ( string_push_str o open ) = k + k 1 }
    ( string_push_str o middle )
    = k 0
    ~ < k n { ( string_push_str o close ) = k + k 1 }
    ^ o
}

// `n` mappings, each the value of the one above, on a line of its own.
@ stairs i n → String {
    : String o ( string_new )
    : ~ i k 0
    ~ < k n {
        : ~ i j 0
        ~ < j k { ( string_push_char o 32 ) = j + j 1 }
        ( string_push_str o ? == k - n 1 `a: 1\n` `a:\n` )
        = k + k 1
    }
    ^ o
}

@ depth_of Json j → i {
    : ~ Json at ( json_clone j )
    : ~ i n 0
    ~ T {
        : ?Json below ?? at { JArr v → ( vec_get [Json] v 0 ) JObj d → ( dict_get [Json] d `a` ) _ → @ ?Json { F ( json_null ) } }
        ?? below { T x → { = n + n 1 = at ( json_clone x ) } F _ → { ^ n } }
    }
    ^ n
}

@ yaml s label String doc i levels → v {
    ( nurl_print label )
    ?? ( yaml_parse ( string_data doc ) ) {
        T j → {
            : String text ( yaml_stringify j )
            : b same ?? ( yaml_parse ( string_data text ) ) { T back → ( json_eq j back ) F _ → F }
            ( nurl_print ? == ( depth_of j ) levels ` parsed` ` parsed WRONG` )
            ( nurl_print ? same `, written and read back\n` `, read back DIFFERENT\n` )
        }
        F e → { ( nurl_print ` ` ) ( nurl_print ( yaml_err_name e ) ) ( nurl_print `\n` ) }
    }
}

@ toml s label String doc → v {
    ( nurl_print label )
    ?? ( toml_parse ( string_data doc ) ) {
        T v → {
            : String text ( toml_stringify v )
            // (Read back, and written the same again.)
            : b same ?? ( toml_parse ( string_data text ) ) { T back → ( string_eq text ( toml_stringify back ) ) F _ → F }
            ( nurl_print ? same ` parsed, written and read back\n` ` parsed, read back DIFFERENT\n` )
        }
        F e → { ( nurl_print ` ` ) ( nurl_print ( toml_err_name e ) ) ( nurl_print `\n` ) }
    }
}

@ all → v {
    : i y YAML_MAX_DEPTH
    ( yaml `dashes` ( nested `` y `- ` `x` `` ) y )
    ( yaml `mappings` ( stairs y ) y )
    ( yaml `brackets` ( nested `` y `[` `x` `]` ) y )
    ( yaml `braces` ( nested `` y `{a: ` `x` `}` ) y )
    ( yaml `brackets in dashes` ( nested `- - ` - y 2 `[` `x` `]` ) y )
    ( yaml `dashes, one more` ( nested `` + y 1 `- ` `x` `` ) 0 )
    ( yaml `mappings, one more` ( stairs + y 1 ) 0 )
    ( yaml `brackets, one more` ( nested `` + y 1 `[` `x` `]` ) 0 )
    ( yaml `brackets in dashes, one more` ( nested `- - ` - y 1 `[` `x` `]` ) 0 )
    ( yaml `50,000 dashes` ( nested `` 50000 `- ` `x` `` ) 0 )
    ( yaml `100,000 brackets` ( nested `` 100000 `[` `` `` ) 0 )
    : i t TOML_MAX_DEPTH
    ( toml `arrays` ( nested `x = ` t `[` `1` `]` ) )
    ( toml `tables` ( nested `x = ` t `{a = ` `1` `}` ) )
    ( toml `header keys` ( nested `[a` - t 1 `.a` `]\nx = 1\n` `` ) )
    ( toml `arrays under a header` ( nested `[a]\nx = ` - t 1 `[` `1` `]` ) )
    ( toml `arrays under a table of an array` ( nested `[[a.b]]\nx = ` - t 3 `[` `1` `]` ) )
    ( toml `arrays, one more` ( nested `x = ` + t 1 `[` `1` `]` ) )
    ( toml `tables, one more` ( nested `x = ` + t 1 `{a = ` `1` `}` ) )
    ( toml `header keys, one more` ( nested `[a` t `.a` `]\nx = 1\n` `` ) )
    ( toml `arrays under a header, one more` ( nested `[a]\nx = ` t `[` `1` `]` ) )
    ( toml `arrays under a table of an array, one more` ( nested `[[a.b]]\nx = ` - t 2 `[` `1` `]` ) )
    ( toml `100,000 arrays` ( nested `x = ` 100000 `[` `` `` ) )
    ( toml `100,000 header keys` ( nested `[a` 100000 `.a` `]` `` ) )
}

@ main → i {
    ( runtime_init 1 )
    ( spawn_owned \ → v { ( all ) } )
    ( runtime_run )
    ^ 0
}
