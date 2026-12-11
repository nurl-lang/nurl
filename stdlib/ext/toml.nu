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
//   * Inline tables `{ k = v, k2 = v2 }`.
//   * Section headers `[a.b.c]` (dotted path → nested tables).
//   * Array-of-tables `[[name]]` (used by `nurl.lock`'s `[[package]]`).
//   * `#` comments to end of line.
//
// AST mirrors JSON's tagged-union shape so callers familiar with
// `stdlib/ext/json.nu` find the API instantly recognisable.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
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
        ? >= cur n {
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

@ __t_parse_value s src i n i pos → ValueResult {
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
    // Array.
    ? == c 91 {
        ^ ( __t_parse_array src n p )
    } {}
    // Inline table.
    ? == c 123 {
        ^ ( __t_parse_inline_table src n p )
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

@ __t_parse_array s src i n i pos → ValueResult {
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
                : ValueResult vr ( __t_parse_value src n cur )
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
        : i nfree ( vec_len [TomlValue] items )
        : ~ i fk 0
        ~ < fk nfree {
            : ?TomlValue iv ( vec_get [TomlValue] items fk )
            ?? iv {
                T v → {}
                F _ → {}
            }
            = fk + fk 1
        }
        ^ ( __valresult_err ek cur )
    } {}
    ^ ( __valresult_ok @ TomlValue { TArr items } cur )
}

@ __t_parse_inline_table s src i n i pos → ValueResult {
    : i p + pos 1
    : ( Vec TomlEntry ) entries ( vec_new [TomlEntry] )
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
                    : ValueResult vr ( __t_parse_value src n cur )
                    ? . vr ok {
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
        : i nfree ( vec_len [TomlEntry] entries )
        : ~ i fk 0
        ~ < fk nfree {
            : ?TomlEntry ek0 ( vec_get [TomlEntry] entries fk )
            ?? ek0 {
                T e → {
                }
                F _ → {}
            }
            = fk + fk 1
        }
        ^ ( __valresult_err ek cur )
    } {}
    ^ ( __valresult_ok @ TomlValue { TTable entries } cur )
}

// Does `arr`'s last element hold a table (an array-of-tables)?
@ __t_arr_ends_in_table ( Vec TomlValue ) arr → b {
    : i n ( vec_len [TomlValue] arr )
    ?? ( vec_get [TomlValue] arr - n 1 ) {
        T v → { ?? v { TTable _ → { ^ T } _ → {} } }
        F → {}
    }
    ^ F
}

// The table in `arr`'s last element, lent from `arr`; `fallback` when it
// holds none (callers check __t_arr_ends_in_table first).
@ __t_arr_last_tbl ( Vec TomlValue ) arr ( Vec TomlEntry ) fallback → ( Vec TomlEntry ) {
    : i n ( vec_len [TomlValue] arr )
    ?? ( vec_get [TomlValue] arr - n 1 ) {
        T v → { ?? v { TTable t → { ^ t } _ → {} } }
        F → {}
    }
    ^ fallback
}

// The table the entry just pushed onto `cur` opens — its own table, or
// the last table of its array-of-tables — lent from `cur`.
@ __t_last_tbl ( Vec TomlEntry ) cur → ( Vec TomlEntry ) {
    : i n ( vec_len [TomlEntry] cur )
    ?? ( vec_get [TomlEntry] cur - n 1 ) {
        T e → {
            ?? . e value {
                TTable t → { ^ t }
                TArr a → { ^ ( __t_arr_last_tbl a cur ) }
                _ → {}
            }
        }
        F → {}
    }
    ^ cur
}

// ── Section helper: walk dotted path, inserting tables as needed.
//
// `target` is the current top-level TTable's Vec[TomlEntry]. `path` is
// a Vec[String] of header components. Returns the Vec[TomlEntry] of
// the leaf table — caller appends KV pairs onto that. For
// `[[name]]` array-of-tables (`as_array = T`), the leaf path
// component becomes a TArr whose elements are TTable; this fn appends
// a fresh TTable and returns its entry vec.

@ __t_descend ( Vec TomlEntry ) target ( Vec String ) path b as_array → !( Vec TomlEntry ) TomlErr {
    : i depth ( vec_len [String] path )
    : ~ ( Vec TomlEntry ) cur target
    : ~ i d 0
    ~ < d depth {
        : ?String key_o ( vec_get [String] path d )
        : ~ ( Vec TomlEntry ) next_tbl cur
        ?? key_o {
            T key → {
                : i cn ( vec_len [TomlEntry] cur )
                : ~ i found - 0 1
                : ~ i k 0
                ~ & < found 0 < k cn {
                    : ?TomlEntry ek ( vec_get [TomlEntry] cur k )
                    ?? ek {
                        T ev → {
                            ? ( nurl_str_eq ( string_data . ev key ) ( string_data key ) ) {
                                = found k
                            } {}
                        }
                        F _ → {}
                    }
                    = k + k 1
                }
                ? & == d - depth 1 as_array {
                    // Allocate only after proving the new table will be owned
                    // by the root. A scalar/table collision must not detach it.
                    ? >= found 0 {
                        ?? ( vec_get [TomlEntry] cur found ) {
                            T old → {
                                ?? . old value {
                                    TArr arr → {
                                        : i count ( vec_len [TomlValue] arr )
                                        ? == count 0 { ^ @ !( Vec TomlEntry ) TomlErr { F TomlSyntax } } {}
                                        ? ! ( __t_arr_ends_in_table arr ) { ^ @ !( Vec TomlEntry ) TomlErr { F TomlSyntax } } {}
                                        // The new table goes straight to its owner;
                                        // the cursor borrows it back from there.
                                        ( vec_push [TomlValue] arr @ TomlValue { TTable ( vec_new [TomlEntry] ) } )
                                        = next_tbl ( __t_arr_last_tbl arr cur )
                                    }
                                    _ → { ^ @ !( Vec TomlEntry ) TomlErr { F TomlSyntax } }
                                }
                            }
                            F → {}
                        }
                    } {
                        : ( Vec TomlValue ) arr ( vec_new [TomlValue] )
                        ( vec_push [TomlValue] arr @ TomlValue { TTable ( vec_new [TomlEntry] ) } )
                        ( vec_push [TomlEntry] cur @ TomlEntry { ( string_from ( string_data key ) ) @ TomlValue { TArr arr } } )
                        = next_tbl ( __t_last_tbl cur )
                    }
                } {
                    // Plain descent — find or create TTable child.
                    ? >= found 0 {
                        : ?TomlEntry old_o ( vec_get [TomlEntry] cur found )
                        ?? old_o {
                            T old → {
                                ?? . old value {
                                    TTable t → = next_tbl t
                                    TArr arr → {
                                        // A nested section of an array-of-tables
                                        // belongs to the most recently declared table.
                                        : i count ( vec_len [TomlValue] arr )
                                        ? == count 0 { ^ @ !( Vec TomlEntry ) TomlErr { F TomlSyntax } } {}
                                        ? ! ( __t_arr_ends_in_table arr ) { ^ @ !( Vec TomlEntry ) TomlErr { F TomlSyntax } } {}
                                        = next_tbl ( __t_arr_last_tbl arr cur )
                                    }
                                    _ → { ^ @ !( Vec TomlEntry ) TomlErr { F TomlSyntax } }
                                }
                            }
                            F _ → {}
                        }
                    } {
                        ( vec_push [TomlEntry] cur @ TomlEntry { ( string_from ( string_data key ) ) @ TomlValue { TTable ( vec_new [TomlEntry] ) } } )
                        = next_tbl ( __t_last_tbl cur )
                    }
                }
            }
            F _ → {}
        }
        = cur next_tbl
        = d + d 1
    }
    ^ @ !( Vec TomlEntry ) TomlErr { T cur }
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
        : i nfree ( vec_len [String] path )
        : ~ i fk 0
        ~ < fk nfree {
            : ?String sk ( vec_get [String] path fk )
            ?? sk {
                T sv → {}
                F _ → {}
            }
            = fk + fk 1
        }
        ^ @ HeaderResult { F as_array ( vec_new [String] ) cur }
    } {}
    ^ @ HeaderResult { T as_array path cur }
}

// ── Top-level driver ─────────────────────────────────────────────

@ toml_parse s src → !TomlValue TomlErr {
    : i n ( nurl_str_len src )
    : ~ ( Vec TomlEntry ) root ( vec_new [TomlEntry] )
    : ~ ( Vec TomlEntry ) current root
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
                    // (A failed descent ends the parse here: `current`, a
                    // cursor into `root`, is not used after a call that may
                    // have changed what `root` holds.)
                    ?? ( __t_descend root . hr path . hr as_array ) {
                        T table → = current table
                        F error → { ^ @ !TomlValue TomlErr { F error } }
                    }
                } { = err T = ek # TomlErr TomlSyntax }
                // Both branches own hr.path, even the empty failure payload.
                = pos . hr pos
            } {
                : KeyResult kr ( __t_parse_key src n pos )
                ? . kr ok {
                    : i ap ( __t_skip_inline src n . kr pos )
                    ? != ( __t_get src ap n ) 61 {
                        = err T = ek # TomlErr TomlSyntax = pos ap
                    } {
                        : ValueResult vr ( __t_parse_value src n + ap 1 )
                        ? . vr ok {
                            ( vec_push [TomlEntry] current @ TomlEntry { . kr key . vr value } )
                            = pos . vr pos
                        } {
                            = err T = ek . vr err = pos . vr pos
                        }
                    }
                } {
                    = err T = ek . kr err = pos . kr pos
                }
            }
        }
    }
    ? err {
        ^ @ !TomlValue TomlErr { F ek }
    } {}
    ^ @ !TomlValue TomlErr { T @ TomlValue { TTable root } }
}

