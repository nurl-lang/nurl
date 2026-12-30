// lex.nu — Lua source text into tokens.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/utf8.nu`
$ `value.nu`
$ `number.nu`

: | Tok {
    TEof TName TStr TInt TFlt
    KAnd KBreak KDo KElse KElseif KEnd KFalse KFor KFunction KGoto KIf KIn KLocal
    KNil KNot KOr KRepeat KReturn KThen KTrue KUntil KWhile
    TPlus TMinus TStar TSlash TDSlash TPercent TCaret THash TAmp TTilde TPipe
    TShl TShr TEq TNe TLe TGe TLt TGt TAssign TLParen TRParen TLBrace TRBrace
    TLBracket TRBracket TDColon TSemi TColon TComma TDot TConcat TEllipsis
}

: Lexer {
    // The whole chunk.
    String src
    i pos
    i line
    // What messages call the chunk.
    String name
    // The current token: its kind, the line it is on, its place in the
    // source, and its value when it is a name, a string or a number.
    Tok tok
    i tline
    // The line of the token before it.
    i last
    i from
    i to
    String text
    i ival
    f fval
}

@ lexer_new sink String src sink String name → Lexer {
    ^ @ Lexer { src 0 1 name @ Tok { TEof } 1 1 0 0 ( string_new ) 0 0.0 }
}

@ lex_error Lexer x i line s msg s near → String {
    : String o ( string_clone . x name )
    ( string_push_char o 58 )
    ( string_push_int o line )
    ( string_push_str o `: ` )
    ( string_push_str o msg )
    ? != 0 ( nurl_str_len near ) {
        ( string_push_str o ` near ` )
        ( string_push_str o near )
    } {}
    ^ o
}

// The text of the source from `from` up to `to`, as messages quote it.
@ __quoted Lexer x i from i to → String {
    : String o ( string_from `'` )
    : i n - ( string_len . x src ) from
    ( string_push_window o ( string_bytes . x src ) from ? < - to from n - to from n )
    ( string_push_char o 39 )
    ^ o
}

@ __lex_fail Lexer x i line s msg i from i to → !v String {
    : String near ( __quoted x from to )
    ^ @ !v String { F ( lex_error x line msg ( string_data near ) ) }
}

// The current token as messages name it.
@ tok_near Lexer x → String {
    ?? . x tok {
        TEof → { ^ ( string_from `<eof>` ) }
        _ → { ^ ( __quoted x . x from . x to ) }
    }
}

@ __peek Lexer x i ahead → i { ^ ( slice_byte ( string_bytes . x src ) + . x pos ahead ) }

@ __is_name_char i c → b { ^ | ( ch_alpha c ) | ( ch_digit c ) == c 95 }

