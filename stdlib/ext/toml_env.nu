// stdlib/ext/toml_env.nu — ${NAME} in a TOML document, filled from the
// environment (or any other lookup) before the document is parsed.
//
//   ( toml_expand_env text lookup ) → !String String
//       `lookup name` → ?String: the variable's value, F when it is unset
//       (std: ext/env.nu's env_get). The error names the line.
//
// The forms:
//
//   ${NAME}            the value; an unset variable is an error (an empty
//                      one is the empty string)
//   ${NAME:-default}   `default` when the variable is unset or empty; the
//                      default runs to the first `}`, on the same line
//   $${                a literal `${`
//
// NAME is a letter or `_`, then letters, digits and `_`. Any other `$` is
// left as it is.
//
// Where a reference stands decides how its value is written, so that a
// value can never change the shape of the document:
//
//   in a basic string ("…", """…""")      escaped as TOML escapes: `"` `\`
//                                         and control bytes become \" \\ \n
//                                         \t \r \uXXXX — a value cannot
//                                         end the string or add a key
//   in a literal string ('…', '''…''')    as it is; a value holding `'`
//                                         or a control byte but a tab (in
//                                         '…', a line break too) is an
//                                         error, since such a string has
//                                         no escapes
//   anywhere else                         as it is: a number, a boolean,
//                                         an array (`keepalive = ${KA:-64}`)
//
// Comments are copied untouched: a reference in one is not looked up, so
// a line commented out needs none of its variables.

$ `stdlib/core/string.nu`

@ __te_name_start i c → b { ^ | | & >= c 65 <= c 90 & >= c 97 <= c 122 == c 95 }

@ __te_name_char i c → b { ^ | ( __te_name_start c ) & >= c 48 <= c 57 }

@ __te_at s text i n i k → i {
    ? | < k 0 >= k n { ^ -1 } {}
    ^ & ( nurl_str_at text n k ) 255
}

// The 1-based line of byte `k`.
@ __te_line s text i n i k → i {
    : ~ i line 1
    : ~ i j 0
    ~ & < j k < j n {
        ? == ( __te_at text n j ) 10 { = line + line 1 } {}
        = j + j 1
    }
    ^ line
}

@ __te_err s text i n i k s what String name s rest → !String String {
    : String m ( string_from `line ` )
    ( string_push_int m ( __te_line text n k ) )
    ( string_push_str m `: ` )
    ( string_push_str m what )
    ( string_append m name )
    ( string_push_str m rest )
    ^ @ !String String { F m }
}

@ __te_hex i d → i { ^ ? < d 10 + 48 d + 87 d }

// Write `v` where a reference of `mode` stood: 0 bare, 1 a basic string,
// 2 a literal string, 3 a multi-line literal string. F: the value cannot
// be written there.
@ __te_put String out String v i mode → b {
    : s raw ( string_data v )
    : i n ( string_len v )
    ? == mode 0 { ( string_append out v ) ^ T } {}
    : ~ i k 0
    ~ < k n {
        : i c & ( nurl_str_at raw n k ) 255
        ? == mode 1 {
            ? == c 34 { ( string_push_str out `\\"` ) } {
                ? == c 92 { ( string_push_str out `\\\\` ) } {
                    ? == c 10 { ( string_push_str out `\\n` ) } {
                        ? == c 9 { ( string_push_str out `\\t` ) } {
                            ? == c 13 { ( string_push_str out `\\r` ) } {
                                ? | < c 32 == c 127 {
                                    ( string_push_str out `\\u00` )
                                    ( string_push_char out ( __te_hex >> c 4 ) )
                                    ( string_push_char out ( __te_hex & c 15 ) )
                                } { ( string_push_char out c ) }
                            }
                        }
                    }
                }
            }
        } {
            // a literal string has no escapes: no quote, and no control
            // byte but a tab (a multi-line one keeps its line breaks)
            ? == c 39 { ^ F } {}
            ? | < c 32 == c 127 {
                ? & != c 9 | == mode 2 & != c 10 != c 13 { ^ F } {}
            } {}
            ( string_push_char out c )
        }
        = k + k 1
    }
    ^ T
}

