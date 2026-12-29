// A JSON text as one table (stdlib/ext/json_doc.nu) against the tree of
// json_parse_slice: the same texts are taken and refused, with the same error;
// what the accessors say, put together as a tree, is the same tree; and every
// number has the value float_parse_slice gives it. Texts of all shapes, also
// longer than the 8 KiB that are gone over at once, cut off and with bytes
// changed.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/json_doc.nu`

: Tally { i taken i refused i numbers i wrong }

@ next inout u64 state → i {
    = state + * state 6364136223846793005 1442695040888963407
    ^ # i >> state 33
}

@ digits ( Vec u ) out inout u64 state i n → v {
    : ~ i k 0
    ~ < k n { ( vec_push [u] out # u + 48 % ( next state ) 10 ) = k + k 1 }
}

@ number ( Vec u ) out inout u64 state → v {
    : i r ( next state )
    ? == & r 1 0 { ( bytes_extend_str out `-` ) } {}
    ( vec_push [u] out # u + 49 % >> r 1 9 )
    ? < % >> r 5 8 6 {
        ( digits out state % >> r 9 3 )
        ( bytes_extend_str out `.` )
        ( digits out state + 1 % >> r 12 18 )
    } { ( digits out state % >> r 12 21 ) }
    ? == % >> r 20 30 0 { ( bytes_extend_str out `e-7` ) } {}
}

@ run_of ( Vec u ) out i byte i n → v {
    : ~ i k 0
    ~ < k n { ( vec_push [u] out # u byte ) = k + k 1 }
}

@ words ( Vec u ) out inout u64 state → v {
    : i r ( next state )
    ( bytes_extend_str out `"` )
    : ~ i k % r 5
    ~ > k 0 {
        : i w % ( next state ) 9
        ( bytes_extend_str out ? == w 0 `\\n` ? == w 1 `\\"` ? == w 2 `\\\\` ? == w 3 `\\u00e4` ? == w 4 `\\ud834\\udd1e` ? == w 5 `ä€` ? == w 6 `a longer run of plain text, in one piece` ? == w 7 `[{:,}]` `x` )
        = k - k 1
    }
    ( bytes_extend_str out `"` )
}

@ value ( Vec u ) out inout u64 state i depth b wide → v {
    : i r % ( next state ) ? > depth 0 11 6
    ? < r 2 { ( number out state ) } {
        ? < r 5 { ( words out state ) } {
            ? == r 5 {
                : i w % ( next state ) 3
                ( bytes_extend_str out ? == w 0 `true` ? == w 1 `false` `null` )
            } {
                : b object > r 8
                ( bytes_extend_str out ? object `{` `[` )
                : i n % ( next state ) 5
                : ~ i k 0
                ~ < k n {
                    ? > k 0 { ( bytes_extend_str out `,` ) } {}
                    ? wide { ( bytes_extend_str out `\n        ` ) } {}
                    ? object {
                        ( words out state )
                        ( bytes_extend_str out ? wide `: ` `:` )
                    } {}
                    ( value out state - depth 1 wide )
                    = k + k 1
                }
                ? wide { ( bytes_extend_str out `\n` ) } {}
                ( bytes_extend_str out ? object `}` `]` )
            }
        }
    }
}

// Every number under `v`, and every value reached by its place and by its name.
@ look JsonDoc d JsonAt v inout Tally t → v {
    ?? ( json_at_kind v ) {
        JkNum → {
            = . t numbers + . t numbers 1
            : f here ?? ( json_doc_num d v ) { T x → x F _ → -1.0 }
            : f there ?? ( float_parse_slice ( json_doc_raw d v ) ) { T x → x F _ → -1.0 }
            ? != ( f64_to_bits here ) ( f64_to_bits there ) { = . t wrong + . t wrong 1 } {}
        }
        _ → {
            : b object ?? ( json_at_kind v ) { JkObj → T _ → F }
            : ~ JsonAt m ( json_doc_first d v )
            : ~ i k 0
            ~ < k ( json_at_len v ) {
                ( look d m t )
                ? < k 3 {
                    ?? ( json_doc_nth d v k ) { T q → { ? != . q at . m at { = . t wrong + . t wrong 1 } {} } F → = . t wrong + . t wrong 1 }
                } {}
                ? & object < k 3 {
                    : ( Slice u ) name ( json_doc_key d m )
                    ?? ( json_doc_get d v ( string_data ( string_from_slice name 0 ( slice_len [u] name ) ) ) ) {
                        T q → { ? | > . q at . m at ! ( slice_bytes_eq ( json_doc_key d q ) name ) { = . t wrong + . t wrong 1 } {} }
                        F → = . t wrong + . t wrong 1
                    }
                } {}
                = m ( json_doc_next d m )
                = k + k 1
            }
        }
    }
}

@ both ( Slice u ) text inout Tally t → v {
    : String tree ?? ( json_parse_slice text ) {
        T j → { = . t taken + . t taken 1 ( json_stringify j ) }
        F e → { = . t refused + . t refused 1 ( json_format_error e ) }
    }
    : String table ?? ( json_doc text ) {
        T d → {
            ( look d ( json_doc_root d ) t )
            ( json_stringify ( json_doc_json d ( json_doc_root d ) ) )
        }
        F e → ( json_format_error e )
    }
    ? ! ( string_eq tree table ) {
        = . t wrong + . t wrong 1
        ( nurl_println ( string_data tree ) )
        ( nurl_println ( string_data table ) )
    } {}
}

@ told s title inout Tally t → v {
    ( nurl_print title )
    ( nurl_print ` taken ` ) ( nurl_print_int . t taken )
    ( nurl_print ` refused ` ) ( nurl_print_int . t refused )
    ( nurl_print ` numbers ` ) ( nurl_print_int . t numbers )
    ( nurl_print ` wrong ` ) ( nurl_println_int . t wrong )
    = t @ Tally { 0 0 0 0 }
}

@ main → i {
    : ~ Tally t @ Tally { 0 0 0 0 }
    : [s small [s |
    `` ` ` `1` `-0` `0.5` `[]` `{}` `""` ` [ ] ` `[1]` `[1,2]` `{"a":1}` `{"a":[],"b":{}}` `null` `true` `false`
    `[0,-0,0.0,-0.000,10,100000000,99999999,12345678,1e5,1E+2,1e-2,1.5e300]`
    `[1.2345678901234567,2.3456789012345678]` `[12.345678901234567,-123.45678901234567,5]` `[0.1234567890123456,00.234567890123456]`
    `[1.2345678901234567 2.3456789012345678]` `[1.2345678901234567:2.3456789012345678]` `[1.2345678901234567,2.3456789012345678.]`
    `{"k":1.2345678901234567,"l":2.3456789012345678}` `[1.2345678901234567,2.3456789012345678`
    `[01]` `[1.]` `[.5]` `[-]` `[1e]` `[1e+]` `[+1]` `[1.5.2]` `[--1]` `[00]` `[1 2]` `[1x]` `[1-2]` `[0x1]`
    `[nul]` `[nulll]` `[truefalse]` `[True]` `[falsy]` `[true false]`
    `[1,]` `[,1]` `[1,,2]` `[` `]` `[1` `[1}` `{` `}` `{"a"}` `{"a":}` `{"a":1,}` `{,}` `{1:2}` `{"a" 1}` `{"a":1 "b":2}` `{"a":1]` `{"a"::1}`
    `1 2` `[] []` `1,2` `"a" "b"` `"open` `"open\\"` `"\\x"` `"\\u12"` `"\\ud834"` `"tab\there"` `"\\\\"` `"\\\\\\""`
    `{"a":1,"a":2,"b":3}` `{"":0}` `{"a\\n":"b\\n"}` `[[[[[[]]]]]]` `[[[[[[]]]]]`
    ]
    : ~ i k 0
    ~ < k . small length { ( both ( slice_of_str . small k ) t ) = k + k 1 }
    ( told `small:` t )

    // As deep as a text may be, and one deeper; also in the middle of a chunk.
    : ~ i deep 254
    ~ < deep 259 {
        : ( Vec u ) v ( vec_new [u] )
        = k 0
        ~ < k deep { ( vec_push [u] v 91 ) = k + k 1 }
        = k 0
        ~ < k deep { ( vec_push [u] v 93 ) = k + k 1 }
        ( both ( slice_from_vec [u] v ) t )
        = deep + deep 1
    }
    ( told `deep:` t )

    // Texts of all kinds, as they are, cut off, and with a byte changed.
    : ~ u64 state 7
    = k 0
    ~ < k 1500 {
        : ( Vec u ) v ( vec_new [u] )
        ( value v state 4 == & k 1 1 )
        ( both ( slice_from_vec [u] v ) t )
        : i n ( vec_len [u] v )
        ( both ( slice_window [u] ( slice_from_vec [u] v ) 0 % ( next state ) + n 1 ) t )
        : i r ( next state )
        ( vec_put [u] v % r n # u ( slice_byte ( slice_of_str `"\\{}[],: 0-.ex\n` ) % >> r 20 15 ) )
        ( both ( slice_from_vec [u] v ) t )
        = k + k 1
    }
    ( told `made:` t )

    // Long ones: rows of coordinates, records, and text that only a chunk's end
    // cuts, with strings and escapes across it.
    = k 0
    ~ < k 60 {
        : ( Vec u ) v ( vec_new [u] )
        ( bytes_extend_str v `[` )
        : i long + 7000 % ( next state ) 20000
        ~ < ( vec_len [u] v ) long {
            ? > ( vec_len [u] v ) 1 { ( bytes_extend_str v ? == % k 4 0 `,\n    ` `,` ) } {}
            ? < % k 4 2 {
                ( bytes_extend_str v `[` )
                ( number v state )
                ( bytes_extend_str v `,` )
                ( number v state )
                ( bytes_extend_str v `]` )
            } {
                ? == % k 4 2 {
                    ( bytes_extend_str v `{"id":` )
                    ( digits v state 1 )
                    ( bytes_extend_str v `,"name":` )
                    ( words v state )
                    ( bytes_extend_str v `}` )
                } { ( words v state ) ( bytes_extend_str v `,` ) ( value v state 3 F ) }
            }
        }
        ( bytes_extend_str v `]` )
        ( both ( slice_from_vec [u] v ) t )
        ( both ( slice_window [u] ( slice_from_vec [u] v ) 0 - ( vec_len [u] v ) + 1 k ) t )
        = k + k 1
    }
    ( told `long:` t )

    // Lines that begin with a run of one byte, of all lengths around the 64 that
    // are looked at together, white or not, and one that is not somewhere in it.
    = k 0
    ~ < k 150 {
        : ~ i with 0
        ~ < with 8 {
            : i pad ( slice_byte ( slice_of_str ` \t\n\r\x01\x0b!  ` ) with )
            : ( Vec u ) v ( vec_new [u] )
            ( bytes_extend_str v ? == & k 1 0 `{\n` `{\r\n` )
            ( run_of v pad k )
            ( bytes_extend_str v `"a": 1234567890,\n\n` )
            ( run_of v pad k )
            ( bytes_extend_str v `"b" :\t[` )
            ? == with 7 { ( vec_put [u] v + 2 % * k 7 + k 1 # u 11 ) } {}
            ( run_of v 32 % k 5 )
            ( bytes_extend_str v `\n] }\n` )
            ( run_of v pad k )
            ( both ( slice_from_vec [u] v ) t )
            = with + with 1
        }
        = k + k 1
    }
    ( told `lines:` t )

    // Whole numbers of 1 to 20 digits, and one of their bytes another.
    = k 1
    ~ < k 21 {
        : ~ i place -1
        ~ < place k {
            : ~ i with 0
            ~ < with ? < place 0 1 9 {
                : ( Vec u ) v ( vec_new [u] )
                ( bytes_extend_str v `[` )
                ( digits v state k )
                ? == ( slice_byte ( slice_from_vec [u] v ) 1 ) 48 { ( vec_put [u] v 1 # u 55 ) } {}
                ? >= place 0 { ( vec_put [u] v + 1 place # u ( slice_byte ( slice_of_str `/: .e-0@~` ) with ) ) } {}
                ( bytes_extend_str v `]         ` )
                ( both ( slice_from_vec [u] v ) t )
                = with + with 1
            }
            = place + place 1
        }
        = k + k 1
    }
    ( told `whole:` t )

    // What the accessors say of a value of another kind.
    ?? ( json_doc ( slice_of_str `{"n":12,"s":"x\\ty","a":[1,true,null,2.5],"o":{"p":{}}}` ) ) {
        T d → {
            : JsonAt root ( json_doc_root d )
            : ~ JsonAt m ( json_doc_first d root )
            = k 0
            ~ < k ( json_at_len root ) {
                : ( Slice u ) text ( json_doc_str d m )
                ( nurl_print_int ( json_at_len m ) )
                ( nurl_print ` ` ) ( nurl_print_int ( slice_len [u] text ) )
                ( nurl_print ` ` ) ( nurl_print_int ?? ( json_doc_int d m ) { T x → x F _ → -1 } )
                ( nurl_print ` ` ) ( nurl_print_int ( slice_len [u] ( json_doc_raw d m ) ) )
                ( nurl_print ` ` ) ( nurl_print ? ( json_at_bool m ) `T` `F` )
                ( nurl_print ` ` ) ( nurl_println ?? ( json_doc_get d m `p` ) { T _ → `p` F → `-` } )
                = m ( json_doc_next d m )
                = k + k 1
            }
            ( nurl_println ?? ( json_doc_nth d root 4 ) { T _ → `a fifth` F → `no fifth` } )
        }
        F e → ( nurl_println ( string_data ( json_format_error e ) ) )
    }
    ^ 0
}