// The keyword these bytes are, or a name.
@ __keyword ( Slice u ) w → Tok {
    : i n ( slice_len [u] w )
    ? | < n 2 > n 8 { ^ @ Tok { TName } } {}
    ?? # i ( slice_at [u] w 0 ) {
        97 → {
            ? ( slice_bytes_eq w ( slice_of_str `and` ) ) { ^ @ Tok { KAnd } } {}
        }
        98 → {
            ? ( slice_bytes_eq w ( slice_of_str `break` ) ) { ^ @ Tok { KBreak } } {}
        }
        100 → {
            ? ( slice_bytes_eq w ( slice_of_str `do` ) ) { ^ @ Tok { KDo } } {}
        }
        101 → {
            ? ( slice_bytes_eq w ( slice_of_str `else` ) ) { ^ @ Tok { KElse } } {}
            ? ( slice_bytes_eq w ( slice_of_str `elseif` ) ) { ^ @ Tok { KElseif } } {}
            ? ( slice_bytes_eq w ( slice_of_str `end` ) ) { ^ @ Tok { KEnd } } {}
        }
        102 → {
            ? ( slice_bytes_eq w ( slice_of_str `false` ) ) { ^ @ Tok { KFalse } } {}
            ? ( slice_bytes_eq w ( slice_of_str `for` ) ) { ^ @ Tok { KFor } } {}
            ? ( slice_bytes_eq w ( slice_of_str `function` ) ) { ^ @ Tok { KFunction } } {}
        }
        103 → {
            ? ( slice_bytes_eq w ( slice_of_str `goto` ) ) { ^ @ Tok { KGoto } } {}
        }
        105 → {
            ? ( slice_bytes_eq w ( slice_of_str `if` ) ) { ^ @ Tok { KIf } } {}
            ? ( slice_bytes_eq w ( slice_of_str `in` ) ) { ^ @ Tok { KIn } } {}
        }
        108 → {
            ? ( slice_bytes_eq w ( slice_of_str `local` ) ) { ^ @ Tok { KLocal } } {}
        }
        110 → {
            ? ( slice_bytes_eq w ( slice_of_str `nil` ) ) { ^ @ Tok { KNil } } {}
            ? ( slice_bytes_eq w ( slice_of_str `not` ) ) { ^ @ Tok { KNot } } {}
        }
        111 → {
            ? ( slice_bytes_eq w ( slice_of_str `or` ) ) { ^ @ Tok { KOr } } {}
        }
        114 → {
            ? ( slice_bytes_eq w ( slice_of_str `repeat` ) ) { ^ @ Tok { KRepeat } } {}
            ? ( slice_bytes_eq w ( slice_of_str `return` ) ) { ^ @ Tok { KReturn } } {}
        }
        116 → {
            ? ( slice_bytes_eq w ( slice_of_str `then` ) ) { ^ @ Tok { KThen } } {}
            ? ( slice_bytes_eq w ( slice_of_str `true` ) ) { ^ @ Tok { KTrue } } {}
        }
        117 → {
            ? ( slice_bytes_eq w ( slice_of_str `until` ) ) { ^ @ Tok { KUntil } } {}
        }
        119 → {
            ? ( slice_bytes_eq w ( slice_of_str `while` ) ) { ^ @ Tok { KWhile } } {}
        }
        _ → {}
    }
    ^ @ Tok { TName }
}

@ __newline inout Lexer x → v {
    : i c ( __peek x 0 )
    = . x pos + . x pos 1
    : i d ( __peek x 0 )
    ? & | == d 10 == d 13 != c d { = . x pos + . x pos 1 } {}
    = . x line + . x line 1
}

// The level of a long bracket that opens or closes at the position (`[[`
// is 0, `[=[` 1), -1 when it is no bracket; -2 for `[=` without the
// second one.
@ __long_level Lexer x i c → i {
    : ~ i k 1
    ~ == ( __peek x k ) 61 { = k + k 1 }
    ? == ( __peek x k ) c { ^ - k 1 } {}
    ^ ? > k 1 -2 -1
}

// The body of a long bracket; the text goes to `. x text` when `keep`.
@ __long_text inout Lexer x i level b keep → !v String {
    : i start . x line
    = . x pos + . x pos + level 2
    ? | == ( __peek x 0 ) 10 == ( __peek x 0 ) 13 { ( __newline x ) } {}
    : String o ( string_new )
    : i n ( string_len . x src )
    ~ T {
        ? >= . x pos n {
            : String m ( string_from ? keep `unfinished long string (starting at line ` `unfinished long comment (starting at line ` )
            ( string_push_int m start )
            ( string_push_char m 41 )
            ^ @ !v String { F ( lex_error x . x line ( string_data m ) `<eof>` ) }
        } {}
        : i c ( __peek x 0 )
        ? & == c 93 == ( __long_level x 93 ) level {
            = . x pos + . x pos + level 2
            break
        } {}
        ? | == c 10 == c 13 {
            ( __newline x )
            ? keep { ( string_push_char o 10 ) } {}
        } {
            ? keep { ( string_push_char o c ) } {}
            = . x pos + . x pos 1
        }
    }
    = . x text o
    ^ @ !v String { T 0 }
}

