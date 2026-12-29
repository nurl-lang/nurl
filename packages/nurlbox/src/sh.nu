// nurlbox/sh.nu — the shell.
//
// A POSIX-shaped `sh`: quoting, parameter and command substitution,
// arithmetic, globbing, pipelines, redirections, `&&` / `||`, `if`,
// `while`, `until`, `for`, `case`, functions, and the builtins a script
// cannot be written without.
//
// Two decisions shape the implementation.
//
// **Applets run in-process.** When a command names one of nurlbox's own
// applets, the shell calls it directly rather than exec'ing itself.
// That is busybox's standalone-shell trick, and here it is what makes
// the shell work on a machine with no `fork` at all — the unikernel runs
// one program in one address space, and a shell that could only work by
// spawning would be a shell that could not run there.
//
// **Quoting is tracked per byte.** Every word carries a mask parallel to
// its text saying how each byte was quoted (the SHQ_ values below).
// Expansion consults it, so `$x` expands inside `"` and not inside `'`,
// and the RESULT of an expansion is split into fields and globbed only
// where the `$` itself was unquoted. Anything less than a per-byte answer
// gets `"$@"` or `echo "a b"` wrong.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/bufio.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/cmp.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/ext/env.nu`
$ `bx.nu`
$ `filter.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/process.nu`

// ── Words ─────────────────────────────────────────────────────────

// How a byte was written. Two pieces in double quotes side by side carry
// different masks, so that `"$a""b"` ends the name where the quotes end.
: i SHQ_BARE 0
: i SHQ_LIT 1  // in single quotes, or after a backslash
: i SHQ_DOUBLE 2
: i SHQ_DOUBLE2 3
// In an expanded word SHQ_BARE is what an unquoted expansion gave, which is
// split into fields and globbed; this is what was written bare, only globbed.
: i SHQ_WRITTEN 4

// A zero byte, which no text of a script has, stands for what is not there.
// Quoted it is the mark of quotes round nothing (`""`, or `"$x"` with an empty
// x): they make a field where nothing at all makes none. Bare, in an expanded
// word it ends a field, and in a pattern of `case` it stands between two.

: ShWord {
    String text
    String mask  // one byte per text byte: SHQ_…
}

@ __shw_new → ShWord { ^ @ ShWord { ( string_new ) ( string_new ) } }

@ __shw_push ShWord w i c i q → v {
    ( string_push_char . w text c )
    ( string_push_char . w mask q )
}

@ __shw_push_str ShWord w s t i q → v {
    : ( Slice u ) t_v ( slice_of_str t )
    ( __shw_push_bytes w t_v 0 ( slice_len [u] t_v ) q )
}

// The text without the marks of empty quotes.
@ __shw_text ShWord w → String {
    ? == ( nurl_str_len ( string_data . w text ) ) ( string_len . w text ) { ^ ( string_clone . w text ) } {}
    : String out ( string_new )
    : i n ( __shw_len w )
    : ~ i i 0
    ~ < i n {
        ? != 0 ( __shw_at w i ) { ( string_push_char out ( __shw_at w i ) ) } {}
        = i + i 1
    }
    ^ out
}

// Bytes [from, to) of `t`, quoted as `q` says; of quotes round nothing, the mark.
@ __shw_push_bytes ShWord w ( Slice u ) t i from i to i q → v {
    ? & == from to != q SHQ_BARE { ( __shw_push w 0 q ) } {}
    ( string_push_window . w text t from - to from )
    : ~ i i from
    ~ < i to {
        ( string_push_char . w mask q )
        = i + i 1
    }
}

@ __shw_clear ShWord w → v {
    ( string_clear . w text )
    ( string_clear . w mask )
}

@ __shw_clone ShWord w → ShWord {
    ^ @ ShWord { ( string_clone . w text ) ( string_clone . w mask ) }
}

@ __shw_len ShWord w → i { ^ ( string_len . w text ) }

@ __shw_at ShWord w i k → i { ^ ( string_get . w text k ) }

@ __shw_q ShWord w i k → i { ^ ( string_get . w mask k ) }

