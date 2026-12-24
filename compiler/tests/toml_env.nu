// toml_env: ${NAME} in a TOML document, filled before it is parsed. What
// a value may and may not do where it stands.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/toml.nu`
$ `stdlib/ext/toml_env.nu`

: ~ i g_bad 0

@ env String name → ?String {
    : s nm ( string_data name )
    ? != 0 ( nurl_str_eq nm `HOST` ) { ^ @ ?String { T ( string_from `app.internal` ) } } {}
    ? != 0 ( nurl_str_eq nm `PORT` ) { ^ @ ?String { T ( string_from `8081` ) } } {}
    ? != 0 ( nurl_str_eq nm `EMPTY` ) { ^ @ ?String { T ( string_new ) } } {}
    ? != 0 ( nurl_str_eq nm `QUOTE` ) { ^ @ ?String { T ( string_from `a"b\c` ) } } {}
    ? != 0 ( nurl_str_eq nm `KEY` ) { ^ @ ?String { T ( string_from `x"
y = 1` ) } } {}
    ? != 0 ( nurl_str_eq nm `TICK` ) { ^ @ ?String { T ( string_from `it's` ) } } {}
    ? != 0 ( nurl_str_eq nm `ESC` ) {
        : String v ( string_from `a` )
        ( string_push_char v 27 )
        ( string_push_str v `b` )
        ^ @ ?String { T v }
    } {}
    ^ @ ?String { F # String 0 }
}

@ expect s name s input s want → v {
    : ( @ ?String String ) look \ String n → ?String { ^ ( env n ) }
    ?? ( toml_expand_env input look ) {
        T got → {
            : b same != 0 ( nurl_str_eq ( string_data got ) want )
            ( nurl_print name ) ( nurl_print `: ` ) ( nurl_println ? same `ok` `FAIL` )
            ? ! same { ( nurl_print `  got: ` ) ( nurl_println ( string_data got ) ) = g_bad + g_bad 1 } {}
        }
        F m → {
            ( nurl_print name ) ( nurl_print `: FAIL (` ) ( nurl_print ( string_data m ) ) ( nurl_println `)` )
            = g_bad + g_bad 1
        }
    }
}

@ refuse s name s input → v {
    : ( @ ?String String ) look \ String n → ?String { ^ ( env n ) }
    ?? ( toml_expand_env input look ) {
        T got → {
            ( nurl_print name ) ( nurl_print `: FAIL (accepted: ` ) ( nurl_print ( string_data got ) ) ( nurl_println `)` )
            = g_bad + g_bad 1
        }
        F m → { ( nurl_print name ) ( nurl_print `: refused: ` ) ( nurl_println ( string_data m ) ) }
    }
}

// `value` in a basic string and in a multi-line one: read back, it is the
// value, and the document has the keys it was written with.
@ back s name String value → v {
    : ( @ ?String String ) look \ String n → ?String { ^ @ ?String { T ( string_clone value ) } }
    : ~ b same T
    : ( Vec s ) docs ( vec_new [s] )
    ( vec_push [s] docs `s = "${V}"\nlast = 1\n` )
    ( vec_push [s] docs `s = """${V}"""\nlast = 1\n` )
    : ~ i k 0
    ~ < k 2 {
        ?? ( toml_expand_env ( vec_at [s] docs k ) look ) {
            T doc → {
                // (toml.nu reads no multi-line string; its text is the same
                // as in the one-line form, but for the quotes around it)
                : String one ? == k 0 ( string_clone doc ) ( string_replace doc `"""` `"` )
                ?? ( toml_parse ( string_data one ) ) {
                    T v → {
                        : String got ?? ( toml_get v `s` ) { T x → ?? ( toml_as_str x ) { T t → t F → ( string_new ) } F → ( string_new ) }
                        : i keys ?? v { TTable es → ( vec_len [TomlEntry] es ) _ → 0 }
                        ? | ! ( string_eq got value ) != keys 2 { = same F } {}
                    }
                    F _ → { = same F }
                }
            }
            F _ → { = same F }
        }
        = k + k 1
    }
    ( nurl_print name ) ( nurl_print ` reads back: ` ) ( nurl_println ? same `ok` `FAIL` )
    ? ! same { = g_bad + g_bad 1 } {}
}

@ main → i {
    ( expect `a value in a string` `a = "${HOST}:${PORT}"` `a = "app.internal:8081"` )
    ( expect `a bare number` `n = ${PORT}` `n = 8081` )
    ( expect `a default when unset` `n = ${NOPE:-64}` `n = 64` )
    ( expect `a default when empty` `s = "${EMPTY:-x}"` `s = "x"` )
    ( expect `empty without a default` `s = "${EMPTY}"` `s = ""` )
    ( expect `escaped in a basic string` `s = "${QUOTE}"` `s = "a\\"b\\\\c"` )
    ( expect `a value cannot add a key` `s = "${KEY}"` `s = "x\\"\\ny = 1"` )
    ( expect `$${ is a literal` `s = "$${HOST}"` `s = "${HOST}"` )
    ( expect `a lone $ stays` `s = "costs $5 {x}"` `s = "costs $5 {x}"` )
    ( expect `a comment is not looked up` `# ${NOPE}
a = 1 # ${NOPE} too` `# ${NOPE}
a = 1 # ${NOPE} too` )
    ( expect `a # in a string is no comment` `s = "#${PORT}"` `s = "#8081"` )
    ( expect `an escaped quote keeps the string open` `s = "\"${PORT}"` `s = "\"8081"` )
    ( expect `a literal string, as it is` `s = '${HOST}'` `s = 'app.internal'` )
    ( expect `a multi-line basic string` `s = """
${QUOTE}"""` `s = """
a\\"b\\\\c"""` )
    ( expect `a control byte is escaped` `s = "${ESC}"` `s = "a\u001bb"` )
    ( expect `extra closing quotes end a multi-line string` `a = """x"""" # ${NOPE}` `a = """x"""" # ${NOPE}` )
    ( expect `…a multi-line literal one too` `a = '''x''''' # ${NOPE}` `a = '''x''''' # ${NOPE}` )
    ( refuse `a control byte in a literal string` `s = '${ESC}'` )
    ( refuse `unset, no default` `a = 1
b = "${NOPE}"` )
    ( refuse `a quote in a literal string` `s = '${TICK}'` )
    ( refuse `a line break in a literal string` `s = '${KEY}'` )
    ( refuse `not closed` `s = "${HOST"` )
    ( refuse `no name` `s = "${}"` )
    // and the result parses as the document meant
    : ( @ ?String String ) look \ String n → ?String { ^ ( env n ) }
    ?? ( toml_expand_env `[u]
servers = ["${HOST}:${PORT}"]
keepalive = ${KA:-8}
note = "${KEY}"` look ) {
        T doc → {
            ?? ( toml_parse ( string_data doc ) ) {
                T v → {
                    : TomlValue u ?? ( toml_get v `u` ) { T x → x F _ → @ TomlValue { TTable ( vec_new [TomlEntry] ) } }
                    : b one_key == ( vec_len [TomlEntry] ?? u { TTable es → es _ → ( vec_new [TomlEntry] ) } ) 3
                    ( nurl_print `the document keeps its three keys: ` ) ( nurl_println ? one_key `ok` `FAIL` )
                    ? ! one_key { = g_bad + g_bad 1 } {}
                }
                F _ → { ( nurl_println `the document parses: FAIL` ) = g_bad + g_bad 1 }
            }
        }
        F m → { ( nurl_println ( string_data m ) ) = g_bad + g_bad 1 }
    }
    // what the expander escapes, the parser reads back as it was
    ?? ( toml_expand_env `s = "${ESC}"` look ) {
        T doc → {
            ?? ( toml_parse ( string_data doc ) ) {
                T v → {
                    : String got ?? ( toml_get v `s` ) { T x → ?? ( toml_as_str x ) { T t → t F → ( string_new ) } F → ( string_new ) }
                    : b same & == ( string_len got ) 3 == ( string_get got 1 ) 27
                    ( nurl_print `a control byte reads back as it was: ` ) ( nurl_println ? same `ok` `FAIL` )
                    ? ! same { = g_bad + g_bad 1 } {}
                }
                F e → { ( nurl_print `the escaped document parses: FAIL ` ) ( nurl_println ( toml_err_name e ) ) = g_bad + g_bad 1 }
            }
        }
        F m → { ( nurl_println ( string_data m ) ) = g_bad + g_bad 1 }
    }
    // …whatever is in it, and whatever it ends with (AGORA-1569: a backslash
    // was written as it is, and took the closing quote with it)
    : String ascii ( string_new )
    : ~ i c 1
    ~ < c 128 { ( string_push_char ascii c ) = c + c 1 }
    ( back `every ASCII character` ascii )
    ( back `a backslash at the end` ( string_from `end\\` ) )
    ( back `a value cannot add a key, by a backslash` ( string_from `x\\"\nadded = 1 #` ) )
    ( back `a line break` ( string_from `a\nb\r\nc\td` ) )
    // \u and \U escapes are UTF-8 (TOML 1.0), a surrogate is refused
    ?? ( toml_parse `s = "\u00e4\U0001F600"` ) {
        T v → {
            : String got ?? ( toml_get v `s` ) { T x → ?? ( toml_as_str x ) { T t → t F → ( string_new ) } F → ( string_new ) }
            : b same != 0 ( nurl_str_eq ( string_data got ) `ä😀` )
            ( nurl_print `\u and \U are UTF-8: ` ) ( nurl_println ? same `ok` `FAIL` )
            ? ! same { = g_bad + g_bad 1 } {}
        }
        F e → { ( nurl_print `\u and \U are UTF-8: FAIL ` ) ( nurl_println ( toml_err_name e ) ) = g_bad + g_bad 1 }
    }
    : b sur ?? ( toml_parse `s = "\ud800"` ) { T _ → F F _ → T }
    ( nurl_print `a surrogate is refused: ` ) ( nurl_println ? sur `ok` `FAIL` )
    ? ! sur { = g_bad + g_bad 1 } {}
    ? == g_bad 0 { ( nurl_println `toml_env: all checks passed` ) } { ( nurl_println `toml_env: FAILURES` ) }
    ^ g_bad
}