@ __esc_fail Lexer x s msg i upto → !v String {
    : i n ( string_len . x src )
    ^ ( __lex_fail x . x line msg . x from ? < upto n upto n )
}

@ __short_text inout Lexer x i quote → !v String {
    : String o ( string_new )
    : i n ( string_len . x src )
    = . x pos + . x pos 1
    ~ T {
        ? >= . x pos n { ^ @ !v String { F ( lex_error x . x line `unfinished string` `<eof>` ) } } {}
        : i c ( __peek x 0 )
        ? == c quote { = . x pos + . x pos 1 break } {}
        ? | == c 10 == c 13 { ^ ( __lex_fail x . x line `unfinished string` . x from . x pos ) } {}
        ? != c 92 {
            ( string_push_char o c )
            = . x pos + . x pos 1
            continue
        } {}
        : i e ( __peek x 1 )
        : i at . x pos
        = . x pos + . x pos 2
        : i simple ( __simple_escape e )
        ? >= simple 0 { ( string_push_char o simple ) continue } {}
        ? | == e 10 == e 13 {
            = . x pos + at 1
            ( __newline x )
            ( string_push_char o 10 )
            continue
        } {}
        ? == e 122 {
            // \z: the white space that follows is not there.
            ~ & < . x pos n ( ch_space ( __peek x 0 ) ) {
                ? | == ( __peek x 0 ) 10 == ( __peek x 0 ) 13 { ( __newline x ) } { = . x pos + . x pos 1 }
            }
            continue
        } {}
        ? == e 120 {
            : i h1 ( hex_val ( __peek x 0 ) )
            ? < h1 0 { ^ ( __esc_fail x `hexadecimal digit expected` + . x pos 1 ) } {}
            : i h2 ( hex_val ( __peek x 1 ) )
            ? < h2 0 { ^ ( __esc_fail x `hexadecimal digit expected` + . x pos 2 ) } {}
            ( string_push_char o + * 16 h1 h2 )
            = . x pos + . x pos 2
            continue
        } {}
        ? ( ch_digit e ) {
            : ~ i v - e 48
            : ~ i k 1
            ~ & < k 3 ( ch_digit ( __peek x 0 ) ) {
                = v + * 10 v - ( __peek x 0 ) 48
                = . x pos + . x pos 1
                = k + k 1
            }
            ? > v 255 { ^ ( __esc_fail x `decimal escape too large` + . x pos 1 ) } {}
            ( string_push_char o v )
            continue
        } {}
        ? == e 117 {
            ? != ( __peek x 0 ) 123 { ^ ( __esc_fail x `missing '{' in \\u{xxxx}` + . x pos 1 ) } {}
            = . x pos + . x pos 1
            ? < ( hex_val ( __peek x 0 ) ) 0 { ^ ( __esc_fail x `hexadecimal digit expected` + . x pos 1 ) } {}
            : ~ i v 0
            ~ >= ( hex_val ( __peek x 0 ) ) 0 {
                = v + * 16 v ( hex_val ( __peek x 0 ) )
                ? > v 0x7FFFFFFF { ^ ( __esc_fail x `UTF-8 value too large` + . x pos 1 ) } {}
                = . x pos + . x pos 1
            }
            ? != ( __peek x 0 ) 125 { ^ ( __esc_fail x `missing '}' in \\u{xxxx}` + . x pos 1 ) } {}
            = . x pos + . x pos 1
            ( push_utf8 o v )
            continue
        } {}
        ? >= + at 1 n { ^ @ !v String { F ( lex_error x . x line `unfinished string` `<eof>` ) } } {}
        ^ ( __esc_fail x `invalid escape sequence` + at 2 )
    }
    = . x text o
    ^ @ !v String { T 0 }
}

@ __simple_escape i e → i {
    ? == e 110 { ^ 10 } {}
    ? == e 116 { ^ 9 } {}
    ? == e 114 { ^ 13 } {}
    ? == e 92 { ^ 92 } {}
    ? == e 34 { ^ 34 } {}
    ? == e 39 { ^ 39 } {}
    ? == e 97 { ^ 7 } {}
    ? == e 98 { ^ 8 } {}
    ? == e 102 { ^ 12 } {}
    ? == e 118 { ^ 11 } {}
    ^ -1
}