// Nothing about it was quoted.
@ __shw_is_bare ShWord w → b {
    : i n ( __shw_len w )
    : ~ i k 0
    ~ < k n {
        ? != SHQ_BARE ( __shw_q w k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// ── Tokens ────────────────────────────────────────────────────────

: i SHT_WORD 0
: i SHT_OP 1
: i SHT_NEWLINE 2
: i SHT_EOF 3

: ShTok {
    i kind
    ShWord word  // for SHT_WORD
    String op  // for SHT_OP
}

@ __sh_is_op_char i c → b {
    ^ | | | | | | | == c 124 == c 38 == c 59 == c 40 == c 41 == c 60 == c 62 == c 10
}

@ __sh_is_blank_c i c → b { ^ | == c 32 == c 9 }

// ── Runs that are taken whole ─────────────────────────────────────

// `at` is the `(` of a `$(`: the index past the `)` that closes it, or the
// end of the text. Quotes inside are a script's own: a parenthesis in them
// counts for nothing, and they end no quote outside.
@ __sh_paren_end ( Slice u ) t i at → i {
    : i n ( slice_len [u] t )
    : ~ i depth 0
    : ~ i i at
    ~ < i n {
        : i c ( slice_byte t i )
        = i + i 1
        ? == c 40 { = depth + depth 1 } {}
        ? == c 41 {
            = depth - depth 1
            ? == depth 0 { ^ i } {}
        } {}
        ? == c 92 { = i + i 1 } {}
        ? | == c 39 == c 34 { = i ( __sh_quote_end t i c ) } {}
    }
    ^ n
}

// `at` is past an opening quote `q`: the index past the closing one.
@ __sh_quote_end ( Slice u ) t i at i q → i {
    : i n ( slice_len [u] t )
    : ~ i i at
    ~ < i n {
        : i c ( slice_byte t i )
        ? == c q { ^ + i 1 } {}
        ? & == q 34 == c 92 { = i + i 2 } {
            ? & == q 34 ( __sh_opens t i 40 ) { = i ( __sh_paren_end t + i 1 ) } { = i + i 1 }
        }
    }
    ^ n
}

// Is there a `$` at `i`, and `c` after it?
@ __sh_opens ( Slice u ) t i i i c → b {
    ? >= + i 1 ( slice_len [u] t ) { ^ F } {}
    ^ & == ( slice_byte t i ) 36 == ( slice_byte t + i 1 ) c
}

// `at` is a backtick: the index past the one that closes it.
@ __sh_tick_end ( Slice u ) t i at → i {
    : i n ( slice_len [u] t )
    : ~ i i + at 1
    ~ < i n {
        : i c ( slice_byte t i )
        ? == c 96 { ^ + i 1 } {}
        = i + i ? == c 92 2 1
    }
    ^ n
}

// A `$( … )` or a pair of backticks at `i` goes into the word as it is: the
// expander runs it. The index past it, `i` when there is none here.
@ __sh_lex_command ( Slice u ) t i i ShWord w i q → i {
    : i end ? ( __sh_opens t i 40 ) ( __sh_paren_end t + i 1 ) ? == ( slice_byte t i ) 96 ( __sh_tick_end t i ) i
    ? > end i { ( __shw_push_bytes w t i end q ) } {}
    ^ end
}

// Text in double quotes from `at` on, to the index past the quote `close`
// that ends it (-1: nothing does). A here document is such a text without
// quotes round it: `close` is then -1, and it goes to its end.
//
// The word of a `${ … }` in it may be quoted again. In a pattern, after a `#`
// or a `%`, a backslash and single quotes do that too; elsewhere they are
// bytes like any others. `inner`: the quotes stand in a `${ … }` themselves,
// whose `}` a backslash escapes here too.
@ __sh_lex_double ( Slice u ) t i at i close ShWord w i q b inner → i {
    : i n ( slice_len [u] t )
    : ~ i braces 0
    : ~ i pattern 0  // the depth of braces from which on it is one
    : ~ i i at
    ~ < i n {
        : i c ( slice_byte t i )
        : b in_pat & > pattern 0 >= braces pattern
        ? & == c close == braces 0 { ^ + i 1 } {}
        ? | & == c 34 > braces 0 & == c 39 in_pat {
            ? == c 39 {
                : i end ( __sh_quote_end t + i 1 39 )
                ( __shw_push_bytes w t + i 1 - end 1 SHQ_LIT )
                = i end
            } {
                = i ( __sh_lex_double t + i 1 34 w ? == q SHQ_DOUBLE SHQ_DOUBLE2 SHQ_DOUBLE T )
                ? < i 0 { ^ -1 } {}
            }
        } {
            ? & == c 92 < + i 1 n {
                // A backslash escapes these alone, in a `${ … }` its `}` too, and any
                // byte in a pattern.
                : i e ( slice_byte t + i 1 )
                ? | | in_pat & | inner > braces 0 == e 125 | | | == e 92 == e 36 == e 96 | == e 10 == e close {
                    ? != e 10 { ( __shw_push w e SHQ_LIT ) } {}
                    = i + i 2
                } {
                    ( __shw_push w c q )
                    = i + i 1
                }
            } {
                : i e ( __sh_lex_command t i w q )
                ? > e i { = i e } {
                    ? ( __sh_opens t i 123 ) {
                        = braces + braces 1
                        ? & == pattern 0 ( __sh_cuts t + i 2 ) { = pattern braces } {}
                    } {}
                    ? & == c 125 > braces 0 {
                        = braces - braces 1
                        ? < braces pattern { = pattern 0 } {}
                    } {}
                    ( __shw_push w c q )
                    = i + i 1
                }
            }
        }
    }
    ^ ? < close 0 n -1
}

// Past the name after a `${`: is it one of `#`, `##`, `%`, `%%`?
@ __sh_cuts ( Slice u ) t i at → b {
    : i n ( slice_len [u] t )
    : ~ i i at
    ~ & < i n ( __sh_is_name_char ( slice_byte t i ) F ) { = i + i 1 }
    ? & == i at < i n { = i + i 1 } {}
    ^ & < i n | == ( slice_byte t i ) 35 == ( slice_byte t i ) 37
}

// A word: everything from `at` up to a blank or an operator that is neither
// quoted nor in `${ … }`. The index past it, -1 where a quote or a brace is
// left open.
@ __sh_lex_word ( Slice u ) t i at ShWord w → i {
    : i n ( slice_len [u] t )
    : ~ i braces 0
    : ~ i dq SHQ_DOUBLE
    : ~ i i at
    ~ < i n {
        : i c ( slice_byte t i )
        ? & == braces 0 | ( __sh_is_blank_c c ) ( __sh_is_op_char c ) { ^ i } {}
        ? == c 39 {
            : i end ( __sh_quote_end t + i 1 39 )
            ? | == end + i 1 != ( slice_byte t - end 1 ) 39 {
                ( bx_err `unterminated '` )
                ^ -1
            } {}
            ( __shw_push_bytes w t + i 1 - end 1 SHQ_LIT )
            = i end
        } {
            ? == c 34 {
                : i before ( __shw_len w )
                = i ( __sh_lex_double t + i 1 34 w dq > braces 0 )
                ? == before ( __shw_len w ) { ( __shw_push w 0 dq ) } {}
                ? < i 0 {
                    ( bx_err `unterminated "` )
                    ^ -1
                } {}
                = dq ? == dq SHQ_DOUBLE SHQ_DOUBLE2 SHQ_DOUBLE
            } {
                ? == c 92 {
                    // A backslash-newline is a line continuation and
                    // disappears entirely.
                    ? & < + i 1 n != ( slice_byte t + i 1 ) 10 { ( __shw_push w ( slice_byte t + i 1 ) SHQ_LIT ) } {}
                    = i + i 2
                } {
                    : i e ( __sh_lex_command t i w SHQ_BARE )
                    ? > e i { = i e } {
                        ? ( __sh_opens t i 123 ) { = braces + braces 1 } {}
                        ? & == c 125 > braces 0 { = braces - braces 1 } {}
                        ( __shw_push w c SHQ_BARE )
                        = i + i 1
                    }
                }
            }
        }
    }
    ? > braces 0 {
        ( bx_err `unterminated ${` )
        ^ -1
    } {}
    ^ n
}

// The lexer. Quoting is resolved here — the parser and the expander
// never see a quote character again, only the mask.
//
// Heredoc bodies are collected too, in the order their `<<` appeared,
// because a heredoc's text is NOT part of the token stream: it starts on
// the line after the operator and runs to its delimiter. Lexing it as
// words would turn `cat <<EOF` followed by `if false` into a parse
// error about an `if` nobody wrote.
@ __sh_lex s src ( Vec ShTok ) out ( Vec ShWord ) bodies → b {
    : ( Slice u ) src_v ( slice_of_str src )
    : i n ( nurl_str_len src )
    : ~ i i 0
    : ~ b ok T
    // Delimiters awaiting their body, and whether `<<-` asked for the
    // leading tabs to be stripped.
    : ~ ( Vec String ) pending ( vec_new [String] )
    : ~ ( Vec i ) pending_strip ( vec_new [i] )
    : ~ ( Vec i ) pending_quoted ( vec_new [i] )
    : ~ b want_delim F
    : ~ b want_strip F
    ~ < i n {
        // Blanks between words, and comments to end of line.
        ~ & < i n ( __sh_is_blank_c ( slice_byte src_v i ) ) { = i + i 1 }
        ? & < i n == ( slice_byte src_v i ) 35 {
            ~ & < i n != ( slice_byte src_v i ) 10 { = i + i 1 }
        } {}
        ? >= i n { = i n } {
            : i c ( slice_byte src_v i )
            ? == c 10 {
                ( vec_push [ShTok] out @ ShTok { SHT_NEWLINE ( __shw_new ) ( string_from `\n` ) } )
                = i + i 1
                // Every heredoc opened on this line takes its body now.
                : i np ( vec_len [String] pending )
                : ~ i pi 0
                ~ < pi np {
                    : i strip ( vec_at [i] pending_strip pi )
                    : String body ( string_new )
                    : ~ b closed F
                    ~ & ! closed < i n {
                        : ~ i e i
                        ~ & < e n != ( slice_byte src_v e ) 10 { = e + e 1 }
                        : ~ i ls i
                        ? != strip 0 {
                            ~ & < ls e == ( slice_byte src_v ls ) 9 { = ls + ls 1 }
                        } {}
                        : ( Slice u ) line ( slice_window [u] src_v ls - e ls )
                        ? ( slice_bytes_eq line ( string_bytes ( vec_at [String] pending pi ) ) ) {
                            = closed T
                        } {
                            ( string_push_window body line 0 - e ls )
                            ( string_push_char body 10 )
                        }
                        = i ? < e n + e 1 e
                    }
                    : ShWord bw ( __shw_new )
                    ? & > ( string_len body ) 0 != 0 ( vec_at [i] pending_quoted pi ) {
                        ( __shw_push_bytes bw ( string_bytes body ) 0 ( string_len body ) SHQ_LIT )
                    } {
                        : i _end ( __sh_lex_double ( string_bytes body ) 0 -1 bw SHQ_DOUBLE F )
                    }
                    ( vec_push [ShWord] bodies bw )
                    = pi + pi 1
                }
                = pending ( vec_new [String] )
                = pending_strip ( vec_new [i] )
                = pending_quoted ( vec_new [i] )
            } {
                // `2>file` / `1>&2`: a digit run touching a redirection
                // operator is that operator's descriptor, not a word.
                // Only adjacency distinguishes them — `echo 2 > f` is an
                // argument and a redirect, `echo 2> f` is a redirect.
                : ~ i digit_end i
                ~ & < digit_end n ( bx_is_digit ( slice_byte src_v digit_end ) ) { = digit_end + digit_end 1 }
                : b fd_prefix & > digit_end i & < digit_end n | == ( slice_byte src_v digit_end ) 60 == ( slice_byte src_v digit_end ) 62
                ? fd_prefix {
                    : String op ( string_from ( nurl_str_slice src i - digit_end i ) )
                    = i digit_end
                    : i oc ( slice_byte src_v i )
                    : i oc2 ? < + i 1 n ( slice_byte src_v + i 1 ) 0
                    ( string_push_char op oc )
                    = i + i 1
                    ? | & == oc 62 == oc2 62 & == oc 60 == oc2 60 {
                        ( string_push_char op oc2 )
                        = i + i 1
                    } {
                        ? == oc2 38 {
                            ( string_push_char op 38 )
                            = i + i 1
                        } {}
                    }
                    ( vec_push [ShTok] out @ ShTok { SHT_OP ( __shw_new ) op } )
                } {
                    ? ( __sh_is_op_char c ) {
                        // Longest operator first: `>>` before `>`, `&&`
                        // before `&`, `;;` before `;`.
                        : ~ String op ( string_new )
                        : i c2 ? < + i 1 n ( slice_byte src_v + i 1 ) 0
                        ? | | & == c 62 == c2 62 & == c 60 == c2 60 | & == c 38 == c2 38 | & == c 124 == c2 124 & == c 59 == c2 59 {
                            ( string_push_char op c )
                            ( string_push_char op c2 )
                            = i + i 2
                            // `<<-` is a heredoc that strips leading tabs.
                            ? & & == c 60 < i n == 45 ( slice_byte src_v i ) {
                                ( string_push_char op 45 )
                                = i + i 1
                            } {}
                        } {
                            ? & | == c 62 == c 60 & < + i 1 n == 38 c2 {
                                // `>&` / `<&` — a descriptor duplication.
                                ( string_push_char op c )
                                ( string_push_char op 38 )
                                = i + i 2
                            } {
                                ( string_push_char op c )
                                = i + i 1
                            }
                        }
                        ? ( nurl_str_starts ( string_data op ) `<<` ) {
                            ? ! ( bx_streq ( string_data op ) `<<&` ) {
                                = want_delim T
                                = want_strip ( bx_streq ( string_data op ) `<<-` )
                            } {}
                        } {}
                        ( vec_push [ShTok] out @ ShTok { SHT_OP ( __shw_new ) op } )
                    } {
                        : ShWord w ( __shw_new )
                        = i ( __sh_lex_word src_v i w )
                        ? < i 0 {
                            = ok F
                            = i n
                        } {}
                        ? want_delim {
                            // Quoted, the delimiter names the same line and
                            // says that the body is taken as it stands.
                            ( vec_push [String] pending ( __shw_text w ) )
                            ( vec_push [i] pending_strip ? want_strip 1 0 )
                            ( vec_push [i] pending_quoted ? ( __shw_is_bare w ) 0 1 )
                            = want_delim F
                            = want_strip F
                        } {}
                        ( vec_push [ShTok] out @ ShTok { SHT_WORD w ( string_new ) } )
                    }
                }
            }
        }
    }
    // A heredoc opened on the last line, with no newline after it.
    : i np2 ( vec_len [String] pending )
    : ~ i pj 0
    ~ < pj np2 {
        ( vec_push [ShWord] bodies ( __shw_new ) )
        = pj + pj 1
    }
    ( vec_push [ShTok] out @ ShTok { SHT_EOF ( __shw_new ) ( string_new ) } )
    ^ ok
}

// ── The syntax tree ───────────────────────────────────────────────
//
// A flat arena: every node is an index into one Vec, and a parent names
// its children by index. NURL has no cyclic ownership, and an arena is
// the shape that needs none — the whole tree goes when the Vec does.

: i SH_SIMPLE 0
: i SH_PIPE 1
: i SH_AND 2
: i SH_OR 3
: i SH_SEQ 4
: i SH_IF 5
: i SH_WHILE 6
: i SH_UNTIL 7
: i SH_FOR 8
: i SH_CASE 9
: i SH_GROUP 10
: i SH_SUBSHELL 11
: i SH_FUNC 12
: i SH_BACKGROUND 13
: i SH_NOT 14

: i SHR_IN 0  // <
: i SHR_OUT 1  // >
: i SHR_APPEND 2  // >>
: i SHR_HEREDOC 3  // <<
: i SHR_DUP 4  // >&N / <&N

: ShRedir {
    i kind
    i fd  // the descriptor being redirected
    ShWord word  // filename, heredoc body, or target descriptor
}

: ShNode {
    i kind
    i a
    i b
    i c
    ( Vec i ) kids
    ( Vec ShWord ) words
    ( Vec ShRedir ) redirs
    String text
}

@ __shn_blank i kind → ShNode {
    ^ @ ShNode { kind -1 -1 -1 ( vec_new [i] ) ( vec_new [ShWord] ) ( vec_new [ShRedir] ) ( string_new ) }
}

@ __shn_push ( Vec ShNode ) arena ShNode n → i {
    : i idx ( vec_len [ShNode] arena )
    ( vec_push [ShNode] arena n )
    ^ idx
}

// ── The parser ────────────────────────────────────────────────────

: ~ i g_sh_pos 0
: ~ i g_sh_here 0
: ~ b g_sh_perr F

@ __sh_kind ( Vec ShTok ) t i idx → i {
    ?? ( vec_get [ShTok] t idx ) {
        T x → { ^ . x kind }
        F _ → { ^ SHT_EOF }
    }
}

@ __sh_op ( Vec ShTok ) t i idx → s {
    ?? ( vec_get [ShTok] t idx ) {
        T x → { ^ ( string_data . x op ) }
        F _ → { ^ `` }
    }
}

@ __sh_word_at ( Vec ShTok ) t i idx → ShWord {
    ?? ( vec_get [ShTok] t idx ) {
        T x → { ^ . x word }
        F _ → { ^ ( __shw_new ) }
    }
}

// The literal text of a token, only meaningful for reserved-word tests.
@ __sh_text ( Vec ShTok ) t i idx → s {
    ?? ( vec_get [ShTok] t idx ) {
        T x → { ^ ( string_data . . x word text ) }
        F _ → { ^ `` }
    }
}

// A word is a RESERVED word only when nothing about it was quoted:
// `if` opens a conditional, `'if'` is the name of a command.
@ __sh_bare ( Vec ShTok ) t i idx → b {
    ?? ( vec_get [ShTok] t idx ) {
        T x → { ^ ( __shw_is_bare . x word ) }
        F _ → { ^ F }
    }
}

@ __sh_is_word ( Vec ShTok ) t i idx s want → b {
    ? != ( __sh_kind t idx ) SHT_WORD { ^ F } {}
    ? ! ( __sh_bare t idx ) { ^ F } {}
    ^ ( bx_streq ( __sh_text t idx ) want )
}

@ __sh_is_op ( Vec ShTok ) t i idx s want → b {
    ? != ( __sh_kind t idx ) SHT_OP { ^ F } {}
    ^ ( bx_streq ( __sh_op t idx ) want )
}

@ __sh_reserved ( Vec ShTok ) t i idx → b {
    ? != ( __sh_kind t idx ) SHT_WORD { ^ F } {}
    ? ! ( __sh_bare t idx ) { ^ F } {}
    : s w ( __sh_text t idx )
    ^ | | | | | | | | | | | | | ( bx_streq w `if` ) ( bx_streq w `then` ) ( bx_streq w `elif` ) ( bx_streq w `else` ) ( bx_streq w `fi` ) ( bx_streq w `while` ) ( bx_streq w `until` ) ( bx_streq w `do` ) ( bx_streq w `done` ) ( bx_streq w `for` ) ( bx_streq w `in` ) ( bx_streq w `case` ) ( bx_streq w `esac` ) | ( bx_streq w `{` ) ( bx_streq w `}` )
}

@ __sh_skip_newlines ( Vec ShTok ) t → v {
    ~ == ( __sh_kind t g_sh_pos ) SHT_NEWLINE { = g_sh_pos + g_sh_pos 1 }
}

@ __sh_perr s msg → v {
    ? ! g_sh_perr {
        ( bx_err_at `syntax error` msg )
        = g_sh_perr T
    } {}
}

// `2>file`, `>>file`, `<<EOF`, `2>&1` — the fd may be glued to the left
// of the operator, which the lexer has already split off as its own
// word, so the check is "did a bare number end right where the operator
// begins".
@ __sh_redir ( Vec ShTok ) t ( Vec ShWord ) bodies ( Vec ShRedir ) out → b {
    : i k ( __sh_kind t g_sh_pos )
    ? != k SHT_OP { ^ F } {}
    : s raw ( __sh_op t g_sh_pos )
    : ( Slice u ) raw_v ( slice_of_str raw )
    : ~ i explicit -1
    : ~ i skip 0
    ~ & < skip ( nurl_str_len raw ) ( bx_is_digit ( slice_byte raw_v skip ) ) { = skip + skip 1 }
    ? > skip 0 { = explicit ( nurl_str_to_int ( nurl_str_slice raw 0 skip ) ) } {}
    : s op ? > skip 0 ( nurl_str_slice raw skip - ( nurl_str_len raw ) skip ) raw
    : ~ i kind -1
    : ~ i fd -1
    ? ( bx_streq op `<` ) { = kind SHR_IN = fd 0 } {}
    ? ( bx_streq op `>` ) { = kind SHR_OUT = fd 1 } {}
    ? ( bx_streq op `>>` ) { = kind SHR_APPEND = fd 1 } {}
    ? | ( bx_streq op `<<` ) ( bx_streq op `<<-` ) { = kind SHR_HEREDOC = fd 0 } {}
    ? ( bx_streq op `>&` ) { = kind SHR_DUP = fd 1 } {}
    ? ( bx_streq op `<&` ) { = kind SHR_DUP = fd 0 } {}
    ? < kind 0 { ^ F } {}
    ? >= explicit 0 { = fd explicit } {}
    = g_sh_pos + g_sh_pos 1
    ? == kind SHR_HEREDOC {
        // The delimiter word was consumed by the lexer; the body is
        // waiting in `bodies`, in the order the operators appeared.
        ? == ( __sh_kind t g_sh_pos ) SHT_WORD { = g_sh_pos + g_sh_pos 1 } {}
        : ShWord w ? < g_sh_here ( vec_len [ShWord] bodies ) ( __shw_clone ( vec_at [ShWord] bodies g_sh_here ) ) ( __shw_new )
        = g_sh_here + g_sh_here 1
        ( vec_push [ShRedir] out @ ShRedir { kind fd w } )
        ^ T
    } {}
    ? != ( __sh_kind t g_sh_pos ) SHT_WORD {
        ( __sh_perr `a redirection needs a target` )
        ^ T
    } {}
    ( vec_push [ShRedir] out @ ShRedir { kind fd ( __shw_clone ( __sh_word_at t g_sh_pos ) ) } )
    = g_sh_pos + g_sh_pos 1
    ^ T
}

// `name=value` at the head of a simple command, unquoted `=`.
@ __sh_is_assign ShWord w → b {
    : i n ( __shw_len w )
    ? == n 0 { ^ F } {}
    : i c0 ( __shw_at w 0 )
    ? ! | | & >= c0 65 <= c0 90 & >= c0 97 <= c0 122 == c0 95 { ^ F } {}
    : ~ i i 1
    ~ < i n {
        : i c ( __shw_at w i )
        ? & == c 61 == 0 ( __shw_q w i ) { ^ T } {}
        ? ! | | | & >= c 65 <= c 90 & >= c 97 <= c 122 & >= c 48 <= c 57 == c 95 { ^ F } {}
        = i + i 1
    }
    ^ F
}

@ __sh_parse_simple ( Vec ShNode ) arena ( Vec ShTok ) t ( Vec ShWord ) bodies → i {
    : ShNode n ( __shn_blank SH_SIMPLE )
    : ~ b done F
    ~ ! done {
        ? ( __sh_redir t bodies . n redirs ) {} {
            ? == ( __sh_kind t g_sh_pos ) SHT_WORD {
                ( vec_push [ShWord] . n words ( __shw_clone ( __sh_word_at t g_sh_pos ) ) )
                = g_sh_pos + g_sh_pos 1
            } { = done T }
        }
        ? g_sh_perr { = done T } {}
    }
    ^ ( __shn_push arena n )
}

// `pattern) list ;;` arms, flattened into the node's kid list as
// alternating (pattern-word-index, body-node) — the words live in the
// node's word vector and the bodies in its kid vector, index for index.
@ __sh_parse_case ( Vec ShNode ) arena ( Vec ShTok ) t ( Vec ShWord ) bodies → i {
    : ShNode n ( __shn_blank SH_CASE )
    ? != ( __sh_kind t g_sh_pos ) SHT_WORD {
        ( __sh_perr `case needs a word` )
        ^ ( __shn_push arena n )
    } {}
    ( vec_push [ShWord] . n words ( __shw_clone ( __sh_word_at t g_sh_pos ) ) )
    = g_sh_pos + g_sh_pos 1
    ( __sh_skip_newlines t )
    ? ! ( __sh_is_word t g_sh_pos `in` ) {
        ( __sh_perr `case needs 'in'` )
        ^ ( __shn_push arena n )
    } {}
    = g_sh_pos + g_sh_pos 1
    ( __sh_skip_newlines t )
    ~ & ! g_sh_perr ! ( __sh_is_word t g_sh_pos `esac` ) {
        ? == ( __sh_kind t g_sh_pos ) SHT_EOF {
            ( __sh_perr `case without esac` )
        } {
            // One arm: `(`? pat ( `|` pat )* `)` list `;;`
            ? ( __sh_is_op t g_sh_pos `(` ) { = g_sh_pos + g_sh_pos 1 } {}
            : ShWord pat ( __shw_new )
            : ~ b first T
            ~ & ! g_sh_perr == ( __sh_kind t g_sh_pos ) SHT_WORD {
                // (Between two alternatives a byte no text of a script has.)
                ? first { = first F } { ( __shw_push pat 0 SHQ_BARE ) }
                : ShWord w ( __sh_word_at t g_sh_pos )
                : i wn ( __shw_len w )
                : ~ i k 0
                ~ < k wn {
                    ( __shw_push pat ( __shw_at w k ) ( __shw_q w k ) )
                    = k + k 1
                }
                = g_sh_pos + g_sh_pos 1
                ? ( __sh_is_op t g_sh_pos `|` ) { = g_sh_pos + g_sh_pos 1 } { = k wn }
            }
            ? ! ( __sh_is_op t g_sh_pos `)` ) {
                ( __sh_perr `case pattern needs ')'` )
            } { = g_sh_pos + g_sh_pos 1 }
            : i body ( __sh_parse_list arena t bodies )
            ( vec_push [ShWord] . n words pat )
            ( vec_push [i] . n kids body )
            ( __sh_skip_newlines t )
            ? ( __sh_is_op t g_sh_pos `;;` ) {
                = g_sh_pos + g_sh_pos 1
                ( __sh_skip_newlines t )
            } {}
        }
    }
    ? ( __sh_is_word t g_sh_pos `esac` ) { = g_sh_pos + g_sh_pos 1 } {}
    ^ ( __shn_push arena n )
}

// At `if` or `elif`: an `elif` is an `if` of its own in the else branch of
// the one before, and the `fi` closes them all.
@ __sh_parse_if ( Vec ShNode ) arena ( Vec ShTok ) t ( Vec ShWord ) bodies → i {
    : b outer ( __sh_is_word t g_sh_pos `if` )
    = g_sh_pos + g_sh_pos 1
    : i cond ( __sh_parse_list arena t bodies )
    ( __sh_skip_newlines t )
    ? ! ( __sh_is_word t g_sh_pos `then` ) { ( __sh_perr `if without then` ) } { = g_sh_pos + g_sh_pos 1 }
    : i thenb ( __sh_parse_list arena t bodies )
    ( __sh_skip_newlines t )
    : ~ i elseb -1
    ? ( __sh_is_word t g_sh_pos `elif` ) { = elseb ( __sh_parse_if arena t bodies ) } {
        ? ( __sh_is_word t g_sh_pos `else` ) {
            = g_sh_pos + g_sh_pos 1
            = elseb ( __sh_parse_list arena t bodies )
            ( __sh_skip_newlines t )
        } {}
    }
    ? outer {
        ? ( __sh_is_word t g_sh_pos `fi` ) { = g_sh_pos + g_sh_pos 1 } { ( __sh_perr `if without fi` ) }
    } {}
    : ShNode n ( __shn_blank SH_IF )
    = . n a cond
    = . n b thenb
    = . n c elseb
    ^ ( __shn_push arena n )
}

@ __sh_parse_command ( Vec ShNode ) arena ( Vec ShTok ) t ( Vec ShWord ) bodies → i {
    ( __sh_skip_newlines t )
    ? ( __sh_is_word t g_sh_pos `!` ) {
        = g_sh_pos + g_sh_pos 1
        : i child ( __sh_parse_command arena t bodies )
        : ShNode n ( __shn_blank SH_NOT )
        = . n a child
        ^ ( __shn_push arena n )
    } {}
    ? ( __sh_is_word t g_sh_pos `if` ) { ^ ( __sh_parse_if arena t bodies ) } {}
    ? | ( __sh_is_word t g_sh_pos `while` ) ( __sh_is_word t g_sh_pos `until` ) {
        : b until ( __sh_is_word t g_sh_pos `until` )
        = g_sh_pos + g_sh_pos 1
        : i cond ( __sh_parse_list arena t bodies )
        ( __sh_skip_newlines t )
        ? ! ( __sh_is_word t g_sh_pos `do` ) { ( __sh_perr `loop without do` ) } { = g_sh_pos + g_sh_pos 1 }
        : i body ( __sh_parse_list arena t bodies )
        ( __sh_skip_newlines t )
        ? ( __sh_is_word t g_sh_pos `done` ) { = g_sh_pos + g_sh_pos 1 } { ( __sh_perr `loop without done` ) }
        : ShNode n ( __shn_blank ? until SH_UNTIL SH_WHILE )
        = . n a cond
        = . n b body
        ^ ( __shn_push arena n )
    } {}
    ? ( __sh_is_word t g_sh_pos `for` ) {
        = g_sh_pos + g_sh_pos 1
        : ShNode n ( __shn_blank SH_FOR )
        ? != ( __sh_kind t g_sh_pos ) SHT_WORD {
            ( __sh_perr `for needs a variable name` )
            ^ ( __shn_push arena n )
        } {}
        ( string_push_str . n text ( __sh_text t g_sh_pos ) )
        = g_sh_pos + g_sh_pos 1
        : ~ b had_in F
        ? ( __sh_is_word t g_sh_pos `in` ) {
            = had_in T
            = g_sh_pos + g_sh_pos 1
            ~ == ( __sh_kind t g_sh_pos ) SHT_WORD {
                ? ( __sh_reserved t g_sh_pos ) { = g_sh_pos g_sh_pos } {}
                ( vec_push [ShWord] . n words ( __shw_clone ( __sh_word_at t g_sh_pos ) ) )
                = g_sh_pos + g_sh_pos 1
            }
        } {}
        // `for x; do` with no `in` iterates the positional parameters,
        // which is spelled by leaving the word list empty and saying so.
        = . n c ? had_in 1 0
        ? ( __sh_is_op t g_sh_pos `;` ) { = g_sh_pos + g_sh_pos 1 } {}
        ( __sh_skip_newlines t )
        ? ! ( __sh_is_word t g_sh_pos `do` ) { ( __sh_perr `for without do` ) } { = g_sh_pos + g_sh_pos 1 }
        = . n a ( __sh_parse_list arena t bodies )
        ( __sh_skip_newlines t )
        ? ( __sh_is_word t g_sh_pos `done` ) { = g_sh_pos + g_sh_pos 1 } { ( __sh_perr `for without done` ) }
        ^ ( __shn_push arena n )
    } {}
    ? ( __sh_is_word t g_sh_pos `case` ) {
        = g_sh_pos + g_sh_pos 1
        ^ ( __sh_parse_case arena t bodies )
    } {}
    ? ( __sh_is_word t g_sh_pos `{` ) {
        = g_sh_pos + g_sh_pos 1
        : i body ( __sh_parse_list arena t bodies )
        ( __sh_skip_newlines t )
        ? ( __sh_is_word t g_sh_pos `}` ) { = g_sh_pos + g_sh_pos 1 } { ( __sh_perr `{ without }` ) }
        : ShNode n ( __shn_blank SH_GROUP )
        = . n a body
        ^ ( __shn_push arena n )
    } {}
    ? ( __sh_is_op t g_sh_pos `(` ) {
        = g_sh_pos + g_sh_pos 1
        : i body ( __sh_parse_list arena t bodies )
        ( __sh_skip_newlines t )
        ? ( __sh_is_op t g_sh_pos `)` ) { = g_sh_pos + g_sh_pos 1 } { ( __sh_perr `( without )` ) }
        : ShNode n ( __shn_blank SH_SUBSHELL )
        = . n a body
        ^ ( __shn_push arena n )
    } {}
    // `name() { … }` — a function definition, recognised by the two
    // tokens after the name.
    ? & & == ( __sh_kind t g_sh_pos ) SHT_WORD ( __sh_is_op t + g_sh_pos 1 `(` ) ( __sh_is_op t + g_sh_pos 2 `)` ) {
        : ShNode n ( __shn_blank SH_FUNC )
        ( string_push_str . n text ( __sh_text t g_sh_pos ) )
        = g_sh_pos + g_sh_pos 3
        ( __sh_skip_newlines t )
        = . n a ( __sh_parse_command arena t bodies )
        ^ ( __shn_push arena n )
    } {}
    ^ ( __sh_parse_simple arena t bodies )
}

@ __sh_parse_pipeline ( Vec ShNode ) arena ( Vec ShTok ) t ( Vec ShWord ) bodies → i {
    : i first ( __sh_parse_command arena t bodies )
    ? ! ( __sh_is_op t g_sh_pos `|` ) { ^ first } {}
    : ShNode n ( __shn_blank SH_PIPE )
    ( vec_push [i] . n kids first )
    ~ ( __sh_is_op t g_sh_pos `|` ) {
        = g_sh_pos + g_sh_pos 1
        ( __sh_skip_newlines t )
        ( vec_push [i] . n kids ( __sh_parse_command arena t bodies ) )
        ? g_sh_perr { = g_sh_pos g_sh_pos } {}
    }
    ^ ( __shn_push arena n )
}

@ __sh_parse_and_or ( Vec ShNode ) arena ( Vec ShTok ) t ( Vec ShWord ) bodies → i {
    : ~ i left ( __sh_parse_pipeline arena t bodies )
    ~ & ! g_sh_perr | ( __sh_is_op t g_sh_pos `&&` ) ( __sh_is_op t g_sh_pos `||` ) {
        : b is_and ( __sh_is_op t g_sh_pos `&&` )
        = g_sh_pos + g_sh_pos 1
        ( __sh_skip_newlines t )
        : i right ( __sh_parse_pipeline arena t bodies )
        : ShNode n ( __shn_blank ? is_and SH_AND SH_OR )
        = . n a left
        = . n b right
        = left ( __shn_push arena n )
    }
    ^ left
}

// A list ends where its enclosing construct's keyword begins — `done`,
// `fi`, `esac`, `}`, `)`, or end of input.
@ __sh_list_ends ( Vec ShTok ) t → b {
    ? == ( __sh_kind t g_sh_pos ) SHT_EOF { ^ T } {}
    ? ( __sh_is_op t g_sh_pos `)` ) { ^ T } {}
    ? ( __sh_is_op t g_sh_pos `;;` ) { ^ T } {}
    ? != ( __sh_kind t g_sh_pos ) SHT_WORD { ^ F } {}
    ? ! ( __sh_bare t g_sh_pos ) { ^ F } {}
    : s w ( __sh_text t g_sh_pos )
    ^ | | | | | | | ( bx_streq w `then` ) ( bx_streq w `elif` ) ( bx_streq w `else` ) ( bx_streq w `fi` ) ( bx_streq w `do` ) ( bx_streq w `done` ) ( bx_streq w `esac` ) ( bx_streq w `}` )
}

@ __sh_parse_list ( Vec ShNode ) arena ( Vec ShTok ) t ( Vec ShWord ) bodies → i {
    : ShNode n ( __shn_blank SH_SEQ )
    ( __sh_skip_newlines t )
    ~ & ! g_sh_perr ! ( __sh_list_ends t ) {
        : ~ i item ( __sh_parse_and_or arena t bodies )
        ? ( __sh_is_op t g_sh_pos `&` ) {
            = g_sh_pos + g_sh_pos 1
            : ShNode bg ( __shn_blank SH_BACKGROUND )
            = . bg a item
            = item ( __shn_push arena bg )
        } {
            ? ( __sh_is_op t g_sh_pos `;` ) { = g_sh_pos + g_sh_pos 1 } {}
        }
        ( vec_push [i] . n kids item )
        ( __sh_skip_newlines t )
    }
    ^ ( __shn_push arena n )
}

// ── Shell state ───────────────────────────────────────────────────
//
// The shell's state is one value, owned by the `sh` run that made it and
// lent `inout` to everything that reads or changes it — a nested `sh`
// (an applet run from a script) has its own.

// A function: the node of its body, in the tree of the script that defined
// it, which it keeps — `eval` and `.` read a tree of their own and are done
// with it before the function is called.
: ShFunc {
    ( Rc ( Vec ShNode ) ) tree
    i body
}

: ShStateImpl {
    ( HashMap String String ) vars
    ( HashMap String ShFunc ) funcs
    // The names whose value the environment follows, 1, and those it does not, 0.
    // What it had at the start is exported, which a name is asked for once.
    ( HashMap String i ) exported
    ( Vec String ) params
    String argv0
    i status
    i exiting  // 1 once `exit` has been run
    i exit_code
    i brk  // pending `break` levels
    i cont  // pending `continue` levels
    i returning
    i depth  // command-substitution nesting, for a sanity bound
}

// A fresh state: no variables, no functions, counters zero.
@ __sh_state_new → ShStateImpl {
    ^ @ ShStateImpl {
        ( map_new [String String] ) ( map_new [String ShFunc] ) ( map_new [String i] )
        ( vec_new [String] ) ( string_from `sh` ) 0 0 0 0 0 0 0
    }
}

@ __sh_hash String k → i { ^ ( hash_string ( string_data k ) ) }

@ __sh_same String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) }

// The variable's value; F: no such variable.
@ __sh_var inout ShStateImpl st s name → ?String {
    ^ ( map_get_with [String String s] . st vars name \ s q → i { ^ ( hash_string q ) } \ String k s q → b { ^ ( eq_string ( string_data k ) q ) } )
}

@ __sh_mark ( HashMap String i ) exported s name b yes → v {
    : ?i _old ( map_set [String i] exported ( string_from name ) ? yes 1 0 \ String k → i { ^ ( __sh_hash k ) } \ String a String b → b { ^ ( __sh_same a b ) } )
}

// Is `name` marked so? What is said of it: 1, 0, or -1 for nothing.
@ __sh_mark_of ( HashMap String i ) exported s name → b { ^ == 1 ( __sh_said exported name ) }

@ __sh_said ( HashMap String i ) exported s name → i {
    ^ ?? ( map_get_with [String i s] exported name \ s q → i { ^ ( hash_string q ) } \ String k s q → b { ^ ( eq_string ( string_data k ) q ) } ) { T v → v F _ → -1 }
}

@ __sh_is_exported inout ShStateImpl st s name → b {
    : i said ( __sh_said . st exported name )
    ? >= said 0 { ^ == said 1 } {}
    : b yes ?? ( env_get name ) { T _v → T F _ → F }
    ( __sh_mark . st exported name yes )
    ^ yes
}

@ __sh_set inout ShStateImpl st s name s value → v {
    : ?String _old ( map_set [String String] . st vars ( string_from name ) ( string_from value ) \ String k → i { ^ ( __sh_hash k ) } \ String a String b → b { ^ ( __sh_same a b ) } )
    ? ( __sh_is_exported st name ) { ?? ( env_set name value ) { T _ → {} F _ → {} } } {}
}

// A shell variable, then the environment, then the empty string — the
// order every shell resolves in.
@ __sh_get inout ShStateImpl st s name → String {
    ?? ( __sh_look st name ) {
        T v → { ^ v }
        F _ → { ^ ( string_new ) }
    }
}

// The same, F where neither has the name.
@ __sh_look inout ShStateImpl st s name → ?String {
    ?? ( __sh_var st name ) {
        T v → { ^ @ ?String { T ( string_clone v ) } }
        F _ → {}
    }
    ?? ( env_get name ) {
        T v → { ^ @ ?String { T v } }
        F _ → { ^ @ ?String { F } }
    }
}

@ __sh_unset inout ShStateImpl st s name → v {
    : String k ( string_from name )
    : ?String _old ( map_remove [String String] . st vars k \ String k → i { ^ ( __sh_hash k ) } \ String a String b → b { ^ ( __sh_same a b ) } )
    : ?i _was ( map_remove [String i] . st exported k \ String k → i { ^ ( __sh_hash k ) } \ String a String b → b { ^ ( __sh_same a b ) } )
    ?? ( env_unset name ) { T _ → {} F _ → {} }
}

// The function of that name. It is handed out with a share of its tree, so
// that a function may define itself anew while it runs.
@ __sh_func inout ShStateImpl st s name → ?ShFunc {
    ?? ( map_get_with [String ShFunc s] . st funcs name \ s q → i { ^ ( hash_string q ) } \ String k s q → b { ^ ( eq_string ( string_data k ) q ) } ) {
        T f → { ^ @ ?ShFunc { T @ ShFunc { ( rc_clone [( Vec ShNode )] . f tree ) . f body } } }
        F _ → { ^ @ ?ShFunc { F } }
    }
}

// ── Expansion ─────────────────────────────────────────────────────

@ __sh_is_name_char i c b first → b {
    ? | | & >= c 65 <= c 90 & >= c 97 <= c 122 == c 95 { ^ T } {}
    ? first { ^ F } {}
    ^ & >= c 48 <= c 57
}

// `${VAR#pat}` and friends: strip a prefix or suffix matching `pat`.
// `greedy` picks the longest match, which is the difference between
// `#` and `##`.
@ __sh_strip s value s pat b suffix b greedy → String {
    : i n ( nurl_str_len value )
    ? suffix {
        : i cut ( fs_match_suffix pat value greedy )
        ^ ( string_from_slice ( slice_of_str value ) 0 ? < cut 0 n - n cut )
    } {}
    : i cut ( fs_match_prefix pat value greedy )
    ^ ( string_from_slice ( slice_of_str value ) ? < cut 0 0 cut ? < cut 0 n - n cut )
}

// The positional parameters with the byte `sep` between each two, -1 for none.
@ __sh_params_joined inout ShStateImpl st i sep → String {
    : String out ( string_new )
    : i n ( vec_len [String] . st params )
    : ~ i i 0
    ~ < i n {
        ? & > i 0 >= sep 0 { ( string_push_char out sep ) } {}
        ( string_push_str out ( bx_at . st params i ) )
        = i + i 1
    }
    ^ out
}

// ── Arithmetic, for `$(( … ))` ────────────────────────────────────

: ~ i g_ari_pos 0

@ __ari_skip ( Slice u ) src → v {
    : i n ( slice_len [u] src )
    ~ & < g_ari_pos n ( bx_is_blank ( slice_byte src g_ari_pos ) ) { = g_ari_pos + g_ari_pos 1 }
}

@ __ari_primary inout ShStateImpl st ( Slice u ) src → i {
    : i n ( slice_len [u] src )
    ( __ari_skip src )
    ? >= g_ari_pos n { ^ 0 } {}
    : i c ( slice_byte src g_ari_pos )
    ? == c 40 {
        = g_ari_pos + g_ari_pos 1
        : i v ( __ari_or st src )
        ( __ari_skip src )
        ? & < g_ari_pos n == ( slice_byte src g_ari_pos ) 41 { = g_ari_pos + g_ari_pos 1 } {}
        ^ v
    } {}
    ? == c 33 {
        = g_ari_pos + g_ari_pos 1
        ^ ? == ( __ari_primary st src ) 0 1 0
    } {}
    ? == c 45 {
        = g_ari_pos + g_ari_pos 1
        ^ - 0 ( __ari_primary st src )
    } {}
    ? == c 43 {
        = g_ari_pos + g_ari_pos 1
        ^ ( __ari_primary st src )
    } {}
    ? ( bx_is_digit c ) {
        // As in C: `0x…` is hexadecimal, `0…` octal.
        : b hex & == c 48 == 120 | 32 ( slice_byte src + g_ari_pos 1 )
        : i base ? hex 16 ? == c 48 8 10
        ? hex { = g_ari_pos + g_ari_pos 2 } {}
        : ~ i v 0
        ~ ? hex ( bx_is_hex ( slice_byte src g_ari_pos ) ) ( bx_is_digit ( slice_byte src g_ari_pos ) ) {
            = v + * v base ( bx_hex_val ( slice_byte src g_ari_pos ) )
            = g_ari_pos + g_ari_pos 1
        }
        ^ v
    } {}
    // A bare name is a variable, and an unset one is zero — the rule
    // that makes `i=$((i+1))` work without initialising `i`.
    ? ( __sh_is_name_char c T ) {
        : i start g_ari_pos
        ~ & < g_ari_pos n ( __sh_is_name_char ( slice_byte src g_ari_pos ) F ) { = g_ari_pos + g_ari_pos 1 }
        : String nm ( string_from_slice src start - g_ari_pos start )
        : String v ( __sh_get st ( string_data nm ) )
        ^ ( nurl_str_to_int ( string_data v ) )
    } {}
    = g_ari_pos + g_ari_pos 1
    ^ 0
}

@ __ari_mul inout ShStateImpl st ( Slice u ) src → i {
    : i n ( slice_len [u] src )
    : ~ i acc ( __ari_primary st src )
    ( __ari_skip src )
    ~ & < g_ari_pos n | | == ( slice_byte src g_ari_pos ) 42 == ( slice_byte src g_ari_pos ) 47 == ( slice_byte src g_ari_pos ) 37 {
        : i op ( slice_byte src g_ari_pos )
        = g_ari_pos + g_ari_pos 1
        : i rhs ( __ari_primary st src )
        ? == op 42 { = acc * acc rhs } {
            ? == rhs 0 { = acc 0 } {
                ? == op 47 { = acc / acc rhs } { = acc - acc * rhs / acc rhs }
            }
        }
        ( __ari_skip src )
    }
    ^ acc
}

@ __ari_add inout ShStateImpl st ( Slice u ) src → i {
    : i n ( slice_len [u] src )
    : ~ i acc ( __ari_mul st src )
    ( __ari_skip src )
    ~ & < g_ari_pos n | == ( slice_byte src g_ari_pos ) 43 == ( slice_byte src g_ari_pos ) 45 {
        : i op ( slice_byte src g_ari_pos )
        = g_ari_pos + g_ari_pos 1
        : i rhs ( __ari_mul st src )
        = acc ? == op 43 + acc rhs - acc rhs
        ( __ari_skip src )
    }
    ^ acc
}

@ __ari_cmp inout ShStateImpl st ( Slice u ) src → i {
    : i n ( slice_len [u] src )
    : ~ i acc ( __ari_add st src )
    ( __ari_skip src )
    ~ & < g_ari_pos n | | | == ( slice_byte src g_ari_pos ) 60 == ( slice_byte src g_ari_pos ) 62 & == ( slice_byte src g_ari_pos ) 61 == ( slice_byte src + g_ari_pos 1 ) 61 & == ( slice_byte src g_ari_pos ) 33 == ( slice_byte src + g_ari_pos 1 ) 61 {
        : i c1 ( slice_byte src g_ari_pos )
        : i c2 ? < + g_ari_pos 1 n ( slice_byte src + g_ari_pos 1 ) 0
        : ~ i op 0  // 0 <, 1 <=, 2 >, 3 >=, 4 ==, 5 !=
        ? == c1 60 { = op ? == c2 61 1 0 = g_ari_pos + g_ari_pos ? == c2 61 2 1 } {}
        ? == c1 62 { = op ? == c2 61 3 2 = g_ari_pos + g_ari_pos ? == c2 61 2 1 } {}
        ? == c1 61 { = op 4 = g_ari_pos + g_ari_pos 2 } {}
        ? == c1 33 { = op 5 = g_ari_pos + g_ari_pos 2 } {}
        : i rhs ( __ari_add st src )
        : ~ b r F
        ? == op 0 { = r < acc rhs } {}
        ? == op 1 { = r <= acc rhs } {}
        ? == op 2 { = r > acc rhs } {}
        ? == op 3 { = r >= acc rhs } {}
        ? == op 4 { = r == acc rhs } {}
        ? == op 5 { = r != acc rhs } {}
        = acc ? r 1 0
        ( __ari_skip src )
    }
    ^ acc
}

@ __ari_and inout ShStateImpl st ( Slice u ) src → i {
    : i n ( slice_len [u] src )
    : ~ i acc ( __ari_cmp st src )
    ( __ari_skip src )
    ~ & < + g_ari_pos 1 n & == ( slice_byte src g_ari_pos ) 38 == ( slice_byte src + g_ari_pos 1 ) 38 {
        = g_ari_pos + g_ari_pos 2
        : i rhs ( __ari_cmp st src )
        = acc ? & != acc 0 != rhs 0 1 0
        ( __ari_skip src )
    }
    ^ acc
}

@ __ari_or inout ShStateImpl st ( Slice u ) src → i {
    : i n ( slice_len [u] src )
    : ~ i acc ( __ari_and st src )
    ( __ari_skip src )
    ~ & < + g_ari_pos 1 n & == ( slice_byte src g_ari_pos ) 124 == ( slice_byte src + g_ari_pos 1 ) 124 {
        = g_ari_pos + g_ari_pos 2
        : i rhs ( __ari_and st src )
        = acc ? | != acc 0 != rhs 0 1 0
        ( __ari_skip src )
    }
    ^ acc
}

@ __sh_arith inout ShStateImpl st ( Slice u ) src → i {
    = g_ari_pos 0
    ^ ( __ari_or st src )
}

// ── Expansion ─────────────────────────────────────────────────────

// The expander and the evaluator call each other: `$(…)` runs a whole script.

@ __sh_default_ifs → s { ^ ` \t\n` }

@ __sh_ifs inout ShStateImpl st → String {
    ^ ?? ( __sh_var st `IFS` ) {
        T v → ( string_clone v )
        F _ → ( string_from ( __sh_default_ifs ) )
    }
}

@ __sh_in_ifs String ifs i c → b {
    : i n ( string_len ifs )
    : ~ i i 0
    ~ < i n {
        ? == ( string_get ifs i ) c { ^ T } {}
        = i + i 1
    }
    ^ F
}

@ __sh_has_glob ShWord w → b {
    : i n ( __shw_len w )
    : ~ i i 0
    ~ < i n {
        ? ( __shw_is_wild w i ) { ^ T } {}
        = i + i 1
    }
    ^ F
}

@ __sh_is_wild_c i c → b { ^ | | == c 42 == c 63 == c 91 }

// In an expanded word: a `*`, `?` or `[` that nothing quoted.
@ __shw_is_wild ShWord w i i → b {
    : i q ( __shw_q w i )
    ^ & | == q SHQ_BARE == q SHQ_WRITTEN ( __sh_is_wild_c ( __shw_at w i ) )
}

// …and any byte of it that nothing quoted.
@ __shw_is_open ShWord w i i → b {
    : i q ( __shw_q w i )
    ^ | == q SHQ_BARE == q SHQ_WRITTEN
}

// An expanded word as a pattern of `fs_match`: a quoted `*`, `?` or `[` stands
// for itself, as a class of that one byte, and so does a `[` that no `]` closes.
@ __sh_pattern ShWord w → String {
    : String out ( string_new )
    : ~ b starred F
    : i n ( __shw_len w )
    : ~ i unclosed 0
    : ~ i i 0
    ~ < i n {
        : i c ( __shw_at w i )
        : b wild ( __shw_is_wild w i )
        : i end ? & wild == c 91 ( __sh_class_end w i unclosed ) -1
        ? >= end 0 {
            ( __sh_class w + i 1 end out )
            = starred F
            = i + end 1
        } {
            : b itself & ( __sh_is_wild_c c ) | ! wild == c 91
            ? itself { ( string_push_char out 91 ) } {}
            // (Two stars side by side are one: `**` is no pattern of its own here.)
            ? | == c 0 & & wild == c 42 starred {} { ( string_push_char out c ) }
            = starred ? == c 0 starred & wild == c 42
            ? itself { ( string_push_char out 93 ) } {}
            = i + i 1
        }
    }
    ^ out
}

// Past the marks of empty quotes from `i` on, which are nothing in a class.
@ __shw_past_marks ShWord w i from → i {
    : i n ( __shw_len w )
    : ~ i i from
    ~ & & < i n == 0 ( __shw_at w i ) ! ( __shw_is_open w i ) { = i + i 1 }
    ^ i
}

// The `]` that closes the `[` at `at`, -1 for none: the first that nothing
// quoted, but for one that stands first in the class. `unclosed`: up to there
// one `[` has found none, and so does any other (`[[[[…` is read once).
@ __sh_class_end ShWord w i at inout i unclosed → i {
    ? < at unclosed { ^ -1 } {}
    : i n ( __shw_len w )
    : ~ i i ( __shw_past_marks w + at 1 )
    ? & < i n & ( __shw_is_open w i ) | == ( __shw_at w i ) 33 == ( __shw_at w i ) 94 { = i ( __shw_past_marks w + i 1 ) } {}
    : i first i
    ~ < i n {
        : i c ( __shw_at w i )
        ? ( __shw_is_open w i ) {
            ? == c 0 { = unclosed i ^ -1 } {}
            ? & == c 93 > i first { ^ i } {}
        } {}
        = i + i 1
    }
    = unclosed n
    ^ -1
}

// The class `[ … ]` with the bytes [from, to) of `w` in it, quoted ones
// standing for themselves. `fs_match` knows no quoting: there a `]` stands for
// itself first, a `-` last, and a `!` or a `^` anywhere but first.
@ __sh_class ShWord w i from i to String out → v {
    : ~ i i ( __shw_past_marks w from )
    : ~ b neg F
    ? & < i to & ( __shw_is_open w i ) | == ( __shw_at w i ) 33 == ( __shw_at w i ) 94 { = neg T = i ( __shw_past_marks w + i 1 ) } {}
    : ~ b bracket F
    : ~ b dash F
    : ~ b bang F
    : ~ b caret F
    : String ranges ( string_new )
    : String members ( string_new )
    ~ < i to {
        : i c ( __shw_at w i )
        // A range, of bytes quoted or not round a `-` that is not.
        : i mid ( __shw_past_marks w + i 1 )
        : i up ( __shw_past_marks w + mid 1 )
        ? & & < up to == ( __shw_at w mid ) 45 ( __shw_is_open w mid ) {
            : ~ i lo c
            : ~ i hi ( __shw_at w up )
            ? & == lo 93 >= hi 93 { = bracket T = lo 94 } {}
            ? & == hi 93 <= lo 93 { = bracket T = hi 92 } {}
            ? & == lo 33 >= hi 33 { = bang T = lo 34 } {}
            ? & == lo 94 >= hi 94 { = caret T = lo 95 } {}
            ? & == lo 45 >= hi 45 { = dash T = lo 46 } {}
            ? <= lo hi { ( string_push_char ranges lo ) ( string_push_char ranges 45 ) ( string_push_char ranges hi ) } {}
            = i ( __shw_past_marks w + up 1 )
        } {
            ? == c 93 { = bracket T } {
                ? == c 45 { = dash T } {
                    ? == c 33 { = bang T } {
                        ? == c 94 { = caret T } { ( string_push_char members c ) }
                    }
                }
            }
            = i mid
        }
    }
    // (Ranges backwards leave nothing in it: no byte is that, and any is not.)
    : b none & & & ! bracket ! dash & ! bang ! caret == 0 + ( string_len ranges ) ( string_len members )
    ? & none neg {
        ( string_push_char out 63 )
        ^
    } {}
    ( string_push_char out 91 )
    ? neg { ( string_push_char out 33 ) } {}
    ? bracket { ( string_push_char out 93 ) } {
        // (nothing, or a `!` or a `^` alone: a range that holds no byte goes first)
        ? & ! neg | none & | bang caret == 0 + ( string_len ranges ) ( string_len members ) { ( string_push_str out `b-a` ) } {}
    }
    ( string_push_str out ( string_data ranges ) )
    ( string_push_str out ( string_data members ) )
    ? bang { ( string_push_char out 33 ) } {}
    ? caret { ( string_push_char out 94 ) } {}
    ? dash { ( string_push_char out 45 ) } {}
    ( string_push_char out 93 )
}

// How an unquoted byte of a word goes on in the expanded one.
@ __sh_written i q → i { ^ ? == q SHQ_BARE SHQ_WRITTEN q }

// `${NAME<op>word}` — the braced form: `src` from just past the `{` to the
// `}`, whose `$` was quoted as `q` says.
@ __sh_brace inout ShStateImpl st ShWord src i from i to ShWord acc b whole i q → v {
    : ~ i i from
    // `${#NAME}` is the length of NAME, `${#}` how many parameters there are.
    ? & < + i 1 to == ( __shw_at src i ) 35 {
        : String nm ( __sh_text_of src + i 1 to )
        ? | ( bx_streq ( string_data nm ) `@` ) ( bx_streq ( string_data nm ) `*` ) {
            ( __shw_push_str acc ( nurl_str_int ( vec_len [String] . st params ) ) q )
            ^
        } {}
        : String v ( __sh_special st ( string_data nm ) )
        ( __shw_push_str acc ( nurl_str_int ( string_len v ) ) q )
        ^
    } {}
    ~ & < i to ( __sh_is_name_char ( __shw_at src i ) == i from ) { = i + i 1 }
    // `${1}` … `${12}`, `${@}`, `${#}` and the like.
    ? == i from {
        ~ & < i to ( bx_is_digit ( __shw_at src i ) ) { = i + i 1 }
        ? & == i from < i to { = i + i 1 } {}
    } {}
    : String nm ( __sh_text_of src from i )
    : ~ b set F
    : String value ( string_new )
    ?? ( __sh_look_any st ( string_data nm ) ) {
        T v → { ( string_append value v ) = set T }
        F _ → {}
    }
    ? >= i to {
        ( __shw_push_str acc ( string_data value ) q )
        ^
    } {}
    // The operator, and the word it applies to. With a colon a variable that
    // is set to nothing counts as unset.
    : ~ i op ( __shw_at src i )
    ? == op 58 {
        = i + i 1
        = op ? < i to ( __shw_at src i ) 0
        ? == 0 ( string_len value ) { = set F } {}
    } {}
    : b cuts | == op 35 == op 37
    : b greedy & cuts & < + i 1 to == ( __shw_at src + i 1 ) op
    = i + i ? greedy 2 1
    // Quoted in a pattern is what is quoted otherwise than the `$` was: in
    // `"${x#*.}"` the star is a wildcard, in `"${x#"*"}"` it is a star.
    : ShWord rest ( __shw_new )
    ~ < i to {
        : i rq ( __shw_q src i )
        ( __shw_push rest ( __shw_at src i ) ? & cuts == rq q SHQ_BARE rq )
        = i + i 1
    }
    ? cuts {
        : String pat ( __sh_pattern ( __sh_expand_one st rest ) )
        : String cut ( __sh_strip ( string_data value ) ( string_data pat ) == op 37 greedy )
        ( __shw_push_str acc ( string_data cut ) q )
        ^
    } {}
    ? == op 43 {
        ? set { ( __shw_push_word acc ( __sh_expand_piece st rest whole ) q ) } { ( __shw_push_str acc `` q ) }
        ^
    } {}
    ? | set & & != op 45 != op 61 != op 63 {
        ( __shw_push_str acc ( string_data value ) q )
        ^
    } {}
    : ShWord repl ( __sh_expand_piece st rest | whole != op 45 )
    ? == op 63 {
        ( bx_err_at ( string_data nm ) ? > ( __shw_len repl ) 0 ( string_data ( __shw_text repl ) ) `parameter not set` )
        = . st exiting 1
        = . st exit_code 2
        ^
    } {}
    ? == op 61 { ( __sh_set st ( string_data nm ) ( string_data ( __shw_text repl ) ) ) } {}
    ( __shw_push_word acc repl q )
}

// The word of a `${x-word}`: a part of the word it stands in, in which `$@`
// ends fields when it is not `whole`.
@ __sh_expand_piece inout ShStateImpl st ShWord w b whole → ShWord {
    : ShWord last ( __shw_new )
    : ( Vec ShWord ) fields ( vec_new [ShWord] )
    ( __sh_expand_into st w last fields whole )
    ( vec_push [ShWord] fields last )
    : ShWord out ( __shw_new )
    : i n ( vec_len [ShWord] fields )
    : ~ i i 0
    ~ < i n {
        : ShWord f ( vec_at [ShWord] fields i )
        ? > i 0 { ( __shw_push out 0 SHQ_BARE ) } {}
        ( string_append . out text . f text )
        ( string_append . out mask . f mask )
        = i + i 1
    }
    ^ out
}

// The text of bytes [from, to) of a word.
@ __sh_text_of ShWord w i from i to → String {
    ^ ( string_from_slice ( string_bytes . w text ) from - to from )
}

// An expanded word put where an expansion quoted as `q` says stood: split
// and globbed where neither quotes it. Of nothing, in quotes, the mark.
@ __shw_push_word ShWord w ShWord piece i q → v {
    : i n ( __shw_len piece )
    ? & == n 0 != q SHQ_BARE { ( __shw_push w 0 q ) } {}
    : ~ i i 0
    ~ < i n {
        : i c ( __shw_at piece i )
        : i pq ( __shw_q piece i )
        : b ends & == c 0 == pq SHQ_BARE
        ( __shw_push w c ? & != q SHQ_BARE ! ends q ? == pq SHQ_WRITTEN SHQ_BARE pq )
        = i + i 1
    }
}

// `$?`, `$#`, `$$`, `$0`…, `$*`, and ordinary names; nothing for one that is
// not set.
@ __sh_special inout ShStateImpl st s name → String {
    ?? ( __sh_look_any st name ) {
        T v → { ^ v }
        F _ → { ^ ( string_new ) }
    }
}

@ __sh_look_any inout ShStateImpl st s name → ?String {
    : ( Slice u ) name_v ( slice_of_str name )
    : i n ( slice_len [u] name_v )
    ? == n 0 { ^ @ ?String { F } } {}
    : i c ( slice_byte name_v 0 )
    ? ( __sh_is_name_char c T ) { ^ ( __sh_look st name ) } {}
    ? == c 63 { ^ @ ?String { T ( string_from ( nurl_str_int . st status ) ) } } {}
    ? == c 35 { ^ @ ?String { T ( string_from ( nurl_str_int ( vec_len [String] . st params ) ) ) } } {}
    ? == c 36 { ^ @ ?String { T ( string_from ( nurl_str_int # i ( getpid ) ) ) } } {}
    ? | == c 42 == c 64 {
        ? == 0 ( vec_len [String] . st params ) { ^ @ ?String { F } } {}
        ^ @ ?String { T ( __sh_params_joined st 32 ) }
    } {}
    ? ! ( bx_is_digit c ) { ^ @ ?String { F } } {}
    : i idx ( nurl_str_to_int name )
    ? == idx 0 { ^ @ ?String { T ( string_clone . st argv0 ) } } {}
    ? > idx ( vec_len [String] . st params ) { ^ @ ?String { F } } {}
    ^ @ ?String { T ( string_from ( bx_at . st params - idx 1 ) ) }
}

// One word, expanded into `acc`; `"$@"` makes fields of its own, so completed
// ones go to `fields` and `acc` restarts. `whole`: it stays one, as the value
// of an assignment does.
@ __sh_expand_into inout ShStateImpl st ShWord w ShWord acc ( Vec ShWord ) fields b whole → v {
    : i n ( __shw_len w )
    : ~ i i 0
    // A leading unquoted `~` is $HOME.
    ? & & > n 0 == ( __shw_at w 0 ) 126 == SHQ_BARE ( __shw_q w 0 ) {
        ? | == n 1 == ( __shw_at w 1 ) 47 {
            : String home ( __sh_get st `HOME` )
            ( __shw_push_str acc ( string_data home ) SHQ_DOUBLE )
            = i 1
        } {}
    } {}
    ~ < i n {
        : i c ( __shw_at w i )
        : i q ( __shw_q w i )
        ? & != q SHQ_LIT | == c 36 == c 96 { = i ( __sh_expand_at st w i acc fields whole ) } {
            ( __shw_push acc c ( __sh_written q ) )
            = i + i 1
        }
    }
}

// The expansion that begins at `i`, a `$` or a backtick; the index past it.
@ __sh_expand_at inout ShStateImpl st ShWord w i i ShWord acc ( Vec ShWord ) fields b whole → i {
    : ( Slice u ) t ( string_bytes . w text )
    : i n ( __shw_len w )
    : i q ( __shw_q w i )
    ? == ( __shw_at w i ) 96 {
        : i end ( __sh_tick_end t i )
        // Between backticks a backslash quotes a backtick, a `$` and itself.
        : String script ( string_new )
        : ~ i k + i 1
        ~ < k - end 1 {
            : i c ( slice_byte t k )
            : i e ? < + k 1 - end 1 ( slice_byte t + k 1 ) 0
            ? & == c 92 | | == e 96 == e 36 == e 92 { = k + k 1 } {}
            ( string_push_char script ( slice_byte t k ) )
            = k + k 1
        }
        : String captured ( __sh_capture st ( string_data script ) )
        ( __shw_push_str acc ( string_data captured ) q )
        ^ end
    } {}
    // What is quoted otherwise than the `$` is no part of its name.
    : i c ? & < + i 1 n == ( __shw_q w + i 1 ) q ( __shw_at w + i 1 ) 0
    ? == c 40 {
        : i end ( __sh_paren_end t + i 1 )
        ? & & < + i 4 end == ( slice_byte t + i 2 ) 40 == ( slice_byte t - end 2 ) 41 {
            // `$(( … ))`: its text is expanded as if in double quotes.
            : ShWord body ( __shw_new )
            ( __shw_push_bytes body t + i 3 - end 2 SHQ_DOUBLE )
            : String expr ( __sh_expand_to_string st body )
            ( __shw_push_str acc ( nurl_str_int ( __sh_arith st ( string_bytes expr ) ) ) q )
            ^ end
        } {}
        : String script ( string_from_slice t + i 2 - - end 1 + i 2 )
        : String captured ( __sh_capture st ( string_data script ) )
        ( __shw_push_str acc ( string_data captured ) q )
        ^ end
    } {}
    ? == c 123 {
        : i close ( __sh_brace_end w + i 2 q )
        ? < close 0 {
            ( __shw_push acc 36 ( __sh_written q ) )
            ^ + i 1
        } {}
        // `${@}` is `$@`.
        : i c3 ( __shw_at w + i 2 )
        ? & == close + i 3 | == c3 64 == c3 42 { ( __sh_params_into st acc fields whole c3 q ) } {
            ( __sh_brace st w + i 2 close acc whole q )
        }
        ^ + close 1
    } {}
    ? ( __sh_is_name_char c T ) {
        : ~ i k + i 2
        ~ & & < k n == ( __shw_q w k ) q ( __sh_is_name_char ( __shw_at w k ) F ) { = k + k 1 }
        : String nm ( __sh_text_of w + i 1 k )
        : String v ( __sh_get st ( string_data nm ) )
        ( __shw_push_str acc ( string_data v ) q )
        ^ k
    } {}
    ? | == c 64 == c 42 {
        ( __sh_params_into st acc fields whole c q )
        ^ + i 2
    } {}
    ? | | ( bx_is_digit c ) == c 63 | == c 35 == c 36 {
        : String v ( __sh_special st ( string_data ( __sh_text_of w + i 1 + i 2 ) ) )
        ( __shw_push_str acc ( string_data v ) q )
        ^ + i 2
    } {}
    ( __shw_push acc 36 ( __sh_written q ) )
    ^ + i 1
}

// The `}` of a `${` whose `$` was quoted as `q` says, from just past the `{`;
// -1 when there is none.
@ __sh_brace_end ShWord w i from i q → i {
    : ( Slice u ) t ( string_bytes . w text )
    : i n ( __shw_len w )
    : ~ i depth 1
    : ~ i i from
    ~ < i n {
        ? != ( __shw_q w i ) q { = i + i 1 } {
            : i c ( __shw_at w i )
            // (`$\{` opens nothing: what follows the `$` is quoted as it is)
            : b joined & < + i 1 n == ( __shw_q w + i 1 ) q
            ? & joined ( __sh_opens t i 40 ) { = i ( __sh_paren_end t + i 1 ) } {
                ? == c 96 { = i ( __sh_tick_end t i ) } {
                    ? & joined ( __sh_opens t i 123 ) { = depth + depth 1 } {}
                    ? == c 125 {
                        = depth - depth 1
                        ? == depth 0 { ^ i } {}
                    } {}
                    = i + i 1
                }
            }
        }
    }
    ^ -1
}

// `$@` or `$*`, as `c` says.
@ __sh_params_into inout ShStateImpl st ShWord acc ( Vec ShWord ) fields b whole i c i q → v {
    : i np ( vec_len [String] . st params )
    ? & & == c 64 != q SHQ_BARE ! whole {
        // `"$@"`: each parameter a field, the first joined to what stands
        // before it and the last to what follows; none makes none.
        : ~ i pi 0
        ~ < pi np {
            ? > pi 0 {
                ( vec_push [ShWord] fields ( __shw_clone acc ) )
                ( __shw_clear acc )
            } {}
            ( __shw_push_str acc ( bx_at . st params pi ) q )
            = pi + pi 1
        }
        ^
    } {}
    // Unquoted, each parameter is split by itself: a bare zero byte ends a
    // field whatever $IFS is. As one text they are joined by the first byte of
    // $IFS.
    : String ifs ( __sh_ifs st )
    : i sep ? & == q SHQ_BARE ! whole 0 ? > ( string_len ifs ) 0 ( string_get ifs 0 ) -1
    : String all ( __sh_params_joined st sep )
    ( __shw_push_bytes acc ( string_bytes all ) 0 ( string_len all ) q )
}

// The whole word as one, no splitting and no globbing, with what was quoted
// still marked — what a pattern needs.
@ __sh_expand_one inout ShStateImpl st ShWord w → ShWord {
    : ShWord acc ( __shw_new )
    : ( Vec ShWord ) extra ( vec_new [ShWord] )
    ( __sh_expand_into st w acc extra T )
    ^ acc
}

// Its text alone: a redirection target, the value of an assignment, the
// subject of a `case`.
@ __sh_expand_to_string inout ShStateImpl st ShWord w → String {
    ^ ( __shw_text ( __sh_expand_one st w ) )
}

// Full expansion: substitution, then field splitting on unquoted IFS
// bytes, then globbing. The mask is what keeps the three honest.
@ __sh_expand_word inout ShStateImpl st ShWord w ( Vec String ) out → v {
    : ShWord acc ( __shw_new )
    : ( Vec ShWord ) pre ( vec_new [ShWord] )
    ( __sh_expand_into st w acc pre F )
    ( vec_push [ShWord] pre ( __shw_clone acc ) )
    : String ifs ( __sh_ifs st )
    : i np ( vec_len [ShWord] pre )
    : ~ i p 0
    ~ < p np {
        ( __sh_split ( vec_at [ShWord] pre p ) ifs out )
        = p + p 1
    }
}

// One field of `$IFS`' making after the other. White space of it ends a
// field; any other byte of it ends one too, an empty one also, unless white
// space has just done so. A field of nothing but the mark of empty quotes is
// an empty one; of nothing at all, none.
@ __sh_split ShWord field String ifs ( Vec String ) out → v {
    : i n ( __shw_len field )
    : ShWord cur ( __shw_new )
    : ~ b by_blank F
    : ~ i i 0
    ~ < i n {
        : i c ( __shw_at field i )
        : i q ( __shw_q field i )
        ? & == q SHQ_BARE | == c 0 ( __sh_in_ifs ifs c ) {
            : b open > ( __shw_len cur ) 0
            ? ( __sh_ifs_blank c ) {
                ? open { ( __sh_emit_field cur out ) = by_blank T } {}
            } {
                ? | open ! by_blank { ( __sh_emit_field cur out ) } {}
                = by_blank F
            }
            ( __shw_clear cur )
        } { ( __shw_push cur c q ) }
        = i + i 1
    }
    ? > ( __shw_len cur ) 0 { ( __sh_emit_field cur out ) } {}
}

@ __sh_ifs_blank i c → b { ^ | | == c 0 == c 32 | == c 9 == c 10 }

// For `read`: past the white space of $IFS from `at` on.
@ __sh_ifs_blanks ShWord line String ifs i at → i {
    : ~ i i at
    ~ & < i ( __shw_len line ) & ( __sh_ends_field line ifs i ) ( __sh_ifs_blank ( __shw_at line i ) ) { = i + i 1 }
    ^ i
}

@ __sh_ends_field ShWord line String ifs i i → b {
    ^ & == SHQ_BARE ( __shw_q line i ) ( __sh_in_ifs ifs ( __shw_at line i ) )
}

// …past what ends one field: white space and at most one other byte.
@ __sh_ifs_skip ShWord line String ifs i at → i {
    : i i ( __sh_ifs_blanks line ifs at )
    ? >= i ( __shw_len line ) { ^ i } {}
    ^ ? ( __sh_ends_field line ifs i ) ( __sh_ifs_blanks line ifs + i 1 ) i
}

@ __sh_field_end ShWord line String ifs i at → i {
    : ~ i i at
    ~ & < i ( __shw_len line ) ! ( __sh_ends_field line ifs i ) { = i + i 1 }
    ^ i
}

// …the end of the last variable's share: the line without the white space at
// its end, and where that is one field, without what ends it.
@ __sh_read_rest ShWord line String ifs i at → i {
    : i one ( __sh_field_end line ifs at )
    ? >= ( __sh_ifs_skip line ifs one ) ( __shw_len line ) { ^ one } {}
    : ~ i i ( __shw_len line )
    ~ & & > i at ( __sh_ends_field line ifs - i 1 ) ( __sh_ifs_blank ( __shw_at line - i 1 ) ) { = i - i 1 }
    ^ i
}

// Those of `names` that are directories, each with `slashes` after it.
@ __sh_dirs ( Vec String ) names String slashes → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ( vec_len [String] names )
    : ~ i i 0
    ~ < i n {
        : String nm ( vec_at [String] names i )
        ? ?? ( fs_stat ( string_data nm ) ) { T st → ( stat_is_dir st ) F _ → F } { ( vec_push [String] out ( string_concat ( string_clone nm ) ( string_clone slashes ) ) ) } {}
        = i + i 1
    }
    ^ out
}

// One field: globbed if it has unquoted metacharacters and matches
// something, literal otherwise — the shell's "no match, no change" rule.
@ __sh_emit_field ShWord w ( Vec String ) out → v {
    ? ( __sh_has_glob w ) {
        // (With a slash at its end it asks for directories, and names them so.)
        : String full ( __sh_pattern w )
        : ~ i n ( string_len full )
        ~ & > n 1 == ( string_get full - n 1 ) 47 { = n - n 1 }
        : String slashes ( string_substr full n - ( string_len full ) n )
        : String pat ( string_substr full 0 n )
        ?? ( fs_glob ( string_data pat ) ) {
            T found → {
                : ( Vec String ) matches ? == 0 ( string_len slashes ) found ( __sh_dirs found slashes )
                ? > ( vec_len [String] matches ) 0 {
                    ( sort_by [String] matches \ String a String b → i { ^ ( cmp_string a b ) } )
                    ( vec_append [String] out matches )
                    ^
                } {}
            }
            F _ → {}
        }
    } {}
    ( vec_push [String] out ( __shw_text w ) )
}

// ── Execution ─────────────────────────────────────────────────────

& `c` @ dup i32 fd → i32

: i SH_O_RDONLY 0
: i SH_O_WRONLY 1
: i SH_O_CREAT 64
: i SH_O_TRUNC 512
: i SH_O_APPEND 1024

// Does this machine have processes at all? Asked once, because the
// answer changes what a pipeline and a `$(…)` can mean, and a unikernel
// says no.
: ~ i g_sh_have_fork -1

@ __sh_can_fork → b {
    ? < g_sh_have_fork 0 {
        : i32 pid ( fork )
        ? < # i pid 0 { = g_sh_have_fork 0 } {
            ? == # i pid 0 { ( _exit # i32 0 ) } {}
            : i _w ( posix_wait_exit # i pid )
            = g_sh_have_fork 1
        }
    } {}
    ^ != g_sh_have_fork 0
}

@ __sh_no_processes s what → v {
    ( bx_err_at what `not available on a machine with no processes` )
}

// Save fd `fd` somewhere above 10 so the redirection can be undone.
// `fcntl(F_DUPFD)` rather than `dup`, because that is the call the
// freestanding target already carries.
@ __sh_save_fd i fd → i {
    : i32 r ( fcntl # i32 fd # i32 0 10 )
    ^ # i r
}

@ __sh_apply_redirs inout ShStateImpl st ( Vec ShRedir ) rs ( Vec i ) saved_fd ( Vec i ) saved_to → b {
    : i n ( vec_len [ShRedir] rs )
    : ~ i i 0
    : ~ b ok T
    ~ & ok < i n {
        ?? ( vec_get [ShRedir] rs i ) {
            T r → {
                : ~ i newfd -1
                ? == . r kind SHR_HEREDOC {
                    // The body has to live somewhere a descriptor can
                    // point at; a temporary file is that somewhere, and
                    // it is unlinked immediately so nothing outlives the
                    // command.
                    ?? ( fs_tempfile `` `sh-here.` ) {
                        T path → {
                            ?? ( write_file ( string_data path ) ( string_data ( __sh_expand_to_string st . r word ) ) ) {
                                T _ → {}
                                F _ → { = ok F }
                            }
                            : i32 fd ( open ( string_data path ) # i32 SH_O_RDONLY )
                            = newfd # i fd
                            ?? ( file_delete ( string_data path ) ) { T _ → {} F _ → {} }
                        }
                        F _ → {
                            ( bx_err `cannot create a temporary file for the here-document` )
                            = ok F
                        }
                    }
                } {
                    : String target ( __sh_expand_to_string st . r word )
                    ? == . r kind SHR_DUP {
                        : s t ( string_data target )
                        ? ( bx_streq t `-` ) {
                            : i32 _c ( close # i32 . r fd )
                            = newfd -2
                        } {
                            : i32 d ( fcntl # i32 ( nurl_str_to_int t ) # i32 0 10 )
                            = newfd # i d
                        }
                    } {
                        : ~ i flags SH_O_RDONLY
                        ? == . r kind SHR_OUT { = flags | | SH_O_WRONLY SH_O_CREAT SH_O_TRUNC } {}
                        ? == . r kind SHR_APPEND { = flags | | SH_O_WRONLY SH_O_CREAT SH_O_APPEND } {}
                        : i32 fd ( open ( string_data target ) # i32 flags 420 )
                        = newfd # i fd
                        ? < newfd 0 {
                            ( bx_err_at ( string_data target ) `cannot open` )
                            = ok F
                        } {}
                    }
                }
                ? & ok >= newfd 0 {
                    : i old ( __sh_save_fd . r fd )
                    ( vec_push [i] saved_fd . r fd )
                    ( vec_push [i] saved_to old )
                    ( flush )
                    : i32 d2 ( dup2 # i32 newfd # i32 . r fd )
                    ? < # i d2 0 {
                        ( __sh_no_processes `redirection` )
                        = ok F
                    } {}
                    : i32 _c ( close # i32 newfd )
                } {}
            }
            F _ → {}
        }
        = i + i 1
    }
    ^ ok
}

@ __sh_undo_redirs ( Vec i ) saved_fd ( Vec i ) saved_to → v {
    ( flush )
    : ~ i i ( vec_len [i] saved_fd )
    ~ > i 0 {
        : ~ i fd -1
        : ~ i old -1
        ?? ( vec_get [i] saved_fd - i 1 ) { T x → { = fd x } F _ → {} }
        ?? ( vec_get [i] saved_to - i 1 ) { T x → { = old x } F _ → {} }
        ? >= old 0 {
            : i32 _d ( dup2 # i32 old # i32 fd )
            : i32 _c ( close # i32 old )
        } {}
        = i - i 1
    }
}

// ── Builtins ──────────────────────────────────────────────────────

@ __sh_is_builtin s name → b {
    ^ | | | | | | | | | | | | | | | ( bx_streq name `cd` ) ( bx_streq name `exit` ) ( bx_streq name `export` ) ( bx_streq name `unset` ) ( bx_streq name `shift` ) ( bx_streq name `set` ) ( bx_streq name `read` ) ( bx_streq name `eval` ) ( bx_streq name `.` ) ( bx_streq name `source` ) ( bx_streq name `return` ) ( bx_streq name `break` ) ( bx_streq name `continue` ) ( bx_streq name `:` ) ( bx_streq name `local` ) ( bx_streq name `type` )
}

// The builtins whose assignments outlast them (POSIX, 2.14).
@ __sh_is_special s name → b {
    ^ | | | | | | | | | | | ( bx_streq name `:` ) ( bx_streq name `.` ) ( bx_streq name `source` ) ( bx_streq name `break` ) ( bx_streq name `continue` ) ( bx_streq name `eval` ) ( bx_streq name `exit` ) ( bx_streq name `export` ) ( bx_streq name `return` ) ( bx_streq name `set` ) ( bx_streq name `shift` ) ( bx_streq name `unset` )
}

@ __sh_builtin inout ShStateImpl st ( Vec String ) argv → i {
    : s name ( bx_at argv 0 )
    : i n ( vec_len [String] argv )
    ? ( bx_streq name `:` ) { ^ 0 } {}
    ? ( bx_streq name `cd` ) {
        : ~ String dest ( string_new )
        ? > n 1 { ( string_push_str dest ( bx_at argv 1 ) ) } {
            : String home ( __sh_get st `HOME` )
            ( string_append dest home )
        }
        ? == ( string_len dest ) 0 {
            ^ 0
        } {}
        // `cd -` returns to $OLDPWD, and says where it went.
        : ~ b announce F
        ? ( bx_streq ( string_data dest ) `-` ) {
            : String old ( __sh_get st `OLDPWD` )
            ( string_clear dest )
            ( string_append dest old )
            = announce T
        } {}
        : ~ String before ( string_new )
        ?? ( env_cwd ) {
            T c → {
                = before c
            }
            F _ → {}
        }
        ?? ( env_chdir ( string_data dest ) ) {
            T _ → {
                ( __sh_set st `OLDPWD` ( string_data before ) )
                ?? ( env_cwd ) {
                    T c2 → {
                        ( __sh_set st `PWD` ( string_data c2 ) )
                        ? announce {
                            ( nurl_print ( string_data c2 ) )
                            ( nurl_print `\n` )
                        } {}
                    }
                    F _ → {}
                }
                ^ 0
            }
            F e → {
                ( bx_err_at ( string_data dest ) ( bx_ioerr e ) )
                ^ 1
            }
        }
    } {}
    ? ( bx_streq name `exit` ) {
        = . st exiting 1
        = . st exit_code ? > n 1 ( nurl_str_to_int ( bx_at argv 1 ) ) . st status
        ^ . st exit_code
    } {}
    ? ( bx_streq name `export` ) {
        : ~ i i 1
        ~ < i n {
            : s a ( bx_at argv i )
            : i eq ( nurl_str_find a `=` )
            ? > eq 0 {
                : s nm ( nurl_str_slice a 0 eq )
                : s val ( nurl_str_slice a + eq 1 - ( nurl_str_len a ) + eq 1 )
                ( __sh_mark . st exported nm T )
                ( __sh_set st nm val )
            } {
                // (one that is not set yet goes into the environment once it is)
                ( __sh_mark . st exported a T )
                ?? ( __sh_look st a ) { T v → { ( __sh_set st a ( string_data v ) ) } F _ → {} }
            }
            = i + i 1
        }
        ^ 0
    } {}
    ? ( bx_streq name `unset` ) {
        : ~ i i 1
        ~ < i n {
            ( __sh_unset st ( bx_at argv i ) )
            = i + i 1
        }
        ^ 0
    } {}
    ? ( bx_streq name `shift` ) {
        : i by ? > n 1 ( nurl_str_to_int ( bx_at argv 1 ) ) 1
        : ~ i k 0
        ~ & < k by > ( vec_len [String] . st params ) 0 {
            ( vec_remove [String] . st params 0 )
            = k + k 1
        }
        ^ 0
    } {}
    ? ( bx_streq name `set` ) {
        ? > n 1 {
            ( vec_clear [String] . st params )
            : ~ i i 1
            // `set --` ends the option list; nothing here takes options.
            ? ( bx_streq ( bx_at argv 1 ) `--` ) { = i 2 } {}
            ~ < i n {
                ( vec_push [String] . st params ( string_from ( bx_at argv i ) ) )
                = i + i 1
            }
        } {
            // By name, each as a script could read it back.
            : String out ( string_new )
            : ( Vec String ) names ( map_keys [String String] . st vars )
            ( sort_by [String] names \ String a String b → i { ^ ( cmp_string a b ) } )
            : i vn ( vec_len [String] names )
            : ~ i i 0
            ~ < i vn {
                : s nm ( bx_at names i )
                ( string_push_str out nm )
                ( string_push_str out `='` )
                : String v ( __sh_get st nm )
                ( string_append out ( string_replace v `'` `'\\''` ) )
                ( string_push_str out `'\n` )
                = i + i 1
            }
            ( bx_write out )
        }
        ^ 0
    } {}
    ? ( bx_streq name `read` ) {
        // `-r`: a backslash is a byte like any other. Without it, it takes
        // the byte after it as it is and joins a line to the next.
        : b raw & > n 1 ( bx_streq ( bx_at argv 1 ) `-r` )
        : i first ? raw 2 1
        : ~ b eof F
        : ShWord line ( __shw_new )
        : ~ b more T
        ~ more {
            = more F
            : String l ( read_line )
            = eof & == ( string_len l ) 0 ( stdin_eof )
            : ( Slice u ) lv ( string_bytes l )
            : i ln ( string_len l )
            : ~ i k 0
            ~ < k ln {
                ? & ! raw == ( slice_byte lv k ) 92 {
                    ? < + k 1 ln { ( __shw_push line ( slice_byte lv + k 1 ) SHQ_LIT ) } { = more ! eof }
                    = k + k 2
                } {
                    ( __shw_push line ( slice_byte lv k ) SHQ_BARE )
                    = k + k 1
                }
            }
        }
        ? <= n first { ( __sh_set st `REPLY` ( string_data . line text ) ) } {
            // Fields go to the named variables, the last one taking
            // whatever is left — POSIX's rule.
            : String ifs ( __sh_ifs st )
            : ~ i at_ ( __sh_ifs_blanks line ifs 0 )
            : ~ i vi first
            ~ < vi n {
                : i end ? == vi - n 1 ( __sh_read_rest line ifs at_ ) ( __sh_field_end line ifs at_ )
                : String val ( string_from_slice ( string_bytes . line text ) at_ - end at_ )
                ( __sh_set st ( bx_at argv vi ) ( string_data val ) )
                = at_ ( __sh_ifs_skip line ifs end )
                = vi + vi 1
            }
        }
        ^ ? eof 1 0
    } {}
    ? ( bx_streq name `eval` ) {
        : String script ( string_new )
        : ~ i i 1
        ~ < i n {
            ? > i 1 { ( string_push_char script 32 ) } {}
            ( string_push_str script ( bx_at argv i ) )
            = i + i 1
        }
        : i r ( __sh_run_string st ( string_data script ) )
        ^ r
    } {}
    ? | ( bx_streq name `.` ) ( bx_streq name `source` ) {
        ? < n 2 {
            ( bx_err `. needs a file` )
            ^ 1
        } {}
        ?? ( read_file ( bx_at argv 1 ) ) {
            T text → {
                : i r ( __sh_run_string st ( string_data text ) )
                ^ r
            }
            F e → {
                ( bx_err_at ( bx_at argv 1 ) ( bx_ioerr e ) )
                ^ 1
            }
        }
    } {}
    ? ( bx_streq name `return` ) {
        = . st returning 1
        ^ ? > n 1 ( nurl_str_to_int ( bx_at argv 1 ) ) . st status
    } {}
    ? ( bx_streq name `break` ) {
        = . st brk ? > n 1 ( nurl_str_to_int ( bx_at argv 1 ) ) 1
        ^ 0
    } {}
    ? ( bx_streq name `continue` ) {
        = . st cont ? > n 1 ( nurl_str_to_int ( bx_at argv 1 ) ) 1
        ^ 0
    } {}
    ? ( bx_streq name `local` ) {
        // No scoping yet: `local x=1` sets it, which is the behaviour a
        // script depends on; the scope it does not get is documented
        // rather than faked.
        : ~ i i 1
        ~ < i n {
            : s a ( bx_at argv i )
            : i eq ( nurl_str_find a `=` )
            ? > eq 0 {
                ( __sh_set st ( nurl_str_slice a 0 eq ) ( nurl_str_slice a + eq 1 - ( nurl_str_len a ) + eq 1 ) )
            } { ( __sh_set st a `` ) }
            = i + i 1
        }
        ^ 0
    } {}
    ? ( bx_streq name `type` ) {
        : ~ i rc 0
        : ~ i i 1
        ~ < i n {
            : s a ( bx_at argv i )
            ( nurl_print a )
            ? ?? ( __sh_func st a ) { T _ → T F _ → F } { ( nurl_print ` is a function\n` ) } {
                ? ( __sh_is_builtin a ) { ( nurl_print ` is a shell builtin\n` ) } {
                    ? ( bx_is_applet a ) { ( nurl_print ` is a nurlbox applet\n` ) } {
                        ( nurl_print `: not found\n` )
                        = rc 127
                    }
                }
            }
            = i + i 1
        }
        ^ rc
    } {}
    ^ 0
}

// ── Running commands ──────────────────────────────────────────────

// A function body, with `$1…` swapped for the call's arguments and put
// back afterwards.
@ __sh_call_func inout ShStateImpl st ( Rc ( Vec ShNode ) ) tree i body ( Vec String ) argv → i {
    : ( Vec String ) saved ( mem_replace [( Vec String )] . st params ( __sh_args argv ) )
    : i rc ( __sh_exec st tree body )
    = . st returning 0
    = . st params saved
    ^ rc
}

// What stands after the name of a command.
@ __sh_args ( Vec String ) argv → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ( vec_len [String] argv )
    : ~ i k 1
    ~ < k n {
        ( vec_push [String] out ( string_from ( bx_at argv k ) ) )
        = k + k 1
    }
    ^ out
}

// An external program: fork, exec, wait. A machine with no processes
// says so rather than reporting "not found" about a program that is
// right there.
@ __sh_exec_external ( Vec String ) argv → i {
    ? ! ( __sh_can_fork ) {
        ( __sh_no_processes ( bx_at argv 0 ) )
        ^ 127
    } {}
    ( flush )
    : i32 pid ( fork )
    ? == # i pid 0 {
        : i _e ( posix_execvp argv 0 )
        ( nurl_eprint ( bx_at argv 0 ) )
        ( nurl_eprint `: not found\n` )
        ( _exit # i32 127 )
        ^ 127
    } {}
    ? < # i pid 0 { ^ 127 } {}
    ^ ( posix_wait_exit # i pid )
}

// What a name was before a command was given its own value of it.
: ShLent {
    String name
    ? String var
    ? String env
    b exported
}

@ __sh_lend inout ShStateImpl st s name s value → ShLent {
    : ShLent was @ ShLent {
        ( string_from name )
        ?? ( __sh_var st name ) { T v → @ ?String { T ( string_clone v ) } F _ → @ ?String { F } }
        ?? ( env_get name ) { T v → @ ?String { T v } F _ → @ ?String { F } }
        ( __sh_is_exported st name )
    }
    ( __sh_mark . st exported name T )
    ( __sh_set st name value )
    ^ was
}

@ __sh_give_back inout ShStateImpl st ShLent was → v {
    : s name ( string_data . was name )
    ( __sh_unset st name )
    ?? . was var { T v → { ( __sh_set st name ( string_data v ) ) } F _ → {} }
    ?? . was env { T v → { ?? ( env_set name ( string_data v ) ) { T _ → {} F _ → {} } } F _ → {} }
    ? . was exported { ( __sh_mark . st exported name T ) } {}
}

@ __sh_exec_simple inout ShStateImpl st ( Rc ( Vec ShNode ) ) arena i idx → i {
    : ~ i rc 0
    ?? ( vec_get [ShNode] ( rc_get [( Vec ShNode )] arena ) idx ) {
        F _ → { ^ 0 }
        T n → {
            : ( Vec String ) argv ( vec_new [String] )
            : ( Vec String ) assigns ( vec_new [String] )
            : i wn ( vec_len [ShWord] . n words )
            : ~ b in_prefix T
            : ~ i i 0
            ~ < i wn {
                ?? ( vec_get [ShWord] . n words i ) {
                    T w → {
                        ? & in_prefix ( __sh_is_assign w ) {
                            : String flat ( __sh_expand_to_string st w )
                            ( vec_push [String] assigns flat )
                        } {
                            = in_prefix F
                            ( __sh_expand_word st w argv )
                        }
                    }
                    F _ → {}
                }
                = i + i 1
            }
            : i argc ( vec_len [String] argv )
            ? == argc 0 {
                // Assignments with no command set the shell's variables
                // for good; with a command they are that command's
                // environment only.
                : i an ( vec_len [String] assigns )
                : ~ i k 0
                ~ < k an {
                    : s a ( bx_at assigns k )
                    : i eq ( nurl_str_find a `=` )
                    ? > eq 0 {
                        ( __sh_set st ( nurl_str_slice a 0 eq ) ( nurl_str_slice a + eq 1 - ( nurl_str_len a ) + eq 1 ) )
                    } {}
                    = k + k 1
                }
                ^ 0
            } {}
            : ( Vec i ) saved_fd ( vec_new [i] )
            : ( Vec i ) saved_to ( vec_new [i] )
            ? ( __sh_apply_redirs st . n redirs saved_fd saved_to ) {
                // A command's assignments are its own: for as long as it runs
                // they are the shell's variables (`IFS=: read a b`) and in the
                // environment it sees. Those of a special builtin stay, in the
                // environment where they are exported.
                : s cmd ( bx_at argv 0 )
                : b stay & ( __sh_is_special cmd ) ?? ( __sh_func st cmd ) { T _f → F F _ → T }
                : ( Vec ShLent ) lent ( vec_new [ShLent] )
                : i an ( vec_len [String] assigns )
                : ~ i k 0
                ~ < k an {
                    : s a ( bx_at assigns k )
                    : i eq ( nurl_str_find a `=` )
                    ? > eq 0 {
                        : String to ( string_from ( nurl_str_slice a 0 eq ) )
                        : String val ( string_from ( nurl_str_slice a + eq 1 - ( nurl_str_len a ) + eq 1 ) )
                        ? stay { ( __sh_set st ( string_data to ) ( string_data val ) ) } {
                            ( vec_push [ShLent] lent ( __sh_lend st ( string_data to ) ( string_data val ) ) )
                        }
                    } {}
                    = k + k 1
                }
                ?? ( __sh_func st cmd ) {
                    T f → { = rc ( __sh_call_func st . f tree . f body argv ) }
                    F _ → {
                        ? ( __sh_is_builtin cmd ) {
                            = rc ( __sh_builtin st argv )
                        } {
                            ? ( bx_is_applet cmd ) {
                                // In-process: no fork needed, which is what
                                // makes this shell work on a unikernel.
                                = rc ( bx_dispatch cmd argv )
                                ( bx_set_name `sh` )
                            } { = rc ( __sh_exec_external argv ) }
                        }
                    }
                }
                ( flush )
                : ~ i back ( vec_len [ShLent] lent )
                ~ > back 0 {
                    = back - back 1
                    ( __sh_give_back st ( vec_at [ShLent] lent back ) )
                }
            } { = rc 1 }
            ( __sh_undo_redirs saved_fd saved_to )
        }
    }
    = . st status rc
    ^ rc
}

// One pipeline stage in a child, with its ends already chosen.
@ __sh_stage inout ShStateImpl st ( Rc ( Vec ShNode ) ) arena i idx i in_fd i out_fd → i32 {
    ( flush )
    : i32 pid ( fork )
    ? == # i pid 0 {
        ? >= in_fd 0 {
            : i32 _a ( dup2 # i32 in_fd # i32 0 )
            : i32 _b ( close # i32 in_fd )
        } {}
        ? >= out_fd 0 {
            : i32 _c ( dup2 # i32 out_fd # i32 1 )
            : i32 _d ( close # i32 out_fd )
        } {}
        : i rc ( __sh_exec st arena idx )
        ( flush )
        ( _exit # i32 rc )
    } {}
    ^ pid
}

// A pipeline on a machine with no processes: each stage runs to
// completion with its output in a temporary file, and the next stage
// reads that file. It is NOT a pipeline — there is no concurrency and
// the buffering is unbounded — but it is what a shell without processes
// can honestly do, and it is what makes `seq 3 | wc -l` answer on a
// unikernel instead of refusing. A stage that never terminates will
// never hand anything on; a real pipeline would have streamed it.
@ __sh_pipe_sequential inout ShStateImpl st ( Rc ( Vec ShNode ) ) arena i idx i stages → i {
    : ~ i rc 0
    ?? ( vec_get [ShNode] ( rc_get [( Vec ShNode )] arena ) idx ) {
        F _ → { ^ 1 }
        T n → {
            : ~ String carry ( string_new )
            : ~ b have_carry F
            : ~ i s 0
            ~ < s stages {
                : ~ i node -1
                ?? ( vec_get [i] . n kids s ) { T k → { = node k } F _ → {} }
                : b last == s - stages 1
                : ~ i in_saved -1
                : ~ String in_path ( string_new )
                ? have_carry {
                    ?? ( fs_tempfile `` `sh-pipe-in.` ) {
                        T p → {
                            ?? ( write_file ( string_data p ) ( string_data carry ) ) { T _ → {} F _ → {} }
                            : i32 fd ( open ( string_data p ) # i32 SH_O_RDONLY )
                            ? >= # i fd 0 {
                                ( flush )
                                = in_saved ( __sh_save_fd 0 )
                                : i32 _d ( dup2 fd # i32 0 )
                                : i32 _c ( close fd )
                            } {}
                            ( string_clear in_path )
                            ( string_append in_path p )
                        }
                        F _ → {
                            ( bx_err `a pipeline needs somewhere writable, and this machine has nowhere` )
                            = rc 1
                            = s stages
                        }
                    }
                } {}
                ? == rc 0 {
                    ? last {
                        = rc ( __sh_exec st arena node )
                    } {
                        : String captured ( string_new )
                        ?? ( fs_tempfile `` `sh-pipe-out.` ) {
                            T p → {
                                : i32 fd ( open ( string_data p ) # i32 | | SH_O_WRONLY SH_O_CREAT SH_O_TRUNC 420 )
                                ? >= # i fd 0 {
                                    ( flush )
                                    : i saved ( __sh_save_fd 1 )
                                    : i32 _d ( dup2 fd # i32 1 )
                                    : i32 _c ( close fd )
                                    = rc ( __sh_exec st arena node )
                                    ( flush )
                                    ? >= saved 0 {
                                        : i32 _d2 ( dup2 # i32 saved # i32 1 )
                                        : i32 _c2 ( close # i32 saved )
                                    } {}
                                } { = rc ( __sh_exec st arena node ) }
                                ?? ( read_file ( string_data p ) ) {
                                    T text → {
                                        ( string_append captured text )
                                    }
                                    F _ → {}
                                }
                                ?? ( file_delete ( string_data p ) ) { T _ → {} F _ → {} }
                            }
                            F _ → {
                                ( bx_err `a pipeline needs somewhere writable, and this machine has nowhere` )
                                = rc 1
                                = s stages
                            }
                        }
                        = carry captured
                        = have_carry T
                    }
                } {}
                ? >= in_saved 0 {
                    ( flush )
                    : i32 _r ( dup2 # i32 in_saved # i32 0 )
                    : i32 _rc ( close # i32 in_saved )
                } {}
                ? > ( string_len in_path ) 0 {
                    ?? ( file_delete ( string_data in_path ) ) { T _ → {} F _ → {} }
                } {}
                = s + s 1
            }
        }
    }
    = . st status rc
    ^ rc
}

@ __sh_exec_pipe inout ShStateImpl st ( Rc ( Vec ShNode ) ) arena i idx → i {
    : ~ i rc 0
    ?? ( vec_get [ShNode] ( rc_get [( Vec ShNode )] arena ) idx ) {
        F _ → { ^ 0 }
        T n → {
            : i stages ( vec_len [i] . n kids )
            ? <= stages 1 {
                ?? ( vec_get [i] . n kids 0 ) {
                    T k → { ^ ( __sh_exec st arena k ) }
                    F _ → { ^ 0 }
                }
            } {}
            ? ! ( __sh_can_fork ) { ^ ( __sh_pipe_sequential st arena idx stages ) } {}
            : ( Vec i ) pids ( vec_new [i] )
            : ~ i prev_read -1
            : ~ i s 0
            ~ < s stages {
                : ~ i wfd -1
                : ~ i rfd -1
                ? < s - stages 1 {
                    ?? ( posix_pipe ) {
                        T pp → { = rfd . pp rd = wfd . pp wr }
                        F → {
                            ( bx_err `cannot create a pipe` )
                            = s stages
                        }
                    }
                } {}
                : ~ i node -1
                ?? ( vec_get [i] . n kids s ) { T k → { = node k } F _ → {} }
                ? >= node 0 {
                    : i32 pid ( __sh_stage st arena node prev_read wfd )
                    ( vec_push [i] pids # i pid )
                } {}
                ? >= prev_read 0 { : i32 _c ( close # i32 prev_read ) } {}
                ? >= wfd 0 { : i32 _c2 ( close # i32 wfd ) } {}
                = prev_read rfd
                = s + s 1
            }
            : i np ( vec_len [i] pids )
            : ~ i k 0
            ~ < k np {
                ?? ( vec_get [i] pids k ) {
                    T pid → {
                        : i st_k ( posix_wait_exit pid )
                        // A pipeline's status is its LAST stage's.
                        ? == k - np 1 { = rc st_k } {}
                    }
                    F _ → {}
                }
                = k + k 1
            }
        }
    }
    = . st status rc
    ^ rc
}

// `pipe(2)` writes two 32-bit ints into the buffer it is given.
@ __le32_at ( Slice u ) buf i off → i { ^ ( slice_u32_le buf off ) }

@ __sh_exec inout ShStateImpl st ( Rc ( Vec ShNode ) ) arena i idx → i {
    ? < idx 0 { ^ 0 } {}
    ? != 0 . st exiting { ^ . st exit_code } {}
    : ~ i rc 0
    ?? ( vec_get [ShNode] ( rc_get [( Vec ShNode )] arena ) idx ) {
        F _ → { ^ 0 }
        T n → {
            : i k . n kind
            ? == k SH_SIMPLE { = rc ( __sh_exec_simple st arena idx ) } {
                ? == k SH_PIPE { = rc ( __sh_exec_pipe st arena idx ) } {
                    ? == k SH_SEQ {
                        : i cnt ( vec_len [i] . n kids )
                        : ~ i i 0
                        ~ < i cnt {
                            ?? ( vec_get [i] . n kids i ) {
                                T child → { = rc ( __sh_exec st arena child ) }
                                F _ → {}
                            }
                            ? | | != 0 . st exiting | != 0 . st brk != 0 . st cont != 0 . st returning { = i cnt } { = i + i 1 }
                        }
                    } {
                        ? == k SH_AND {
                            = rc ( __sh_exec st arena . n a )
                            ? == rc 0 { = rc ( __sh_exec st arena . n b ) } {}
                        } {
                            ? == k SH_OR {
                                = rc ( __sh_exec st arena . n a )
                                ? != rc 0 { = rc ( __sh_exec st arena . n b ) } {}
                            } {
                                ? == k SH_NOT {
                                    = rc ? == ( __sh_exec st arena . n a ) 0 1 0
                                    = . st status rc
                                } {
                                    ? == k SH_IF {
                                        ? == ( __sh_exec st arena . n a ) 0 {
                                            = rc ( __sh_exec st arena . n b )
                                        } { = rc ? >= . n c 0 ( __sh_exec st arena . n c ) 0 }
                                    } {
                                        ? | == k SH_WHILE == k SH_UNTIL {
                                            : ~ b go T
                                            ~ go {
                                                : i cond ( __sh_exec st arena . n a )
                                                : b enter ? == k SH_WHILE == cond 0 != cond 0
                                                ? & enter == 0 . st exiting {
                                                    = rc ( __sh_exec st arena . n b )
                                                    ? != 0 . st brk {
                                                        = . st brk - . st brk 1
                                                        = go F
                                                    } {}
                                                    ? != 0 . st cont { = . st cont - . st cont 1 } {}
                                                    ? != 0 . st returning { = go F } {}
                                                } { = go F }
                                            }
                                        } {
                                            ? == k SH_FOR {
                                                : ( Vec String ) items ( vec_new [String] )
                                                ? == . n c 0 {
                                                    : i pn ( vec_len [String] . st params )
                                                    : ~ i p 0
                                                    ~ < p pn {
                                                        ( vec_push [String] items ( string_from ( bx_at . st params p ) ) )
                                                        = p + p 1
                                                    }
                                                } {
                                                    : i wn ( vec_len [ShWord] . n words )
                                                    : ~ i w 0
                                                    ~ < w wn {
                                                        ?? ( vec_get [ShWord] . n words w ) {
                                                            T word → { ( __sh_expand_word st word items ) }
                                                            F _ → {}
                                                        }
                                                        = w + w 1
                                                    }
                                                }
                                                : i cnt ( vec_len [String] items )
                                                : ~ i i 0
                                                ~ < i cnt {
                                                    ( __sh_set st ( string_data . n text ) ( bx_at items i ) )
                                                    = rc ( __sh_exec st arena . n a )
                                                    ? != 0 . st brk {
                                                        = . st brk - . st brk 1
                                                        = i cnt
                                                    } {
                                                        ? != 0 . st cont { = . st cont - . st cont 1 } {}
                                                        ? | != 0 . st returning != 0 . st exiting { = i cnt } { = i + i 1 }
                                                    }
                                                }
                                            } {
                                                ? == k SH_CASE {
                                                    : ~ String subject ( string_new )
                                                    ?? ( vec_get [ShWord] . n words 0 ) {
                                                        T w → {
                                                            = subject ( __sh_expand_to_string st w )
                                                        }
                                                        F _ → {}
                                                    }
                                                    : i arms ( vec_len [i] . n kids )
                                                    : ~ i i 0
                                                    : ~ b matched F
                                                    ~ & ! matched < i arms {
                                                        ?? ( vec_get [ShWord] . n words + i 1 ) {
                                                            T pw → {
                                                                = matched ( __sh_case_hit st pw ( string_data subject ) )
                                                                ? matched {
                                                                    ?? ( vec_get [i] . n kids i ) {
                                                                        T body → { = rc ( __sh_exec st arena body ) }
                                                                        F _ → {}
                                                                    }
                                                                } {}
                                                            }
                                                            F _ → {}
                                                        }
                                                        = i + i 1
                                                    }
                                                } {
                                                    ? == k SH_GROUP { = rc ( __sh_exec st arena . n a ) } {
                                                        ? == k SH_SUBSHELL {
                                                            // A subshell is a separate PROCESS — that is the whole
                                                            // difference between `( … )` and `{ … }`, and it is why
                                                            // an assignment inside one does not reach the parent.
                                                            // A machine with no processes cannot have one, so it
                                                            // runs the body here and says so rather than pretending
                                                            // the isolation happened.
                                                            ? ( __sh_can_fork ) {
                                                                ( flush )
                                                                : i32 pid ( fork )
                                                                ? == # i pid 0 {
                                                                    : i r2 ( __sh_exec st arena . n a )
                                                                    ( flush )
                                                                    ( _exit # i32 r2 )
                                                                } {}
                                                                ? < # i pid 0 { = rc ( __sh_exec st arena . n a ) } {
                                                                    = rc ( posix_wait_exit # i pid )
                                                                }
                                                            } {
                                                                ( __sh_no_processes `a subshell` )
                                                                = rc ( __sh_exec st arena . n a )
                                                            }
                                                        } {
                                                            ? == k SH_FUNC {
                                                                : ?ShFunc _old ( map_set [String ShFunc] . st funcs ( string_clone . n text ) @ ShFunc { ( rc_clone [( Vec ShNode )] arena ) . n a } \ String k → i { ^ ( __sh_hash k ) } \ String a String b → b { ^ ( __sh_same a b ) } )
                                                                = rc 0
                                                            } {
                                                                ? == k SH_BACKGROUND {
                                                                    ? ! ( __sh_can_fork ) {
                                                                        ( __sh_no_processes `a background job` )
                                                                        = rc 1
                                                                    } {
                                                                        ( flush )
                                                                        : i32 pid ( fork )
                                                                        ? == # i pid 0 {
                                                                            : i r2 ( __sh_exec st arena . n a )
                                                                            ( flush )
                                                                            ( _exit # i32 r2 )
                                                                        } {}
                                                                        ( nurl_print `[1] ` )
                                                                        ( nurl_print ( nurl_str_int # i pid ) )
                                                                        ( nurl_print `\n` )
                                                                        = rc 0
                                                                    }
                                                                } { = rc 0 } } } } } } } } } } } } } }
        }
    }
    ? != ( __sh_node_kind arena idx ) SH_SIMPLE { = . st status rc } {}
    ^ rc
}

// Does one of the arm's patterns, a zero byte between each two, take
// `subject`?
@ __sh_case_hit inout ShStateImpl st ShWord pats s subject → b {
    : i n ( __shw_len pats )
    : ~ i from 0
    ~ <= from n {
        : ShWord one ( __shw_new )
        : ~ i k from
        ~ & < k n ! & == 0 ( __shw_at pats k ) == SHQ_BARE ( __shw_q pats k ) {
            ( __shw_push one ( __shw_at pats k ) ( __shw_q pats k ) )
            = k + k 1
        }
        : String pat ( __sh_pattern ( __sh_expand_one st one ) )
        ? ( fs_match ( string_data pat ) subject ) { ^ T } {}
        = from + k 1
    }
    ^ F
}

@ __sh_node_kind ( Rc ( Vec ShNode ) ) arena i idx → i {
    ?? ( vec_get [ShNode] ( rc_get [( Vec ShNode )] arena ) idx ) {
        T n → { ^ . n kind }
        F _ → { ^ -1 }
    }
}

// ── Driving a script ──────────────────────────────────────────────

@ __sh_run_string inout ShStateImpl st s script → i {
    : ( Vec ShTok ) toks ( vec_new [ShTok] )
    : ( Vec ShWord ) bodies ( vec_new [ShWord] )
    : ~ i rc 0
    ? ! ( __sh_lex script toks bodies ) { = rc 2 } {
        : ( Vec ShNode ) arena ( vec_new [ShNode] )
        : i saved_pos g_sh_pos
        : i saved_here g_sh_here
        : b saved_err g_sh_perr
        = g_sh_pos 0
        = g_sh_here 0
        = g_sh_perr F
        : i root ( __sh_parse_list arena toks bodies )
        ? g_sh_perr { = rc 2 } {
            : ( Rc ( Vec ShNode ) ) tree ( rc_new [( Vec ShNode )] arena )
            = rc ( __sh_exec st tree root )
        }
        = g_sh_pos saved_pos
        = g_sh_here saved_here
        = g_sh_perr saved_err
    }
    ^ rc
}

// `$(…)`: the script runs in a child with stdout on a pipe, and the
// trailing newlines come off the result — both of those are what makes
// `x=$(pwd)` behave.
@ __sh_capture inout ShStateImpl st s script → String {
    : String out ( string_new )
    ? ! ( __sh_can_fork ) {
        // No processes: run it HERE with stdout pointed at a temporary
        // file, then read the file back. That needs somewhere writable
        // to put the file, which a machine with only a read-only image
        // does not have — and then it says so rather than returning an
        // empty string that looks like a command producing no output.
        ?? ( fs_tempfile `` `sh-cap.` ) {
            F _ → {
                ( bx_err `command substitution needs somewhere writable, and this machine has nowhere` )
                ^ out
            }
            T path → {
                : i32 fd ( open ( string_data path ) # i32 | | SH_O_WRONLY SH_O_CREAT SH_O_TRUNC 420 )
                ? < # i fd 0 {
                    ( bx_err_at ( string_data path ) `cannot open` )
                    ^ out
                } {}
                ( flush )
                : i saved ( __sh_save_fd 1 )
                : i32 _d ( dup2 fd # i32 1 )
                : i32 _c ( close fd )
                : i rc ( __sh_run_string st script )
                ( flush )
                ? >= saved 0 {
                    : i32 _d2 ( dup2 # i32 saved # i32 1 )
                    : i32 _c2 ( close # i32 saved )
                } {}
                = . st status rc
                ?? ( read_file ( string_data path ) ) {
                    T text → {
                        ( string_append out text )
                    }
                    F _ → {}
                }
                ?? ( file_delete ( string_data path ) ) { T _ → {} F _ → {} }
                : ~ i tn ( string_len out )
                ~ & > tn 0 == ( string_get out - tn 1 ) 10 { = tn - tn 1 }
                : String trimmed0 ( string_substr out 0 tn )
                ^ trimmed0
            }
        }
    } {}
    : ~ i rfd -1
    : ~ i wfd -1
    ?? ( posix_pipe ) {
        T pp → { = rfd . pp rd = wfd . pp wr }
        F → { ^ out }
    }
    ( flush )
    : i32 pid ( fork )
    ? == # i pid 0 {
        : i32 _c ( close # i32 rfd )
        : i32 _d ( dup2 # i32 wfd # i32 1 )
        : i32 _e ( close # i32 wfd )
        : i rc ( __sh_run_string st script )
        ( flush )
        ( _exit # i32 rc )
    } {}
    : i32 _c2 ( close # i32 wfd )
    : ( Vec u ) got_v ( vec_new [u] )
    ~ > ( posix_read_append rfd got_v 4096 ) 0 {}
    ( string_push_window out ( slice_from_vec [u] got_v ) 0 ( vec_len [u] got_v ) )
    : i32 _c3 ( close # i32 rfd )
    = . st status ( posix_wait_exit # i pid )
    : ~ i n ( string_len out )
    ~ & > n 0 == ( string_get out - n 1 ) 10 { = n - n 1 }
    : String trimmed ( string_substr out 0 n )
    ^ trimmed
}

// ── The applet ────────────────────────────────────────────────────

@ __sh_interactive inout ShStateImpl st → i {
    : ~ String line ( string_new )
    ~ == 0 . st exiting {
        ( nurl_print `$ ` )
        ( flush )
        = line ( read_line )
        ? & == ( string_len line ) 0 ( stdin_eof ) { = . st exiting 1 } {
            ? > ( string_len line ) 0 {
                : i _r ( __sh_run_string st ( string_data line ) )
            } {}
        }
    }
    ^ . st exit_code
}

// How many shells run in this process, one in the other.
: ~ i g_sh_running 0

// A shell that another one runs in its own process has an environment and a
// directory of its own, as it would in a process of its own: what it found is
// put back behind it.
@ ap_sh ( Vec String ) argv → i {
    ? == g_sh_running 0 {
        = g_sh_running 1
        : i rc ( __sh_main argv )
        = g_sh_running 0
        ^ rc
    } {}
    : ( Vec String ) found ( env_list )
    : ?String dir ?? ( env_cwd ) { T d → @ ?String { T d } F _ → @ ?String { F } }
    = g_sh_running + g_sh_running 1
    : i rc ( __sh_main argv )
    = g_sh_running - g_sh_running 1
    ( __sh_env_back found )
    ?? dir { T d → { ?? ( env_chdir ( string_data d ) ) { T _ → {} F _ → {} } } F → {} }
    ^ rc
}

// The environment as `found` has it, every entry `NAME=value`.
@ __sh_env_back ( Vec String ) found → v {
    : ( HashMap String i ) had ( map_new [String i] )
    : ~ i k 0
    ~ < k ( vec_len [String] found ) {
        ( __sh_mark had ( string_data ( vec_at [String] found k ) ) T )
        = k + k 1
    }
    // What is there now and was not so before goes, and what was is set again.
    : ( Vec String ) now ( env_list )
    = k 0
    ~ < k ( vec_len [String] now ) {
        : String e ( vec_at [String] now k )
        ? ! ( __sh_mark_of had ( string_data e ) ) {
            ?? ( env_unset ( nurl_str_slice ( string_data e ) 0 ( nurl_str_find ( string_data e ) `=` ) ) ) { T _ → {} F _ → {} }
        } { ( __sh_mark had ( string_data e ) F ) }
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [String] found ) {
        : s e ( string_data ( vec_at [String] found k ) )
        : i eq ( nurl_str_find e `=` )
        ? & > eq 0 ( __sh_mark_of had e ) {
            ?? ( env_set ( nurl_str_slice e 0 eq ) ( nurl_str_slice e + eq 1 - ( nurl_str_len e ) + eq 1 ) ) { T _ → {} F _ → {} }
        } {}
        = k + k 1
    }
}

@ __sh_main ( Vec String ) argv → i {
    : ~ ShStateImpl st ( __sh_state_new )
    : i n ( vec_len [String] argv )
    : ~ i rc 0
    : ~ i i 1
    : ~ b did_something F
    : ~ b interactive F
    ~ & ! did_something < i n {
        : s a ( bx_at argv i )
        ? ( bx_streq a `-c` ) {
            ? < + i 1 n {
                ( string_clear . st argv0 )
                ( string_push_str . st argv0 `sh` )
                : ~ i k + i 2
                ~ < k n {
                    ( vec_push [String] . st params ( string_from ( bx_at argv k ) ) )
                    = k + k 1
                }
                = rc ( __sh_run_string st ( bx_at argv + i 1 ) )
                = did_something T
            } {
                ( bx_err `-c needs a command` )
                = rc 2
                = did_something T
            }
        } {
            ? | ( bx_streq a `-s` ) ( bx_streq a `-i` ) { = i + i 1 } {
                ? & > ( nurl_str_len a ) 0 == 45 ( nurl_str_get a 0 ) { = i + i 1 } {
                    // A file operand: run it, with the rest as $1…
                    ?? ( read_file a ) {
                        T text → {
                            ( string_clear . st argv0 )
                            ( string_push_str . st argv0 a )
                            : ~ i k + i 1
                            ~ < k n {
                                ( vec_push [String] . st params ( string_from ( bx_at argv k ) ) )
                                = k + k 1
                            }
                            = rc ( __sh_run_string st ( string_data text ) )
                        }
                        F e → {
                            ( bx_err_at a ( bx_ioerr e ) )
                            = rc 127
                        }
                    }
                    = did_something T
                }
            }
        }
    }
    ? ! did_something {
        // No script: read commands from stdin, prompting when it is a
        // terminal.
        = interactive T
        = rc ( __sh_interactive st )
    } {}
    ? != 0 . st exiting { = rc . st exit_code } {}
    ^ rc
}