@ toml_expand_env s text ( @ ?String String ) lookup → !String String {
    : i n ( nurl_str_len text )
    : String out ( string_with_cap + n 16 )
    // 0 bare · 1 "…" · 2 '…' · 3 """…""" · 4 '''…''' · 5 a comment
    : ~ i st 0
    : ~ i k 0
    ~ < k n {
        : i c ( __te_at text n k )
        ? == st 5 {
            ( string_push_char out c )
            ? == c 10 { = st 0 } {}
            = k + k 1
            continue
        } {}
        // a backslash escape in a basic string: copied whole
        ? & == c 92 | == st 1 == st 3 {
            ( string_push_char out c )
            ? < + k 1 n { ( string_push_char out ( __te_at text n + k 1 ) ) } {}
            = k + k 2
            continue
        } {}
        ? == c 36 {
            : i c1 ( __te_at text n + k 1 )
            : i c2 ( __te_at text n + k 2 )
            // $${ → ${
            ? & == c1 36 == c2 123 {
                ( string_push_str out `${` )
                = k + k 3
                continue
            } {}
            ? == c1 123 {
                : ~ i j + k 2
                ? ! ( __te_name_start ( __te_at text n j ) ) {
                    ^ ( __te_err text n k `a ${ with no variable name after it` ( string_new ) `` )
                } {}
                ~ ( __te_name_char ( __te_at text n j ) ) { = j + j 1 }
                : String name ( string_new )
                : ~ i q + k 2
                ~ < q j { ( string_push_char name ( __te_at text n q ) ) = q + q 1 }
                : ~ b has_dflt F
                : String dflt ( string_new )
                : i cj ( __te_at text n j )
                ? & == cj 58 == ( __te_at text n + j 1 ) 45 {
                    = has_dflt T
                    = j + j 2
                    ~ & < j n & != ( __te_at text n j ) 125 != ( __te_at text n j ) 10 {
                        ( string_push_char dflt ( __te_at text n j ) )
                        = j + j 1
                    }
                } {}
                ? != ( __te_at text n j ) 125 {
                    ^ ( __te_err text n k `${` name ` is not closed with }` )
                } {}
                : i mode ? == st 0 0 ? | == st 1 == st 3 1 ? == st 2 2 3
                : ?String got ( lookup ( string_clone name ) )
                : ~ b use_dflt F
                ?? got {
                    T v → {
                        ? & has_dflt == ( string_len v ) 0 { = use_dflt T } {
                            ? ! ( __te_put out v mode ) {
                                ^ ( __te_err text n k `the value of ` name ` cannot stand in this literal string (it holds a quote, a line break or a control byte)` )
                            } {}
                        }
                    }
                    F → {
                        ? has_dflt { = use_dflt T } {
                            ^ ( __te_err text n k `${` name `} is not set` )
                        }
                    }
                }
                ? use_dflt {
                    ? ! ( __te_put out dflt mode ) {
                        ^ ( __te_err text n k `the default of ` name ` cannot stand in this literal string (it holds a quote)` )
                    } {}
                } {}
                = k + j 1
                continue
            } {}
            ( string_push_char out c )
            = k + k 1
            continue
        } {}
        // the strings and comments of the document: a triple quote
        // opens or closes a multi-line string, and goes out whole
        : b three & == ( __te_at text n + k 1 ) c == ( __te_at text n + k 2 ) c
        : ~ i take 1
        ? == st 0 {
            ? == c 35 { = st 5 } {}
            ? == c 34 { ? three { = st 3 = take 3 } { = st 1 } } {}
            ? == c 39 { ? three { = st 4 = take 3 } { = st 2 } } {}
        } {
            ? == st 1 { ? | == c 34 == c 10 { = st 0 } {} } {}
            ? == st 2 { ? | == c 39 == c 10 { = st 0 } {} } {}
            // a multi-line string may end with up to two more quotes
            // before its delimiter (`"""x""""` holds x"): the whole run goes
            ? | & & == st 3 == c 34 three & & == st 4 == c 39 three {
                = st 0
                = take 3
                ~ & < take 5 == ( __te_at text n + k take ) c { = take + take 1 }
            } {}
        }
        : ~ i t 0
        ~ < t take { ( string_push_char out ( __te_at text n + k t ) ) = t + t 1 }
        = k + k take
    }
    ^ @ !String String { T out }
}
