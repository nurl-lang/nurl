// stdlib/ext/toml.nu — minimal TOML parser for NURL manifests and lockfiles.
//
// Scope: enough TOML to round-trip a `nurl.toml` manifest and a
// `nurl.lock` lockfile shaped like Cargo's. Excludes parts of the
// 1.0 spec not used by the package manager:
//
//   * Datetime, multi-line / literal strings.
//   * Hex / octal / binary integer literals, `inf` / `nan`.
//   * Dotted keys outside `[section]` headers (no `a.b = 1` at scope).
//
// Included:
//
//   * Bare keys `[a-zA-Z0-9_-]+` and quoted `"..."` keys.
//   * String values with `\\`, `\"`, `\n`, `\t`, `\r` escapes.
//   * Decimal integers and floats, either sign, with `_` digit
//     separators: `-7`, `+1_000`, `1.5`, `6.02e23`, `-1E-9`. A value
//     carrying a fraction or an exponent parses as `TFloat`, everything
//     else as `TInt`.
//   * Booleans `true` / `false`.
//   * Arrays `[a, b, c]` (homogeneous + inline-table elements).
//   * Inline tables `{ k = v, k2 = v2 }`; a comma after the last pair is
//     read, as in TOML 1.1.
//   * Section headers `[a.b.c]` (dotted path → nested tables).
//   * Array-of-tables `[[name]]` (used by `nurl.lock`'s `[[package]]`).
//   * `#` comments to end of line.
//
// A key given twice and a table opened twice are errors, as TOML has it.
//
// AST mirrors JSON's tagged-union shape so callers familiar with
// `stdlib/ext/json.nu` find the API instantly recognisable.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/std/float.nu`

: TomlEntry {
    String key
    TomlValue value
}

: | TomlValue {
    TStr String
    TInt i
    TFloat f
    TBool b
    TArr ( Vec TomlValue )
    TTable ( Vec TomlEntry )
}

: | TomlErr {
    TomlSyntax
    TomlUnterminated
    TomlBadEscape
    TomlOther
}

@ toml_err_name TomlErr e → s {
    ^ ?? e {
        TomlSyntax → `TomlSyntax`
        TomlUnterminated → `TomlUnterminated`
        TomlBadEscape → `TomlBadEscape`
        TomlOther → `TomlOther`
    }
}

// How deep values may nest in each other (arrays, inline tables), and how many
// keys a header's path may have. The parser goes down once a level, and so does
// every walk of the value: without a limit 100 KB of `[` overflow the stack.
// Deeper is TomlSyntax.
: i TOML_MAX_DEPTH 80

// ── Memory (cascading free) ──────────────────────────────────────

// Early release: a TomlValue owns its strings, arrays and tables and is
// dropped by whoever owns it; the `sink` parameter is dropped on the way out.
@ toml_value_free sink TomlValue v → v {}

// ── Char-class predicates ────────────────────────────────────────

@ __t_is_ws i c → b {
    // `|` is strictly binary (docs/LIMITATIONS.md → Grammar) — pair via
    // intermediate bindings instead of nesting parens (which would
    // be parsed as `( fn args )` calls).
    : b a | == c 32 == c 9
    : b b1 | == c 13 == c 11
    ^ | a b1
}

@ __t_is_alpha i c → b {
    | & >= c 65 <= c 90 & >= c 97 <= c 122
}

@ __t_is_digit i c → b {
    & >= c 48 <= c 57
}

@ __t_is_bare i c → b {
    ? ( __t_is_alpha c ) { ^ T } {}
    ? ( __t_is_digit c ) { ^ T } {}
    ? == c 95 { ^ T } {}
    ? == c 45 { ^ T } {}
    ^ F
}

@ __t_get s src i p i n → i {
    ? >= p n { ^ - 0 1 } {}
    ^ ( nurl_str_at src n p )
}

// ── Whitespace + comment skipping ────────────────────────────────
//
// `__t_skip_inline` stops at newlines so the table-scope parser can
// see them as record separators. `__t_skip_all` consumes newlines.
// Both also eat `#`-prefixed line comments.

@ __t_skip_inline s src i n i pos → i {
    : ~ i p pos
    : ~ b going T
    ~ going {
        : i c ( __t_get src p n )
        ? ( __t_is_ws c ) { = p + p 1 } {
            ? == c 35 {
                ~ & < p n != ( nurl_str_at src n p ) 10 {
                    = p + p 1
                }
            } { = going F }
        }
    }
    ^ p
}

@ __t_skip_all s src i n i pos → i {
    : ~ i p pos
    : ~ b going T
    ~ going {
        : i c ( __t_get src p n )
        ? | ( __t_is_ws c ) == c 10 { = p + p 1 } {
            ? == c 35 {
                ~ & < p n != ( nurl_str_at src n p ) 10 {
                    = p + p 1
                }
            } { = going F }
        }
    }
    ^ p
}

// ── What the document has defined ────────────────────────────────
//
// Every table and every array of tables is a node with a number, the root 0,
// and every key of every table has one slot in the index. A key given twice, or a
// table opened twice, is an error: one of two values would be lost, or two
// tables would become one, without a word. The nodes become one value at the
// end (__t_assemble): a pair goes straight to its table, however deep.

