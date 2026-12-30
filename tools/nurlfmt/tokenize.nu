// tools/nurlfmt/tokenize.nu — formatter-friendly tokeniser.
//
// nurlc.nu's tokeniser drops comments and inter-token whitespace,
// both of which the formatter needs. This module re-tokenises NURL
// source from scratch onto a Vec[FmtTok], where each token carries:
//
//   kind       — TT_FMT_* discriminant (see below)
//   text       — exact source slice (owned except the literal EOF sentinel)
//   nl_before  — count of source newlines between the previous token
//                and this one (0 = same line, 1 = next line, ≥2 =
//                blank line in between, clamped to 2 for the
//                formatter's purposes)
//
// Token kinds are deliberately coarse: the formatter does not need
// to enforce arity, so single-/multi-char operators and type
// keywords collapse onto TT_FMT_OP / TT_FMT_IDENT respectively. The
// canonical layout is derived from token text + brace/paren depth +
// nl_before, not from a parse tree.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// ── Token kinds ─────────────────────────────────────────────────
: i TT_FMT_IDENT 1  // identifier, type keyword, T/F bool, ::-merged
: i TT_FMT_INT 2  // decimal integer (possibly leading '-')
: i TT_FMT_FLOAT 3  // decimal float   (possibly leading '-')
: i TT_FMT_STR 4  // `...` backtick string (text includes the backticks)
: i TT_FMT_OP 5  // any operator / punctuation token (single- or multi-char)
: i TT_FMT_COMMENT 6  // // ... line comment (text includes the leading //)
: i TT_FMT_EOF 7  // sentinel; emitted exactly once at end of stream
: i TT_FMT_CALLED 8  // `t.len` with a '(' right behind it, no NURL call: the two stay together

: FmtTok {
    i kind
    i text  // byte offset of this token's NUL-terminated text in FmtToks.text
    i nl_before
}

// The token stream: every token's text is copied, NUL-terminated, into
// one byte buffer, so a whole file costs two allocations that the
// FmtToks owner releases (no per-token allocation, nothing to free).
: FmtToks {
    ( Vec FmtTok ) toks
    ( Vec u ) text
}

// Text of token `t` as a C string; valid while `ts` lives.
// SAFETY: every token's text ends in a NUL inside `ts`'s bytes (__fmt_emit), so
// a string read from any place in them ends there; a place past them is "".
unsafe @ fmt_tok_text FmtToks ts FmtTok t → s {
    ? >= # u64 . t text # u64 ( vec_len [u] . ts text ) { ^ `` } {}
    ^ # s + # i ( vec_data [u] . ts text ) . t text
}

// ── Byte-class predicates ──────────────────────────────────────
// ASCII-only. NURL source files are UTF-8 but identifiers, numbers
// and operators live in the ASCII subset; the only non-ASCII glyph
// the grammar recognises is `→` (U+2192 → 0xE2 0x86 0x92), which
// the tokeniser detects by raw byte sequence.

@ fmt_is_digit i c → b {
    ^ & >= c 48 <= c 57
}

// Base marker that follows a leading `0` in a non-decimal integer
// literal: x/X (hex), b/B (binary), o/O (octal). Used so the numeric
// scanner keeps `0x3FF44008` as ONE token — the hex body is otherwise
// `is_alpha`, so the decimal scan would split it into `0` + `x3FF44008`.
@ fmt_is_base_marker i c → b {
    ^ | | | | | == c 120 == c 88 == c 98 == c 66 == c 111 == c 79
}

@ fmt_is_alpha i c → b {
    ^ | & >= c 65 <= c 90 & >= c 97 <= c 122
}

@ fmt_is_ident_start i c → b {
    ^ | ( fmt_is_alpha c ) == c 95
}

@ fmt_is_ident_cont i c → b {
    ^ | | ( fmt_is_alpha c ) ( fmt_is_digit c ) == c 95
}