// A code point up to 2^31 in UTF-8's original form, one to six bytes.
@ push_utf8 String o i cp → v {
    ? < cp 0x80 { ( string_push_char o cp ) ^ } {}
    : ~ i more 1
    : ~ i top 0x800
    ~ & < more 5 >= cp top { = more + more 1 = top ? == more 5 0x80000000 * top 32 }
    // `more` bytes after the first, whose high bits say how many.
    ( string_push_char o & 255 | >> 0xFF00 + more 1 >> cp * 6 more )
    : ~ i k - more 1
    ~ >= k 0 {
        ( string_push_char o | 0x80 & 63 >> cp * 6 k )
        = k - k 1
    }
}

@ __number inout Lexer x → !v String {
    : i from . x pos
    : ~ b hex F
    ? & == ( __peek x 0 ) 48 == | ( __peek x 1 ) 32 120 { = hex T = . x pos + . x pos 2 } {}
    ~ T {
        : i c ( __peek x 0 )
        : i l | c 32
        ? | & hex == l 112 & ! hex == l 101 {
            = . x pos + . x pos 1
            ? | == ( __peek x 0 ) 43 == ( __peek x 0 ) 45 { = . x pos + . x pos 1 } {}
        } {
            ? | ( __is_name_char c ) == c 46 { = . x pos + . x pos 1 } { break }
        }
    }
    ?? ( parse_num ( slice_window [u] ( string_bytes . x src ) from - . x pos from ) ) {
        NoNum → { ^ ( __lex_fail x . x line `malformed number` from . x pos ) }
        IntNum n → { = . x ival n = . x tok @ Tok { TInt } }
        FltNum d → { = . x fval d = . x tok @ Tok { TFlt } }
    }
    ^ @ !v String { T 0 }
}

@ __op inout Lexer x i len Tok t → !v String {
    = . x pos + . x pos len
    = . x tok t
    ^ @ !v String { T 0 }
}

// Read the next token into the lexer.
@ lex_next inout Lexer x → !v String {
    = . x last . x tline
    \ ( __scan x )
    = . x to . x pos
    ^ @ !v String { T 0 }
}