: i T_CLOSED 0  // a value; also the tables and arrays a pair wrote
: i T_IMPLIED 1  // a table no header has opened, `a` of `[a.b]`
: i T_OPENED 2
: i T_ARRAY 3  // an array of tables

: __TSlot {
    i node  // of a table: its number; of an array of tables: the last one's
    i array  // of an array of tables: the array's own number
    i kind  // T_*; -1: the key is not there
}

: __TNode {
    ( Vec TomlEntry ) entries  // a table's
    ( Vec TomlValue ) items  // an array's, last one first
    b is_array
    i up  // the node it is in
    i at  // …and the entry it is the value of, in a table
}

: __TIndex {
    ( Dict __TSlot ) slots
    i tables  // how many inline tables have a number
    i depth  // of the tables and arrays open here, a header's too
}

@ __t_slot_key i table String key → String {
    : String k ( string_new )
    ( string_push_int k table )
    ( string_push_char k 46 )
    ( string_append k key )
    ^ k
}

@ __t_slot inout __TIndex idx i table String key → __TSlot {
    : String k ( __t_slot_key table key )
    ^ ?? ( dict_get_bytes [__TSlot] . idx slots ( string_bytes k ) ) {
        T at → at
        F → @ __TSlot { -1 -1 -1 }
    }
}

@ __t_slot_set inout __TIndex idx i table String key __TSlot at → v {
    : String k ( __t_slot_key table key )
    : b _new ( dict_set_bytes [__TSlot] . idx slots ( string_bytes k ) at )
}

// Takes `key` of table `table` for a value; F when it is taken already.
@ __t_claim inout __TIndex idx i table String key → b {
    ? >= . ( __t_slot idx table key ) kind 0 { ^ F } {}
    ( __t_slot_set idx table key @ __TSlot { -1 -1 T_CLOSED } )
    ^ T
}

@ __t_node ( Vec __TNode ) nodes b is_array i up i at → i {
    ( vec_push [__TNode] nodes @ __TNode { ( vec_new [TomlEntry] ) ( vec_new [TomlValue] ) is_array up at } )
    ^ - ( vec_len [__TNode] nodes ) 1
}

// An entry of table `up` whose value is node `up`'s next child: it gets its
// value when the nodes are put together.
@ __t_child ( Vec __TNode ) nodes i up String key b is_array → i {
    : i at ( vec_len [TomlEntry] . ( vec_at [__TNode] nodes up ) entries )
    ( vec_push [TomlEntry] . ( vec_at [__TNode] nodes up ) entries @ TomlEntry { ( string_clone key ) @ TomlValue { TBool F } } )
    ^ ( __t_node nodes is_array up at )
}

// How deep a node lies: the tables and arrays around it.
@ __t_depth ( Vec __TNode ) nodes i node → i {
    : ~ i d 0
    : ~ i at . ( vec_at [__TNode] nodes node ) up
    ~ >= at 0 { = d + d 1 = at . ( vec_at [__TNode] nodes at ) up }
    ^ d
}

// The nodes as one value. A node's number is above the one it is in, so from
// the last one down each is whole when its turn comes.
@ __t_assemble sink ( Vec __TNode ) nodes → TomlValue {
    ~ > ( vec_len [__TNode] nodes ) 1 {
        ?? ( vec_pop [__TNode] nodes ) {
            T x → {
                : i up . x up
                : i at . x at
                : TomlValue v ( __t_node_value x )
                ? . ( vec_at [__TNode] nodes up ) is_array {
                    ( vec_push [TomlValue] . ( vec_at [__TNode] nodes up ) items v )
                } {
                    : String key ( string_clone . ( vec_at [TomlEntry] . ( vec_at [__TNode] nodes up ) entries at ) key )
                    : b _s ( vec_set [TomlEntry] . ( vec_at [__TNode] nodes up ) entries at @ TomlEntry { key v } )
                }
            }
            F → {}
        }
    }
    ^ ?? ( vec_pop [__TNode] nodes ) {
        T x → ( __t_node_value x )
        F → @ TomlValue { TTable ( vec_new [TomlEntry] ) }
    }
}

@ __t_node_value sink __TNode x → TomlValue {
    ? . x is_array {
        ( vec_reverse [TomlValue] . x items )
        : TomlValue arr @ TomlValue { TArr . x items }
        ^ arr
    } {}
    : TomlValue table @ TomlValue { TTable . x entries }
    ^ table
}

// ── Result shapes ────────────────────────────────────────────────
//
// Parser primitives return small typed records that pair the parsed
// value with the new cursor position. We avoid out-params by always
// flowing the new `pos` back through the struct. Every payload is owned,
// including the empty String/Vec on failure; callers must release it.

: KeyResult {
    b ok
    TomlErr err
    String key
    i pos
}

: ValueResult {
    b ok
    TomlErr err
    TomlValue value
    i pos
}