// Space, tab, CR or LF: where a token ends.
// Where a word that goes on as no NURL number or name does ends, from `at`:
// `1_000`, `10u8`, `1e-3`, `p.x`. nurlc refuses each and says how it is
// written, so the formatter leaves it whole: split, `1 _000` is another
// mistake. (A `.` belongs to it where a name or a digit follows; the sign of
// an exponent, where a digit does.)
@ __fmt_word_end ( Slice u ) sv i at b number → i {
    : i n ( slice_len [u] sv )
    : ~ i j at
    : ~ b on T
    ~ & on < j n {
        : i c ( slice_byte sv j )
        : i nx ( slice_byte sv + j 1 )
        : i pv ? > j 0 ( slice_byte sv - j 1 ) 0
        : b power & & number | == c 43 == c 45 & | == pv 101 == pv 69 ( fmt_is_digit nx )
        : b point & == c 46 | ( fmt_is_ident_cont nx ) & number != nx 46
        ? | | ( fmt_is_ident_cont c ) point power { = j + j 1 } { = on F }
    }
    ^ j
}

@ __fmt_is_space i c → b {
    ^ | | | == c 32 == c 9 == c 13 == c 10
}

// Whitelist of single-byte operator/punctuation chars from
// grammar v1.8. Falls back to a best-effort single-byte OP token
// for anything not in this list, so the formatter degrades
// gracefully on syntax it does not yet recognise.
@ fmt_is_op_byte i c → b {
    ? == c 64 { ^ T } {}  // @
    ? == c 58 { ^ T } {}  // :
    ? == c 61 { ^ T } {}  // =
    ? == c 94 { ^ T } {}  // ^
    ? == c 63 { ^ T } {}  // ?
    ? == c 126 { ^ T } {}  // ~
    ? == c 40 { ^ T } {}  // (
    ? == c 41 { ^ T } {}  // )
    ? == c 123 { ^ T } {}  // {
    ? == c 125 { ^ T } {}  // }
    ? == c 46 { ^ T } {}  // .
    ? == c 35 { ^ T } {}  // #
    ? == c 33 { ^ T } {}  // !
    ? == c 43 { ^ T } {}  // +
    ? == c 45 { ^ T } {}  // -
    ? == c 42 { ^ T } {}  // *
    ? == c 47 { ^ T } {}  // /
    ? == c 37 { ^ T } {}  // %
    ? == c 38 { ^ T } {}  // &
    ? == c 124 { ^ T } {}  // |
    ? == c 60 { ^ T } {}  // <
    ? == c 62 { ^ T } {}  // >
    ? == c 91 { ^ T } {}  // [
    ? == c 93 { ^ T } {}  // ]
    ? == c 92 { ^ T } {}  // \
    ? == c 36 { ^ T } {}  // $
    ? == c 59 { ^ T } {}  // ;
    ? == c 90 { ^ T } {}  // Z (sizeof)
    ^ F
}