// ── Query helpers ────────────────────────────────────────────────

@ toml_get TomlValue v s key → ?TomlValue {
    ?? v {
        TTable entries → {
            : i n ( vec_len [TomlEntry] entries )
            : ~ i k 0
            ~ < k n {
                : ?TomlEntry ek ( vec_get [TomlEntry] entries k )
                ?? ek {
                    T ev → {
                        ? ( nurl_str_eq ( string_data . ev key ) key ) {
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

@ toml_as_str TomlValue v → ?String {
    ?? v {
        TStr s → ^ @ ?String { T ( string_from ( string_data s ) ) }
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
                        ( __toml_emit_key out ( string_data . e key ) )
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
        TStr s → ( toml_append_quoted out ( string_data s ) )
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
                        ( __toml_emit_key out ( string_data . e key ) )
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
@ toml_append_quoted String out s text → v {
    ( string_push_char out 34 )
    : i n ( nurl_str_len text )
    : *u p # *u text
    : ~ i k 0
    ~ < k n {
        : i c & 255 # i . p k
        ? == c 34 { ( string_push_char out 92 ) ( string_push_char out 34 ) } {
            ? == c 92 { ( string_push_char out 92 ) ( string_push_char out 92 ) } {
                ? == c 10 { ( string_push_char out 92 ) ( string_push_char out 110 ) } {
                    ? == c 13 { ( string_push_char out 92 ) ( string_push_char out 114 ) } {
                        ? == c 9 { ( string_push_char out 92 ) ( string_push_char out 116 ) } {
                            ( string_push_char out c )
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
@ __toml_emit_key String out s key → v {
    : i n ( nurl_str_len key )
    : ~ b bare ? > n 0 { T } { F }
    : *u p # *u key
    : ~ i k 0
    ~ & < k n bare {
        ? ( __t_is_bare & 255 # i . p k ) {} { = bare F }
        = k + k 1
    }
    ? bare { ( string_push_str out key ) } { ( toml_append_quoted out key ) }
}