@ __keyresult_ok sink String key i pos → KeyResult {
    ^ @ KeyResult { T # TomlErr TomlOther key pos }
}

@ __keyresult_err TomlErr e i pos → KeyResult {
    ^ @ KeyResult { F e ( string_new ) pos }
}

@ __valresult_ok sink TomlValue v i pos → ValueResult {
    ^ @ ValueResult { T # TomlErr TomlOther v pos }
}

@ __valresult_err TomlErr e i pos → ValueResult {
    ^ @ ValueResult { F e # TomlValue TBool pos }
}

// ── Bare / quoted key parser ─────────────────────────────────────

@ __t_parse_key s src i n i pos → KeyResult {
    : i p pos
    ? >= p n { ^ ( __keyresult_err # TomlErr TomlSyntax p ) } {}
    : i c ( nurl_str_at src n p )
    ? == c 34 {
        // Quoted key.
        ^ ( __t_parse_quoted_string src n p )
    } {}
    ? ! ( __t_is_bare c ) {
        ^ ( __keyresult_err # TomlErr TomlSyntax p )
    } {}
    : ~ i k p
    ~ & < k n ( __t_is_bare ( nurl_str_at src n k ) ) {
        = k + k 1
    }
    : String key ( string_with_cap - k p )
    : ~ i j p
    ~ < j k {
        ( string_push_char key ( nurl_str_at src n j ) )
        = j + j 1
    }
    ^ ( __keyresult_ok key k )
}

// The byte a one-letter escape stands for (\b \t \n \f \r \" \\), -1
// for none.
@ __t_simple_escape i c → i {
    ? == c 98 { ^ 8 } {}
    ? == c 116 { ^ 9 } {}
    ? == c 110 { ^ 10 } {}
    ? == c 102 { ^ 12 } {}
    ? == c 114 { ^ 13 } {}
    ? == c 34 { ^ 34 } {}
    ? == c 92 { ^ 92 } {}
    ^ -1
}

// `digits` hex digits at `pos` as a Unicode scalar value, appended to
// `out` as UTF-8. The digits read, or -1: too few, not hex, a surrogate,
// or past U+10FFFF.
@ __t_unicode_escape s src i n i pos i digits String out → i {
    ? > + pos digits n { ^ -1 } {}
    : ~ i cp 0
    : ~ i k 0
    ~ < k digits {
        : i c & ( nurl_str_at src n + pos k ) 255
        : ~ i d -1
        ? & >= c 48 <= c 57 { = d - c 48 } {}
        ? & >= c 97 <= c 102 { = d - c 87 } {}
        ? & >= c 65 <= c 70 { = d - c 55 } {}
        ? < d 0 { ^ -1 } {}
        = cp + * cp 16 d
        = k + k 1
    }
    ? | > cp 1114111 & >= cp 55296 <= cp 57343 { ^ -1 } {}
    ? < cp 128 { ( string_push_char out cp ) ^ digits } {}
    ? < cp 2048 {
        ( string_push_char out | 192 >> cp 6 )
        ( string_push_char out | 128 & cp 63 )
        ^ digits
    } {}
    ? < cp 65536 {
        ( string_push_char out | 224 >> cp 12 )
        ( string_push_char out | 128 & >> cp 6 63 )
        ( string_push_char out | 128 & cp 63 )
        ^ digits
    } {}
    ( string_push_char out | 240 >> cp 18 )
    ( string_push_char out | 128 & >> cp 12 63 )
    ( string_push_char out | 128 & >> cp 6 63 )
    ( string_push_char out | 128 & cp 63 )
    ^ digits
}

// Parse a `"..."`-delimited string, returning the unescaped content.
// Cursor must be on the opening `"`.
@ __t_parse_quoted_string s src i n i pos → KeyResult {
    : i p + pos 1
    : String out ( string_with_cap 32 )
    : ~ b done F
    : ~ b err F
    : ~ TomlErr ek # TomlErr TomlSyntax
    : ~ i cur p
    ~ ! done {
        // (a string ends on its line: a forgotten quote takes no other line)
        ? | >= cur n == ( __t_get src cur n ) 10 {
            = err T = ek # TomlErr TomlUnterminated = done T
        } {
            : i c ( nurl_str_at src n cur )
            ? == c 34 {
                = cur + cur 1
                = done T
            } {
                ? == c 92 {
                    ? >= + cur 1 n {
                        = err T = ek # TomlErr TomlUnterminated = done T
                    } {
                        : i nc ( nurl_str_at src n + cur 1 )
                        // \uXXXX and \UXXXXXXXX: a Unicode scalar value,
                        // written as UTF-8 (TOML 1.0 §strings)
                        ? | == nc 117 == nc 85 {
                            : i used ( __t_unicode_escape src n + cur 2 ? == nc 117 4 8 out )
                            ? < used 0 { = err T = ek # TomlErr TomlBadEscape = done T } { = cur + + cur 2 used }
                        } {
                            : i e ( __t_simple_escape nc )
                            ? < e 0 { = err T = ek # TomlErr TomlBadEscape = done T } {
                                ( string_push_char out e )
                                = cur + cur 2
                            }
                        }
                    }
                } {
                    ( string_push_char out c )
                    = cur + cur 1
                }
            }
        }
    }
    ? err {
        ^ ( __keyresult_err ek cur )
    } {}
    ^ ( __keyresult_ok out cur )
}

// ── Value parser ─────────────────────────────────────────────────

@ __t_parse_value inout __TIndex idx s src i n i pos → ValueResult {
    : i p ( __t_skip_inline src n pos )
    ? >= p n {
        ^ ( __valresult_err # TomlErr TomlSyntax p )
    } {}
    : i c ( nurl_str_at src n p )
    // String.
    ? == c 34 {
        : KeyResult kr ( __t_parse_quoted_string src n p )
        ? . kr ok {
            ^ ( __valresult_ok @ TomlValue { TStr . kr key } . kr pos )
        } {
            ^ ( __valresult_err . kr err . kr pos )
        }
    } {}
    // Boolean.
    ? ( __t_is_alpha c ) {
        : i tlen ? <= + p 4 n 4 - n p
        ? & == tlen 4
        & == ( nurl_str_at src n p ) 116
        & == ( nurl_str_at src n + p 1 ) 114
        & == ( nurl_str_at src n + p 2 ) 117
        == ( nurl_str_at src n + p 3 ) 101 {
            ^ ( __valresult_ok @ TomlValue { TBool T } + p 4 )
        } {}
        ? & >= - n p 5
        & == ( nurl_str_at src n p ) 102
        & == ( nurl_str_at src n + p 1 ) 97
        & == ( nurl_str_at src n + p 2 ) 108
        & == ( nurl_str_at src n + p 3 ) 115
        == ( nurl_str_at src n + p 4 ) 101 {
            ^ ( __valresult_ok @ TomlValue { TBool F } + p 5 )
        } {}
        ^ ( __valresult_err # TomlErr TomlSyntax p )
    } {}
    // Number: decimal integer or float, either sign, `_` separators.
    ? | | == c 45 == c 43 ( __t_is_digit c ) {
        ^ ( __t_parse_number src n p )
    } {}
    // Array, inline table.
    ? | == c 91 == c 123 {
        ? >= . idx depth TOML_MAX_DEPTH { ^ ( __valresult_err # TomlErr TomlSyntax p ) } {}
        = . idx depth + . idx depth 1
        : ValueResult r ? == c 91 ( __t_parse_array idx src n p ) ( __t_parse_inline_table idx src n p )
        = . idx depth - . idx depth 1
        ^ r
    } {}
    ^ ( __valresult_err # TomlErr TomlSyntax p )
}

// ── Numbers ──────────────────────────────────────────────────────
//
// One scanner for both integer and float, because TOML only tells them
// apart at the end: a fraction or an exponent makes the value a float,
// nothing else does. `_` may separate digits (`1_000_000`) and is dropped
// from the text handed to the numeric conversion — TOML requires it to sit
// BETWEEN digits, which is exactly what `__t_digits` enforces.

// Copy the digit run at `pos` into `out`, dropping `_` separators. Returns
// the position after the run, or -1 when there is no digit there or when a
// separator is not surrounded by digits.
@ __t_digits s src i n String out i pos → i {
    : ~ i k pos
    : ~ i count 0
    : ~ b bad F
    ~ & ! bad < k n {
        : i c ( nurl_str_at src n k )
        ? ( __t_is_digit c ) {
            ( string_push_char out c )
            = count + count 1
            = k + k 1
        } {
            ? == c 95 {
                // A separator needs a digit on both sides.
                ? | == count 0 ! ( __t_is_digit ( __t_get src + k 1 n ) ) {
                    = bad T
                } { = k + k 1 }
            } { ^ ? > count 0 k - 0 1 }
        }
    }
    ? bad { ^ - 0 1 } {}
    ^ ? > count 0 k - 0 1
}

@ __t_parse_number s src i n i pos → ValueResult {
    : String txt ( string_with_cap 24 )
    : ~ i k pos
    : ~ b is_float F

    : i c0 ( __t_get src k n )
    ? | == c0 45 == c0 43 {
        ( string_push_char txt c0 )
        = k + k 1
    } {}

    // (No zero before other digits: `022` is 18 to one reader, 22 to another.)
    : i c1 ( __t_get src + k 1 n )
    ? & == ( __t_get src k n ) 48 | == c1 95 ( __t_is_digit c1 ) {
        ^ ( __valresult_err # TomlErr TomlSyntax pos )
    } {}
    = k ( __t_digits src n txt k )
    ? < k 0 {
        ^ ( __valresult_err # TomlErr TomlSyntax pos )
    } {}

    // Fraction.
    ? & == ( __t_get src k n ) 46 ( __t_is_digit ( __t_get src + k 1 n ) ) {
        ( string_push_char txt 46 )
        = k ( __t_digits src n txt + k 1 )
        ? < k 0 {
            ^ ( __valresult_err # TomlErr TomlSyntax pos )
        } {}
        = is_float T
    } {}

    // Exponent.
    : i ce ( __t_get src k n )
    ? | == ce 101 == ce 69 {
        : i cs ( __t_get src + k 1 n )
        : i cd ? | == cs 45 == cs 43 ( __t_get src + k 2 n ) cs
        ? ( __t_is_digit cd ) {
            ( string_push_char txt 101 )
            : ~ i j + k 1
            ? | == cs 45 == cs 43 {
                ( string_push_char txt cs )
                = j + j 1
            } {}
            = k ( __t_digits src n txt j )
            ? < k 0 {
                ^ ( __valresult_err # TomlErr TomlSyntax pos )
            } {}
            = is_float T
        } {}
    } {}

    ? is_float {
        : !f ParseErr fr ( float_parse ( string_data txt ) )
        ?? fr {
            T fv → ^ ( __valresult_ok @ TomlValue { TFloat fv } k )
            F _ → ^ ( __valresult_err # TomlErr TomlSyntax pos )
        }
    } {}
    : !i ParseErr nr ( string_to_int txt )
    ?? nr {
        T iv → ^ ( __valresult_ok @ TomlValue { TInt iv } k )
        F _ → ^ ( __valresult_err # TomlErr TomlSyntax pos )
    }
}

@ __t_parse_array inout __TIndex idx s src i n i pos → ValueResult {
    : i p + pos 1
    : ( Vec TomlValue ) items ( vec_new [TomlValue] )
    : ~ b done F
    : ~ b err F
    : ~ TomlErr ek # TomlErr TomlSyntax
    : ~ i cur p
    ~ ! done {
        = cur ( __t_skip_all src n cur )
        ? >= cur n {
            = err T = ek # TomlErr TomlUnterminated = done T
        } {
            : i c ( nurl_str_at src n cur )
            ? == c 93 {
                = cur + cur 1
                = done T
            } {
                : ValueResult vr ( __t_parse_value idx src n cur )
                ? . vr ok {
                    ( vec_push [TomlValue] items . vr value )
                    = cur ( __t_skip_all src n . vr pos )
                    : i nc ( __t_get src cur n )
                    ? == nc 44 { = cur + cur 1 } {
                        ? != nc 93 {
                            = err T = ek # TomlErr TomlSyntax = done T
                        } {}
                    }
                } {
                    = err T = ek . vr err = done T
                }
            }
        }
    }
    ? err {
        ^ ( __valresult_err ek cur )
    } {}
    ^ ( __valresult_ok @ TomlValue { TArr items } cur )
}

@ __t_parse_inline_table inout __TIndex idx s src i n i pos → ValueResult {
    : i p + pos 1
    : ( Vec TomlEntry ) entries ( vec_new [TomlEntry] )
    = . idx tables + . idx tables 1
    : i table - 0 . idx tables  // (inline: a number below 0, no node)
    : ~ b done F
    : ~ b err F
    : ~ TomlErr ek # TomlErr TomlSyntax
    : ~ i cur p
    ~ ! done {
        = cur ( __t_skip_inline src n cur )
        : i c ( __t_get src cur n )
        ? == c 125 {
            = cur + cur 1
            = done T
        } {
            : KeyResult kr ( __t_parse_key src n cur )
            ? . kr ok {
                = cur ( __t_skip_inline src n . kr pos )
                ? != ( __t_get src cur n ) 61 {
                    = err T = done T
                } {
                    = cur + cur 1
                    : ValueResult vr ( __t_parse_value idx src n cur )
                    ? . vr ok {
                        ? ! ( __t_claim idx table . kr key ) { ^ ( __valresult_err # TomlErr TomlSyntax cur ) } {}
                        ( vec_push [TomlEntry] entries @ TomlEntry { . kr key . vr value } )
                        = cur ( __t_skip_inline src n . vr pos )
                        : i nc ( __t_get src cur n )
                        ? == nc 44 { = cur + cur 1 } {
                            ? != nc 125 {
                                = err T = done T
                            } {}
                        }
                    } {
                        = err T = ek . vr err = done T
                    }
                }
            } {
                = err T = ek . kr err = done T
            }
        }
    }
    ? err {
        ^ ( __valresult_err ek cur )
    } {}
    ^ ( __valresult_ok @ TomlValue { TTable entries } cur )
}

// ── Section helper: the table a header opens ─────────────────────
//
// `path` is the header's keys. Returns the number of the table the header
// opens; the pairs that follow go into it. `[[name]]` (`as_array`) appends a
// fresh table to the array of tables under `name`.

@ __t_open inout __TIndex idx ( Vec __TNode ) nodes ( Vec String ) path b as_array → !i TomlErr {
    : i depth ( vec_len [String] path )
    : ~ i table 0
    : ~ i d 0
    ~ < d depth {
        : String key ( vec_at [String] path d )
        : b leaf == d - depth 1
        : i as ? ! leaf T_IMPLIED ? as_array T_ARRAY T_OPENED
        : __TSlot was ( __t_slot idx table key )
        : i kind . was kind
        // A table is opened once; one that came into being on the way to
        // another may still be. What a pair wrote is closed.
        ? | == kind T_CLOSED & & leaf >= kind 0 != kind ? as_array T_ARRAY T_IMPLIED {
            ^ @ !i TomlErr { F TomlSyntax }
        } {}
        : ~ i array . was array
        : ~ i node . was node
        ? & < array 0 == as T_ARRAY { = array ( __t_child nodes table key T ) } {}
        ? | < kind 0 == as T_ARRAY {
            = node ? == as T_ARRAY ( __t_node nodes F array 0 ) ( __t_child nodes table key F )
        } {}
        ? | leaf < kind 0 { ( __t_slot_set idx table key @ __TSlot { node array as } ) } {}
        = table node
        = d + d 1
    }
    ^ @ !i TomlErr { T table }
}

// ── Section header parser ────────────────────────────────────────
//
// Reads `[a.b.c]` (single) or `[[a.b.c]]` (array-of-tables). Returns
// the dotted-key Vec[String] (OWNED) + array flag + new position via
// a small helper struct.

: HeaderResult {
    b ok
    b as_array
    ( Vec String ) path
    i pos
}

@ __t_parse_header s src i n i pos → HeaderResult {
    : ( Vec String ) path ( vec_new [String] )
    : ~ i p + pos 1
    : ~ b as_array F
    ? & < p n == ( nurl_str_at src n p ) 91 {
        = p + p 1
        = as_array T
    } {}
    : ~ b done F
    : ~ b err F
    : ~ i cur p
    ~ ! done {
        ? >= ( vec_len [String] path ) TOML_MAX_DEPTH { = err T break } {}
        = cur ( __t_skip_inline src n cur )
        : KeyResult kr ( __t_parse_key src n cur )
        ? . kr ok {
            ( vec_push [String] path . kr key )
            = cur ( __t_skip_inline src n . kr pos )
            : i c ( __t_get src cur n )
            ? == c 46 { = cur + cur 1 } {
                ? == c 93 {
                    = cur + cur 1
                    ? as_array {
                        ? != ( __t_get src cur n ) 93 { = err T } {
                            = cur + cur 1
                        }
                    } {}
                    = done T
                } { = err T = done T }
            }
        } {
            = err T = done T
        }
    }
    ? err {
        ^ @ HeaderResult { F as_array ( vec_new [String] ) cur }
    } {}
    ^ @ HeaderResult { T as_array path cur }
}

// ── Top-level driver ─────────────────────────────────────────────

@ __t_document s src inout i at → !TomlValue TomlErr {
    : i n ( nurl_str_len src )
    : ( Vec __TNode ) nodes ( vec_new [__TNode] )
    : ~ i table ( __t_node nodes F -1 0 )
    : ~ __TIndex idx @ __TIndex { ( dict_new [__TSlot] ) 0 0 }
    : ~ i pos 0
    : ~ b err F
    : ~ TomlErr ek # TomlErr TomlOther

    ~ & < pos n ! err {
        = pos ( __t_skip_all src n pos )
        ? >= pos n {} {
            : i c ( nurl_str_at src n pos )
            ? == c 91 {
                : HeaderResult hr ( __t_parse_header src n pos )
                ? . hr ok {
                    ?? ( __t_open idx nodes . hr path . hr as_array ) {
                        T opened → {
                            = table opened
                            // (What stands under the header is that deep already,
                            // as toml_stringify writes it: one limit for both.)
                            = . idx depth ( __t_depth nodes opened )
                            ? > . idx depth TOML_MAX_DEPTH { = err T = ek # TomlErr TomlSyntax } {}
                        }
                        F error → { = at pos ^ @ !TomlValue TomlErr { F error } }
                    }
                } { = err T = ek # TomlErr TomlSyntax }
                // Both branches own hr.path, even the empty failure payload.
                = pos ( __t_skip_inline src n . hr pos )
            } {
                : i start pos
                : KeyResult kr ( __t_parse_key src n pos )
                ? . kr ok {
                    : i ap ( __t_skip_inline src n . kr pos )
                    ? != ( __t_get src ap n ) 61 {
                        = err T = ek # TomlErr TomlSyntax = pos ap
                    } {
                        : ValueResult vr ( __t_parse_value idx src n + ap 1 )
                        ? . vr ok {
                            ? ( __t_claim idx table . kr key ) {
                                ( vec_push [TomlEntry] . ( vec_at [__TNode] nodes table ) entries @ TomlEntry { . kr key . vr value } )
                                = pos ( __t_skip_inline src n . vr pos )
                            } { = err T = ek # TomlErr TomlSyntax = pos start }
                        } {
                            = err T = ek . vr err = pos . vr pos
                        }
                    }
                } {
                    = err T = ek . kr err = pos . kr pos
                }
            }
            // (One pair or header to a line.)
            ? & & ! err < pos n != ( nurl_str_at src n pos ) 10 { = err T = ek # TomlErr TomlSyntax } {}
        }
    }
    ? err {
        = at pos
        ^ @ !TomlValue TomlErr { F ek }
    } {}
    ^ @ !TomlValue TomlErr { T ( __t_assemble nodes ) }
}

@ toml_parse s src → !TomlValue TomlErr {
    : ~ i at 0
    ^ ( __t_document src at )
}

// What is wrong with a text `toml_parse` refuses, for a person: `line 3, column 7:
// this cannot be read here: fps = ,`; empty for one it reads. Columns count characters.
// (It reads the text again: the place is asked for only where there is something to say.)
@ toml_error s src → String {
    : ~ i at 0
    : ~ String out ( string_new )
    ?? ( __t_document src at ) {
        T _ → {}
        F e → {
            : ( Slice u ) t ( slice_of_str src )
            : i n ( slice_len [u] t )
            = at ? > at n n at
            : ~ i line 1
            : ~ i from 0
            : ~ i k 0
            ~ < k at { ? == ( slice_byte t k ) 10 { = line + line 1 = from + k 1 } {} = k + k 1 }
            : ~ i end from
            ~ & < end n & != ( slice_byte t end ) 10 != ( slice_byte t end ) 13 { = end + end 1 }
            : ~ i column 1
            = k from
            ~ < k at { ? != & ( slice_byte t k ) 192 128 { = column + column 1 } {} = k + k 1 }
            ( string_push_str out `line ` ) ( string_push_int out line )
            ( string_push_str out `, column ` ) ( string_push_int out column )
            ( string_push_str out ?? e {
                TomlSyntax → `: this cannot be read here: `
                TomlUnterminated → `: this does not end: `
                TomlBadEscape → `: there is no such escape: `
                TomlOther → `: this cannot be read: `
            } )
            // (of a long line the part round the place, no character cut in two)
            : ~ i a ? > - at from 60 - at 60 from
            ~ & > a from == & ( slice_byte t a ) 192 128 { = a - a 1 }
            : ~ i b ? > - end a 80 + a 80 end
            ~ & > b a & < b end == & ( slice_byte t b ) 192 128 { = b - b 1 }
            ( string_push_window out t a - b a )
        }
    }
    ^ out
}

// ── Query helpers ────────────────────────────────────────────────

// The value of the first entry of a table whose key is `key`, all of it: a key
// with a zero byte in it is not the shorter one.
@ toml_get TomlValue v s key → ?TomlValue {
    ?? v {
        TTable entries → {
            : ( Slice u ) name ( slice_of_str key )
            : i n ( vec_len [TomlEntry] entries )
            : ~ i k 0
            ~ < k n {
                : ?TomlEntry ek ( vec_get [TomlEntry] entries k )
                ?? ek {
                    T ev → {
                        ? ( slice_bytes_eq ( string_bytes . ev key ) name ) {
                            ^ @ ?TomlValue { T . ev value }
                        } {}
                    }
                    F _ → {}
                }
                = k + k 1
            }
        }
        _ → {}
    }
    ^ @ ?TomlValue { F # TomlValue TBool }
}

// Walk a dotted path like "package.name". Returns the leaf value or
// None at the first missing segment.
@ toml_get_path TomlValue v s path → ?TomlValue {
    : i n ( nurl_str_len path )
    : ~ i start 0
    : ~ TomlValue cur v
    : ~ b ok T
    ~ & ok < start n {
        : ~ i end start
        ~ & < end n != ( nurl_str_at path n end ) 46 {
            = end + end 1
        }
        : String seg ( string_with_cap - end start )
        : ~ i j start
        ~ < j end {
            ( string_push_char seg ( nurl_str_at path n j ) )
            = j + j 1
        }
        : ?TomlValue nx ( toml_get cur ( string_data seg ) )
        ?? nx {
            T v2 → = cur v2
            F _ → = ok F
        }
        = start ? < end n + end 1 end
    }
    ? ok { ^ @ ?TomlValue { T cur } } {}
    ^ @ ?TomlValue { F # TomlValue TBool }
}

// Does a key or a text anywhere in `v` hold a zero byte (`"a\u0000b"`)? For a
// format whose names and paths end up as C strings, which stop there.
@ toml_has_zero_byte TomlValue v → b {
    ?? v {
        TStr s → { ^ ( __toml_zero_in s ) }
        TArr xs → {
            ~ x xs { ? ( toml_has_zero_byte x ) { ^ T } {} }
        }
        TTable entries → {
            ~ e entries {
                ? ( __toml_zero_in . e key ) { ^ T } {}
                ? ( toml_has_zero_byte . e value ) { ^ T } {}
            }
        }
        _ → {}
    }
    ^ F
}

@ __toml_zero_in String s → b { ^ != ( string_len s ) ( nurl_str_len ( string_data s ) ) }

@ toml_as_str TomlValue v → ?String {
    ?? v {
        TStr s → ^ @ ?String { T ( string_clone s ) }
        _ → {}
    }
    ^ @ ?String { F }
}

@ toml_as_int TomlValue v → ?i {
    ?? v {
        TInt n → ^ @ ?i { T n }
        _ → {}
    }
    ^ @ ?i { F 0 }
}

// A float value. An integer widens — a config that writes `pad = 2` where
// the reader wants a float should not have to write `2.0`.
@ toml_as_float TomlValue v → ?f {
    ?? v {
        TFloat x → ^ @ ?f { T x }
        TInt n → ^ @ ?f { T # f n }
        _ → {}
    }
    ^ @ ?f { F 0.0 }
}

@ toml_as_bool TomlValue v → ?b {
    ?? v {
        TBool x → ^ @ ?b { T x }
        _ → {}
    }
    ^ @ ?b { F F }
}

// ── Serialization (TomlValue → TOML text) ────────────────────────
//
// The inverse of toml_parse. A top-level TTable is emitted as bare
// `key = value` lines; every nested table is an inline table `{ … }`
// and every array an inline array `[ … ]`, so the output is valid
// TOML at any nesting depth without `[section]`-header bookkeeping.
// String values and non-bare keys are quoted basic strings with the
// same `\\ \" \n \r \t` escapes toml_parse accepts — so
// toml_parse ∘ toml_stringify round-trips. Returns an owned String.

@ toml_stringify TomlValue v → String {
    : String out ( string_new )
    ?? v {
        TTable entries → {
            : i n ( vec_len [TomlEntry] entries )
            : ~ i k 0
            ~ < k n {
                ?? ( vec_get [TomlEntry] entries k ) {
                    T e → {
                        ( __toml_emit_key out . e key )
                        ( string_push_str out ` = ` )
                        ( __toml_emit_value out . e value )
                        ( string_push_char out 10 )
                    }
                    F _ → {}
                }
                = k + k 1
            }
        }
        _ → ( __toml_emit_value out v )
    }
    ^ out
}

// A float must come back as a FLOAT: `float_to_string` prints an integral
// double as `3`, which `toml_parse` would then read as a TInt, so a `.0`
// is appended when the exact rendering carries neither `.` nor `e`.
@ __toml_emit_float String out f x → v {
    : s raw ( float_to_string x )
    ( string_push_str out raw )
    : i n ( nurl_str_len raw )
    : ~ b plain T
    : ~ i k 0
    ~ < k n {
        : i c ( nurl_str_at raw n k )
        ? | | == c 46 == c 101 == c 69 { = plain F } {}
        ? | == c 110 == c 105 { = plain F } {}  // nan / inf
        = k + k 1
    }
    ? plain { ( string_push_str out `.0` ) } {}
}

// Emit one value in its inline form.
@ __toml_emit_value String out TomlValue v → v {
    ?? v {
        TStr s → ( __toml_quote out ( string_bytes s ) )
        TInt n → ( string_push_int out n )
        TFloat x → ( __toml_emit_float out x )
        TBool x → {
            ? x { ( string_push_str out `true` ) } { ( string_push_str out `false` ) }
        }
        TArr arr → {
            ( string_push_char out 91 )
            : i n ( vec_len [TomlValue] arr )
            : ~ i k 0
            ~ < k n {
                ? > k 0 { ( string_push_str out `, ` ) } {}
                ?? ( vec_get [TomlValue] arr k ) {
                    T ev → ( __toml_emit_value out ev )
                    F _ → {}
                }
                = k + k 1
            }
            ( string_push_char out 93 )
        }
        TTable entries → {
            ( string_push_str out `{ ` )
            : i n ( vec_len [TomlEntry] entries )
            : ~ i k 0
            ~ < k n {
                ? > k 0 { ( string_push_str out `, ` ) } {}
                ?? ( vec_get [TomlEntry] entries k ) {
                    T e → {
                        ( __toml_emit_key out . e key )
                        ( string_push_str out ` = ` )
                        ( __toml_emit_value out . e value )
                    }
                    F _ → {}
                }
                = k + k 1
            }
            ( string_push_str out ` }` )
        }
    }
}

// Emit a quoted TOML basic string. Bytes are pushed directly to avoid
// any ambiguity over escape handling in NURL string literals.
@ toml_append_quoted String out s text → v { ( __toml_quote out ( slice_of_str text ) ) }

// (a value's text by its length: `\u0000` is a character like another)
@ __toml_quote String out ( Slice u ) text → v {
    ( string_push_char out 34 )
    : i n ( slice_len [u] text )
    : ~ i k 0
    ~ < k n {
        : i c # i ( slice_at [u] text k )
        ? == c 34 { ( string_push_char out 92 ) ( string_push_char out 34 ) } {
            ? == c 92 { ( string_push_char out 92 ) ( string_push_char out 92 ) } {
                ? == c 10 { ( string_push_char out 92 ) ( string_push_char out 110 ) } {
                    ? == c 13 { ( string_push_char out 92 ) ( string_push_char out 114 ) } {
                        ? == c 9 { ( string_push_char out 92 ) ( string_push_char out 116 ) } {
                            // (a control character may not stand as itself)
                            ? | < c 32 == c 127 {
                                ( string_push_str out `\u00` )
                                ( string_push_char out + 48 / c 16 )
                                : i lo % c 16
                                ( string_push_char out ? < lo 10 + 48 lo + 55 lo )
                            } { ( string_push_char out c ) }
                        }
                    }
                }
            }
        }
        = k + k 1
    }
    ( string_push_char out 34 )
}

// A non-empty key of only bare-key characters is emitted as-is; any
// other key (empty, spaces, dots) becomes a quoted key.
@ __toml_emit_key String out String name → v {
    : ( Slice u ) key ( string_bytes name )
    : i n ( slice_len [u] key )
    : ~ b bare > n 0
    : ~ i k 0
    ~ & < k n bare {
        = bare ( __t_is_bare # i ( slice_at [u] key k ) )
        = k + k 1
    }
    ? bare { ( string_push_str out ( string_data name ) ) } { ( __toml_quote out key ) }
}