// ── Token emission ─────────────────────────────────────────────
// Centralised helper so callers only manage the source-window
// [start, end) and the kind; the text goes onto `buf`.
@ __fmt_emit ( Vec FmtTok ) toks ( Vec u ) buf ( Slice u ) src i start i end i kind i nl_acc → v {
    : i nl_clamped ? > nl_acc 2 2 nl_acc
    : i off ( vec_len [u] buf )
    : i len - end start
    ( vec_reserve [u] buf + len 1 )
    : ~ i k start
    ~ < k end { ( vec_push [u] buf # u ( slice_byte src k ) ) = k + k 1 }
    ( vec_push [u] buf # u 0 )
    ( vec_push [FmtTok] toks @ FmtTok { kind off nl_clamped } )
}

// Match a UTF-8 `→` (E2 86 92) at index i. Out-of-range slots read
// as 0 from slice_byte so the bounds check is implicit.
@ __fmt_is_arrow ( Slice u ) sv i i → b {
    & == 226 ( slice_byte sv i )
    & == 134 ( slice_byte sv + i 1 )
    == 146 ( slice_byte sv + i 2 )
}

// ── Main tokenise driver ───────────────────────────────────────
// Returns the token stream, ending with one TT_FMT_EOF entry.
@ tokenize s src → FmtToks {
    : ( Vec FmtTok ) toks ( vec_with_cap [FmtTok] 256 )
    // Every byte is read through the measured view: an O(1) read, where
    // nurl_str_get re-measured the source from its start on each call —
    // quadratic, 144 s for compiler/nurlc.nu.
    : ( Slice u ) sv ( slice_of_str src )
    : i n ( slice_len [u] sv )
    : ( Vec u ) buf ( vec_with_cap [u] + + n / n 2 16 )
    : ~ i i 0
    : ~ i nl_acc 0

    ~ < i n {
        : i c ( slice_byte sv i )
        : i c2 ( slice_byte sv + i 1 )

        // 1) Whitespace: space / tab / CR are skipped silently.
        //    LF bumps the newline accumulator for the next emitted token.
        ? | | == c 32 == c 9 == c 13 {
            = i + i 1
        } {}
        ? == c 10 {
            = nl_acc + nl_acc 1
            = i + i 1
        } {}

        // Bail to the next iteration if whitespace consumed `c` — re-fetch
        // the current byte first. (NURL has no `continue`; the predicate
        // below short-circuits any further work for this i.)
        ? & < i n & != c 32 & != c 9 & != c 13 != c 10 {

            // 2) Line comment `// ... up to LF`
            ? & == c 47 == c2 47 {
                : ~ i j + i 2
                ~ & < j n != ( slice_byte sv j ) 10 {
                    = j + j 1
                }
                ( __fmt_emit toks buf sv i j TT_FMT_COMMENT nl_acc )
                = nl_acc 0
                = i j
            } {

                // 3) Backtick string with \X escapes.
                //    Match the runtime lexer (stdlib/runtime.c §lex_next):
                //    a backslash advances TWO bytes ONLY when followed by
                //    one of n / t / r / \. For any other `\X` pair the
                //    backslash itself is a raw byte (grammar §LEXICAL: "any
                //    other \X is passed through verbatim"), which means the
                //    following byte CAN be the closing backtick (e.g. the
                //    literal `\` on its own — backslash, then end of
                //    string).
                //    A double or single quote is no NURL syntax: nurlc refuses
                //    it and quotes the text as a backtick string. The quoted
                //    run (to its closing quote, whitespace or a backtick,
                //    whichever comes first) is one verbatim word, and a word
                //    takes a quote that ends it (step 5), so formatting leaves
                //    `"hello"` and `"hello world"` as written instead of
                //    `" hello "`.
                ? | | == c 96 == c 34 == c 39 {
                    : ~ i j + i 1
                    : ~ b done F
                    : ~ i kind TT_FMT_STR
                    ? != c 96 {
                        = kind TT_FMT_IDENT
                        = done T
                        // (never across whitespace, so joining lines cannot
                        // pair it with a later quote; a backtick is left to
                        // the string scanner)
                        : ~ b open T
                        ~ & & open < j n & ! ( __fmt_is_space ( slice_byte sv j ) ) != ( slice_byte sv j ) 96 {
                            ? == ( slice_byte sv j ) c { = open F } {}
                            = j + j 1
                        }
                    } {}
                    ~ ! done {
                        ? >= j n {
                            = done T
                        } {
                            : i ch ( slice_byte sv j )
                            ? & == ch 92 < + j 1 n {
                                : i nx ( slice_byte sv + j 1 )
                                ? | | | == nx 110 == nx 116 == nx 114 == nx 92 {
                                    = j + j 2
                                } {
                                    = j + j 1
                                }
                            } {
                                ? == ch 96 {
                                    = j + j 1
                                    = done T
                                } {
                                    = j + j 1
                                } }
                        }
                    }
                    ( __fmt_emit toks buf sv i j kind nl_acc )
                    = nl_acc 0
                    = i j
                } {

                    // 4) Numeric literal: digit, or `-` immediately followed by digit
                    //    (`.5` too, a number without its first digit.)
                    ? | ( fmt_is_digit c )
                    & | == c 45 == c 46 ( fmt_is_digit c2 )
                    {
                        : ~ i j i
                        ? == c 45 {
                            = j + j 1
                        } {}
                        // Base-prefixed integer (0x.. / 0b.. / 0o..): the
                        // body digits are alphanumeric, so scan the whole
                        // run as one token instead of letting the decimal
                        // loop stop at the `x`/`b`/`o` and split the literal.
                        ? & == ( slice_byte sv j ) 48
                        ( fmt_is_base_marker ( slice_byte sv + j 1 ) )
                        {
                            = j + j 2
                            ~ & < j n ( fmt_is_ident_cont ( slice_byte sv j ) ) {
                                = j + j 1
                            }
                            ( __fmt_emit toks buf sv i j TT_FMT_INT nl_acc )
                            = nl_acc 0
                            = i j
                        } {
                            ~ & < j n ( fmt_is_digit ( slice_byte sv j ) ) {
                                = j + j 1
                            }
                            : ~ i kind TT_FMT_INT
                            // FLOAT requires `.` followed by another digit.
                            ? & == ( slice_byte sv j ) 46
                            ( fmt_is_digit ( slice_byte sv + j 1 ) )
                            {
                                = kind TT_FMT_FLOAT
                                = j + j 1
                                ~ & < j n ( fmt_is_digit ( slice_byte sv j ) ) {
                                    = j + j 1
                                }
                                : i ec ( slice_byte sv j )
                                ? | == ec 101 == ec 69 {
                                    = j + j 1
                                    : i es ( slice_byte sv j )
                                    ? | == es 43 == es 45 {
                                        = j + j 1
                                    } {}
                                    ~ & < j n ( fmt_is_digit ( slice_byte sv j ) ) {
                                        = j + j 1
                                    }
                                } {}
                            } {}
                            = j ( __fmt_word_end sv j T )
                            ( __fmt_emit toks buf sv i j kind nl_acc )
                            = nl_acc 0
                            = i j
                        }
                    } {

                        // 5) Identifier (folds in type keywords and T/F bool).
                        //    IDENT_PLAIN [ '::' IDENT_PLAIN ]*
                        //    (`( f ).x` is no NURL part: `.x` is one word there.)
                        : i pv ? > i 0 ( slice_byte sv - i 1 ) 0
                        ? | ( fmt_is_ident_start c ) & & == c 46 ( fmt_is_ident_start c2 ) | == pv 41 == pv 93 {
                            : ~ i j + i 1
                            ~ & < j n ( fmt_is_ident_cont ( slice_byte sv j ) ) {
                                = j + j 1
                            }
                            ~ & & < + j 1 n
                            == ( slice_byte sv j ) 58
                            == ( slice_byte sv + j 1 ) 58
                            {
                                = j + j 2
                                ~ & < j n ( fmt_is_ident_cont ( slice_byte sv j ) ) {
                                    = j + j 1
                                }
                            }
                            : ~ i word TT_FMT_IDENT
                            ? & == ( slice_byte sv j ) 46 ( fmt_is_ident_cont ( slice_byte sv + j 1 ) ) {
                                = j ( __fmt_word_end sv j F )
                                ? == ( slice_byte sv j ) 40 { = word TT_FMT_CALLED } {}
                            } {}
                            // A quote right after a word closes a quoted run
                            // (`"hello world"`): it stays on the word.
                            ~ & < j n | == ( slice_byte sv j ) 34 == ( slice_byte sv j ) 39 {
                                = j + j 1
                            }
                            ( __fmt_emit toks buf sv i j word nl_acc )
                            = nl_acc 0
                            = i j
                        } {

                            // 6) Multi-byte arrow `→` (E2 86 92)
                            ? ( __fmt_is_arrow sv i ) {
                                ( __fmt_emit toks buf sv i + i 3 TT_FMT_OP nl_acc )
                                = nl_acc 0
                                = i + i 3
                            } {

                                // 6b) Ellipsis `...` — grammar v1.9 variadic-FFI
                                //     marker. Must precede the single-byte `.`
                                //     fallback so three dots fuse into one OP
                                //     token rather than three. slice_byte
                                //     returns 0 for OOB indices, so the third-
                                //     byte check is bounds-safe at end-of-input.
                                ? & & == c 46 == c2 46 == ( slice_byte sv + i 2 ) 46 {
                                    ( __fmt_emit toks buf sv i + i 3 TT_FMT_OP nl_acc )
                                    = nl_acc 0
                                    = i + i 3
                                } {

                                    // 7) Two-char operators
                                    ? & == c 61 == c2 61 {  // ==
                                        ( __fmt_emit toks buf sv i + i 2 TT_FMT_OP nl_acc )
                                        = nl_acc 0
                                        = i + i 2
                                    } {
                                        ? & == c 33 == c2 61 {  // !=
                                            ( __fmt_emit toks buf sv i + i 2 TT_FMT_OP nl_acc )
                                            = nl_acc 0
                                            = i + i 2
                                        } {
                                            ? & == c 60 == c2 61 {  // <=
                                                ( __fmt_emit toks buf sv i + i 2 TT_FMT_OP nl_acc )
                                                = nl_acc 0
                                                = i + i 2
                                            } {
                                                ? & == c 62 == c2 61 {  // >=
                                                    ( __fmt_emit toks buf sv i + i 2 TT_FMT_OP nl_acc )
                                                    = nl_acc 0
                                                    = i + i 2
                                                } {
                                                    ? & == c 60 == c2 60 {  // <<
                                                        ( __fmt_emit toks buf sv i + i 2 TT_FMT_OP nl_acc )
                                                        = nl_acc 0
                                                        = i + i 2
                                                    } {
                                                        ? & == c 62 == c2 62 {  // >>
                                                            ( __fmt_emit toks buf sv i + i 2 TT_FMT_OP nl_acc )
                                                            = nl_acc 0
                                                            = i + i 2
                                                        } {
                                                            ? & == c 63 == c2 63 {  // ??
                                                                ( __fmt_emit toks buf sv i + i 2 TT_FMT_OP nl_acc )
                                                                = nl_acc 0
                                                                = i + i 2
                                                            } {
                                                                ? & == c 94 == c2 94 {  // ^^
                                                                    ( __fmt_emit toks buf sv i + i 2 TT_FMT_OP nl_acc )
                                                                    = nl_acc 0
                                                                    = i + i 2
                                                                } {
                                                                    ? & == c 124 == c2 124 {  // ||
                                                                        ( __fmt_emit toks buf sv i + i 2 TT_FMT_OP nl_acc )
                                                                        = nl_acc 0
                                                                        = i + i 2
                                                                    } {
                                                                        ? & == c 38 == c2 38 {  // &&
                                                                            ( __fmt_emit toks buf sv i + i 2 TT_FMT_OP nl_acc )
                                                                            = nl_acc 0
                                                                            = i + i 2
                                                                        } {

                                                                            // 8) Fallback: emit any single byte as an OP token. Whitelisted
                                                                            //    grammar bytes go through this path; unknown bytes too,
                                                                            //    so the round-trip test catches any mismatch.
                                                                            ( __fmt_emit toks buf sv i + i 1 TT_FMT_OP nl_acc )
                                                                            = nl_acc 0
                                                                            = i + i 1

                                                                        } } } } } } } } } } } } } } } }
        } {}
    }

    : i nl_clamped ? > nl_acc 2 2 nl_acc
    : i eof_off ( vec_len [u] buf )
    ( vec_push [u] buf # u 0 )
    ( vec_push [FmtTok] toks @ FmtTok { TT_FMT_EOF eof_off nl_clamped } )
    ^ @ FmtToks { toks buf }
}