@ __scan inout Lexer x → !v String {
    : i n ( string_len . x src )
    ~ T {
        : i c ( __peek x 0 )
        ? >= . x pos n {
            = . x tok @ Tok { TEof }
            = . x tline . x line
            = . x from n
            ^ @ !v String { T 0 }
        } {}
        ? | == c 10 == c 13 { ( __newline x ) continue } {}
        ? ( ch_space c ) { = . x pos + . x pos 1 continue } {}
        ? & == c 45 == ( __peek x 1 ) 45 {
            = . x pos + . x pos 2
            ? == ( __peek x 0 ) 91 {
                : i level ( __long_level x 91 )
                ? >= level 0 { \ ( __long_text x level F ) continue } {}
            } {}
            ~ & < . x pos n ! | == ( __peek x 0 ) 10 == ( __peek x 0 ) 13 { = . x pos + . x pos 1 }
            continue
        } {}
        = . x from . x pos
        = . x tline . x line
        ? | ( ch_alpha c ) == c 95 {
            ~ ( __is_name_char ( __peek x 0 ) ) { = . x pos + . x pos 1 }
            : ( Slice u ) src ( string_bytes . x src )
            ?? ( slice_sub [u] src . x from . x pos ) {
                T w → { = . x tok ( __keyword w ) }
                F → {}
            }
            ?? . x tok {
                TName → { = . x text ( string_from_slice src . x from - . x pos . x from ) }
                _ → {}
            }
            ^ @ !v String { T 0 }
        } {}
        ? ( ch_digit c ) { ^ ( __number x ) } {}
        : i d ( __peek x 1 )
        ? | == c 34 == c 39 {
            \ ( __short_text x c )
            = . x tok @ Tok { TStr }
            = . x tline . x line
            ^ @ !v String { T 0 }
        } {}
        ? == c 91 {
            : i level ( __long_level x 91 )
            ? >= level 0 {
                \ ( __long_text x level T )
                = . x tok @ Tok { TStr }
                = . x tline . x line
                ^ @ !v String { T 0 }
            } {}
            ? == level -2 { ^ ( __lex_fail x . x line `invalid long string delimiter` . x from + . x pos 2 ) } {}
            ^ ( __op x 1 @ Tok { TLBracket } )
        } {}
        ? == c 46 {
            ? ( ch_digit d ) { ^ ( __number x ) } {}
            ? == d 46 {
                ? == ( __peek x 2 ) 46 { ^ ( __op x 3 @ Tok { TEllipsis } ) } {}
                ^ ( __op x 2 @ Tok { TConcat } )
            } {}
            ^ ( __op x 1 @ Tok { TDot } )
        } {}
        ? == c 61 { ^ ? == d 61 ( __op x 2 @ Tok { TEq } ) ( __op x 1 @ Tok { TAssign } ) } {}
        ? == c 126 { ^ ? == d 61 ( __op x 2 @ Tok { TNe } ) ( __op x 1 @ Tok { TTilde } ) } {}
        ? == c 60 {
            ? == d 61 { ^ ( __op x 2 @ Tok { TLe } ) } {}
            ^ ? == d 60 ( __op x 2 @ Tok { TShl } ) ( __op x 1 @ Tok { TLt } )
        } {}
        ? == c 62 {
            ? == d 61 { ^ ( __op x 2 @ Tok { TGe } ) } {}
            ^ ? == d 62 ( __op x 2 @ Tok { TShr } ) ( __op x 1 @ Tok { TGt } )
        } {}
        ? == c 47 { ^ ? == d 47 ( __op x 2 @ Tok { TDSlash } ) ( __op x 1 @ Tok { TSlash } ) } {}
        ? == c 58 { ^ ? == d 58 ( __op x 2 @ Tok { TDColon } ) ( __op x 1 @ Tok { TColon } ) } {}
        ? == c 43 { ^ ( __op x 1 @ Tok { TPlus } ) } {}
        ? == c 45 { ^ ( __op x 1 @ Tok { TMinus } ) } {}
        ? == c 42 { ^ ( __op x 1 @ Tok { TStar } ) } {}
        ? == c 37 { ^ ( __op x 1 @ Tok { TPercent } ) } {}
        ? == c 94 { ^ ( __op x 1 @ Tok { TCaret } ) } {}
        ? == c 35 { ^ ( __op x 1 @ Tok { THash } ) } {}
        ? == c 38 { ^ ( __op x 1 @ Tok { TAmp } ) } {}
        ? == c 124 { ^ ( __op x 1 @ Tok { TPipe } ) } {}
        ? == c 40 { ^ ( __op x 1 @ Tok { TLParen } ) } {}
        ? == c 41 { ^ ( __op x 1 @ Tok { TRParen } ) } {}
        ? == c 123 { ^ ( __op x 1 @ Tok { TLBrace } ) } {}
        ? == c 125 { ^ ( __op x 1 @ Tok { TRBrace } ) } {}
        ? == c 93 { ^ ( __op x 1 @ Tok { TRBracket } ) } {}
        ? == c 59 { ^ ( __op x 1 @ Tok { TSemi } ) } {}
        ? == c 44 { ^ ( __op x 1 @ Tok { TComma } ) } {}
        : String near ( string_new )
        ? & >= c 32 < c 127 {
            ( string_push_char near 39 ) ( string_push_char near c ) ( string_push_char near 39 )
        } {
            ( string_push_str near `'<\\` ) ( string_push_int near c ) ( string_push_str near `>'` )
        }
        ^ @ !v String { F ( lex_error x . x line `unexpected symbol` ( string_data near ) ) }
    }
    ^ @ !v String { T 0 }
}
