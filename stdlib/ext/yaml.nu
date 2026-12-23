// stdlib/ext/yaml.nu — a pragmatic YAML parser + serializer
//
// Parses the common YAML subset into the canonical `Json` value from
// stdlib/ext/json.nu (YAML's data model is a superset of JSON's, so every
// `json_*` accessor and `json_stringify` work unchanged on a
// parsed document) and serializes a `Json` tree back to block-style YAML.
//
// Handled (the pragmatic subset this module targets):
//   * Block mappings        key: value  /  key:\n  (nested block)
//   * Block sequences       - item      /  -\n      (nested block)
//   * The "sequence under a key at the same indentation" idiom:
//         items:
//         - a
//         - b
//   * Compact nested notation:  - key: val   (list item that is a map)
//   * Scalars: plain, single-quoted ('' escape) and double-quoted
//     (every escape YAML has: \n, \xNN, \uNNNN …), resolved per the YAML 1.2
//     core schema: null / ~ → JNull; true / false (any case) → JBool;
//     integers and floats → JNum; everything else → JStr.
//   * Flow collections:  [a, b, c]  and  {a: 1, b: 2}  (nesting allowed).
//   * `#` comments to end of line (quote-aware), blank lines, and the
//     `---` / `...` document markers (skipped — single document only).
//
// NOT handled (out of scope; full YAML 1.2 is a large spec):
//   * Block scalars `|` / `>` (literal / folded), and plain or quoted
//     scalars over more than one line.
//   * Anchors / aliases (`&a` / `*a`), tags (`!!str`), merge keys (`<<`).
//   * Multiple documents in one stream (only the first is parsed; a `---`
//     separator is treated as a no-op marker).
//   * Complex mapping keys (`? key`), and the YAML 1.1
//     `yes/no/on/off` booleans (kept as strings, by design — the
//     "Norway problem"). Tabs used for indentation are rejected.
//
//   ( yaml_parse src )       → ! Json YamlErr   parse one document
//   ( yaml_stringify j )     → String           serialize (block style)
//   ( yaml_err_name e )      → s                 render an error
//
// Ownership: yaml_parse returns an owned `Json` and yaml_stringify an
// owned `String`, each dropped with its owner; yaml_parse BORROWS its
// input. Malformed structure (a tab indent, an unterminated flow
// collection, text after a closing quote or bracket, an escape YAML does
// not have, a key given twice, trailing un-indented junk) is reported via
// `YamlErr`; a block-level quoted scalar that does not end on its line is
// handled leniently (the raw text is kept) rather than failing the parse.

$ `stdlib/ext/json.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/char.nu`
$ `stdlib/std/utf8.nu`
$ `stdlib/std/set.nu`
$ `stdlib/std/hash_keyed.nu`

: | YamlErr { YamlSyntax YamlBadIndent YamlUnterminated YamlOther }

@ yaml_err_name YamlErr e → s {
    ^ ?? e {
        YamlSyntax → `YamlSyntax`
        YamlBadIndent → `YamlBadIndent`
        YamlUnterminated → `YamlUnterminated`
        YamlOther → `YamlOther`
    }
}

@ __yaml_errcode i code → YamlErr {
    ? == code 2 { ^ @ YamlErr { YamlBadIndent } } {}
    ? == code 3 { ^ @ YamlErr { YamlUnterminated } } {}
    ? == code 1 { ^ @ YamlErr { YamlSyntax } } {}
    ^ @ YamlErr { YamlOther }
}

// ── A normalized source line ──────────────────────────────────────────
// `indent` = leading-space count; `text` = the content after the
// indentation, with any trailing comment stripped and right-trimmed.
: YamlLine { i indent String text }

// Recursive-descent state over the normalized lines. `err` is set
// (non-zero YamlErr code) when a nested scalar fails (e.g. a malformed
// flow collection) so the whole parse fails rather than degrading.
: YamlParser { ( Vec YamlLine ) lines i count i cur i err }

// ── Small char / byte helpers ─────────────────────────────────────────

@ __yaml_is_sp i c → b { ^ | == c 32 == c 9 }

@ __yaml_is_digit i c → b { ^ & >= c 48 <= c 57 }

@ __yaml_is_e i c → b { ^ | == c 101 == c 69 }

@ __yaml_is_sign i c → b { ^ | == c 43 == c 45 }

@ __yaml_lower i c → i {
    ? & >= c 65 <= c 90 { ^ + c 32 } {}
    ^ c
}

// O(1) byte read against a raw `s` buffer (no per-call strlen).
@ __yaml_src_byte s src i k i n → i {
    ? | < k 0 >= k n { ^ -1 } {}
    : *u bp # *u src
    ^ & 255 # i . bp k
}

// Bytes [start, start+len) of `src` → owned String (one memcpy).
@ __yaml_substr s src i start i len → String {
    ? <= len 0 { ^ ( string_new ) } {}
    : *u bp # *u src
    : *u from # *u + # i bp start
    ^ ( string_from_bytes_packed from len )
}

@ __yaml_skip_sp s text i pos i n → i {
    : ~ i k pos
    ~ & < k n ( __yaml_is_sp ( nurl_str_at text n k ) ) { = k + k 1 }
    ^ k
}

// Case-insensitive ASCII string equality.
@ __yaml_eq_ci s a s b → b {
    : i na ( nurl_str_len a )
    : i nb ( nurl_str_len b )
    ? != na nb { ^ F } {}
    : ~ i k 0
    : ~ b ok T
    ~ & ok < k na {
        : i ca ( __yaml_lower ( nurl_str_at a na k ) )
        : i cb ( __yaml_lower ( nurl_str_at b nb k ) )
        ? != ca cb { = ok F } {}
        = k + k 1
    }
    ^ ok
}

// Return a fresh String == s with trailing spaces/tabs removed.
@ __yaml_rtrim String s → String {
    : s raw ( string_data s )
    : i n ( string_len s )
    : ~ i e n
    : ~ b t T
    ~ & t > e 0 {
        : i c ( nurl_str_at raw n - e 1 )
        ? | == c 32 == c 9 { = e - e 1 } { = t F }
    }
    ^ ( __yaml_substr raw 0 e )
}

// True for a number literal (int / float, optional sign + exponent).
@ __yaml_is_number s text → b {
    : i n ( nurl_str_len text )
    ? == n 0 { ^ F } {}
    : ~ i k 0
    : i c0 ( nurl_str_at text n 0 )
    ? ( __yaml_is_sign c0 ) { = k 1 } {}
    : ~ i digits 0
    ~ & < k n ( __yaml_is_digit ( nurl_str_at text n k ) ) { = k + k 1 = digits + digits 1 }
    ? & < k n == ( nurl_str_at text n k ) 46 {
        = k + k 1
        ~ & < k n ( __yaml_is_digit ( nurl_str_at text n k ) ) { = k + k 1 = digits + digits 1 }
    } {}
    ? == digits 0 { ^ F } {}
    ? & < k n ( __yaml_is_e ( nurl_str_at text n k ) ) {
        = k + k 1
        ? & < k n ( __yaml_is_sign ( nurl_str_at text n k ) ) { = k + k 1 } {}
        : ~ i ed 0
        ~ & < k n ( __yaml_is_digit ( nurl_str_at text n k ) ) { = k + k 1 = ed + ed 1 }
        ? == ed 0 { ^ F } {}
    } {}
    ^ == k n
}

// ── Line normalization ────────────────────────────────────────────────

// Where a walk over a line stands. A quote or a bracket means something only
// where a token starts: `it's` and `5' 6"` are plain text.
: __YScan {
    i quote  // the one we are inside of, 34 or 39; 0: none
    i depth  // of brackets
    b start  // may a token start here?
    b closed  // did a quote or a bracket close just before?
}

// Is text[k] followed by a blank or by the end?
@ __yaml_gap s text i n i k → b {
    : i c ( nurl_str_at text n + k 1 )
    ^ | >= + k 1 n | == c 32 == c 9
}

// Past the character at text[k], or two of them for an escape.
@ __yaml_step inout __YScan at s text i n i k → i {
    : i c ( nurl_str_at text n k )
    ? != 0 . at quote {
        ? & == . at quote 34 == c 92 { ^ + k 2 } {}
        ? != c . at quote { ^ + k 1 } {}
        ? & == c 39 == ( nurl_str_at text n + k 1 ) 39 { ^ + k 2 } {}
        = . at quote 0
        = . at closed T
        ^ + k 1
    } {}
    ? | == c 32 == c 9 { ^ + k 1 } {}
    : b first . at start
    : b closed . at closed
    = . at start F
    = . at closed F
    ? & first | == c 34 == c 39 { = . at quote c ^ + k 1 } {}
    ? & | == c 91 == c 123 | first > . at depth 0 {
        = . at depth + . at depth 1
        = . at start T
        ^ + k 1
    } {}
    ? > . at depth 0 {
        ? | == c 93 == c 125 { = . at depth - . at depth 1 = . at closed T ^ + k 1 } {}
        // (`"a":1`: the key said where it ends. In `a:b` the colon is text.)
        ? | == c 44 & closed == c 58 { = . at start T ^ + k 1 } {}
    } {}
    // `: `, and at the start of a token `- ` and `? `
    ? & | == c 58 & first | == c 45 == c 63 ( __yaml_gap text n k ) { = . at start T } {}
    ^ + k 1
}

// Index where content ends (a comment begins, or n): a `#` opens a comment
// at the start of the line or after a blank, and not inside quotes.
@ __yaml_content_end s raw i start i n → i {
    : ~ __YScan at @ __YScan { 0 0 T F }
    : ~ i k start
    ~ < k n {
        ? & == . at quote 0 == ( nurl_str_at raw n k ) 35 {
            : i prev ( nurl_str_at raw n - k 1 )
            ? | == k start | == prev 32 == prev 9 { ^ k } {}
        } {}
        = k ( __yaml_step at raw n k )
    }
    ^ n
}

// Normalize one physical line (no trailing newline) and, if it carries
// content, push a YamlLine to `out`. Returns an error code (0 ok, 2 bad
// indent on a tab) — blank / comment / document-marker lines push nothing.
@ __yaml_process_line String line ( Vec YamlLine ) out → i {
    : s raw ( string_data line )
    : i n ( string_len line )
    : ~ i ind 0
    ~ & < ind n == ( nurl_str_at raw n ind ) 32 { = ind + ind 1 }
    ? & < ind n == ( nurl_str_at raw n ind ) 9 {
        : i probe ( __yaml_skip_sp raw ind n )
        ? >= probe n { ^ 0 } {}
        ? == ( nurl_str_at raw n probe ) 35 { ^ 0 } {}
        ^ 2
    } {}
    : i cend ( __yaml_content_end raw ind n )
    : ~ i e cend
    : ~ b trimming T
    ~ & trimming > e ind {
        : i ch ( nurl_str_at raw n - e 1 )
        ? | == ch 32 == ch 9 { = e - e 1 } { = trimming F }
    }
    : i clen - e ind
    ? <= clen 0 { ^ 0 } {}
    : String text ( __yaml_substr raw ind clen )
    : s traw ( string_data text )
    ? | == 1 ( nurl_str_eq traw `---` ) == 1 ( nurl_str_eq traw `...` ) {
        ^ 0
    } {}
    ( vec_push [YamlLine] out @ YamlLine { ind text } )
    ^ 0
}

@ __yaml_split_lines s src ( Vec YamlLine ) out → i {
    : i n ( nurl_str_len src )
    : ~ i i 0
    : ~ i err 0
    ~ < i n {
        : ~ i j i
        ~ & < j n != ( __yaml_src_byte src j n ) 10 { = j + j 1 }
        : i rawlen - j i
        : ~ i ll rawlen
        ? & > ll 0 == ( __yaml_src_byte src + i - ll 1 n ) 13 { = ll - ll 1 } {}
        : String line ( __yaml_substr src i ll )
        : i lerr ( __yaml_process_line line out )
        ? & == err 0 != lerr 0 { = err lerr } {}
        = i + j 1
    }
    ^ err
}

// ── Quoted-scalar scanners (shared by block + flow) ───────────────────

: __YStr { String str i pos b ok }

// The number that `count` hexadecimal digits from text[from] say, or -1.
@ __yaml_hex s text i n i from i count → i {
    : ~ i v 0
    : ~ i j 0
    ~ < j count {
        // (past the end of the text: 0, which is no digit)
        : i d ( hex_val ( nurl_str_at text n + from j ) )
        ? < d 0 { ^ -1 } {}
        = v + * v 16 d
        = j + j 1
    }
    ^ v
}

// The escape at text[k], after the backslash: what it stands for goes to `out`,
// and the index after it is answered. -1 for one YAML does not have.
@ __yaml_dq_escape String out s text i n i k → i {
    : i e ( nurl_str_at text n k )
    : i hex ? == e 120 2 ? == e 117 4 ? == e 85 8 0  // xNN uNNNN UNNNNNNNN
    ? > hex 0 {
        : i cp ( __yaml_hex text n + k 1 hex )
        : i after + + k 1 hex
        // (Two halves of one character, as JSON writes it.)
        ? & & >= cp 55296 <= cp 56319 & == ( nurl_str_at text n after ) 92 == ( nurl_str_at text n + after 1 ) 117 {
            : i low ( __yaml_hex text n + after 2 4 )
            ? | < low 56320 > low 57343 { ^ -1 } {}
            ( utf8_push_cp out + + 65536 * - cp 55296 1024 - low 56320 )
            ^ + after 6
        } {}
        ? | | < cp 0 > cp 1114111 & >= cp 55296 <= cp 57343 { ^ -1 } {}
        ( utf8_push_cp out cp )
        ^ after
    } {}
    : i c ? == e 110 10  // n
    ? == e 116 9  // t
    ? == e 9 9
    ? == e 114 13  // r
    ? == e 48 0  // 0
    ? == e 98 8  // b
    ? == e 102 12  // f
    ? == e 97 7  // a
    ? == e 118 11  // v
    ? == e 101 27  // e
    ? | | | == e 92 == e 34 == e 47 == e 32 e
    ? == e 78 133  // N, next line
    ? == e 95 160  // _, no-break space
    ? == e 76 8232  // L, line separator
    ? == e 80 8233  // P, paragraph separator
    -1
    ? < c 0 { ^ -1 } {}
    ? < c 128 { ( string_push_char out c ) } { ( utf8_push_cp out c ) }
    ^ + k 1
}

// text[pos] == '"' ; returns content + index after the closing quote, -1
// for a wrong escape.
@ __yaml_scan_dquote s text i n i pos → __YStr {
    : String out ( string_new )
    : ~ i k + pos 1
    : ~ b done F
    : ~ b ok F
    ~ & ! done < k n {
        : i c ( nurl_str_at text n k )
        ? == c 34 { = done T = ok T = k + k 1 } {
            ? == c 92 {
                = k + k 1
                ? >= k n { = done T } {
                    : i after ( __yaml_dq_escape out text n k )
                    ? < after 0 { ^ @ __YStr { out -1 F } } { = k after }
                }
            } {
                ( string_push_char out c )
                = k + k 1
            }
        }
    }
    ^ @ __YStr { out k ok }
}

// text[pos] == '\'' ; '' is an escaped single quote.
@ __yaml_scan_squote s text i n i pos → __YStr {
    : String out ( string_new )
    : ~ i k + pos 1
    : ~ b done F
    : ~ b ok F
    ~ & ! done < k n {
        : i c ( nurl_str_at text n k )
        ? == c 39 {
            : i nx ( nurl_str_at text n + k 1 )
            ? & < + k 1 n == nx 39 {
                ( string_push_char out 39 )
                = k + k 2
            } {
                = done T = ok T = k + k 1
            }
        } {
            ( string_push_char out c )
            = k + k 1
        }
    }
    ^ @ __YStr { out k ok }
}

// ── Plain-scalar resolution (YAML 1.2 core schema) ────────────────────

@ __yaml_resolve_plain s text → Json {
    : i n ( nurl_str_len text )
    ? == n 0 { ^ @ Json { JNull } } {}
    ? ( __yaml_eq_ci text `null` ) { ^ @ Json { JNull } } {}
    ? == 1 ( nurl_str_eq text `~` ) { ^ @ Json { JNull } } {}
    ? ( __yaml_eq_ci text `true` ) { ^ @ Json { JBool T } } {}
    ? ( __yaml_eq_ci text `false` ) { ^ @ Json { JBool F } } {}
    ? ( __yaml_is_number text ) { ^ @ Json { JNum ( string_from text ) } } {}
    ^ @ Json { JStr ( string_from text ) }
}

// Resolve a complete scalar token (the value text after a `:` or `-`,
// or a flow element): dispatch quoted / flow / plain. `p` carries the
// error flag so a malformed flow collection fails the whole parse
// rather than degrading to a string. Block-level quoted scalars stay
// lenient (an unterminated quote keeps the raw text).
@ __yaml_scalar_to_json inout YamlParser p s text → Json {
    : i n ( nurl_str_len text )
    ? == n 0 { ^ @ Json { JNull } } {}
    : i c0 ( nurl_str_at text n 0 )
    ? | == c0 34 == c0 39 {
        : __YStr r ? == c0 34 ( __yaml_scan_dquote text n 0 ) ( __yaml_scan_squote text n 0 )
        ? ! . r ok {
            // (An escape YAML does not have is an error, `"\d+"`.)
            ? < . r pos 0 { = . p err 1 } {}
            ^ @ Json { JStr ( string_from text ) }
        } {}
        // (What stands after the closing quote belongs to nothing.)
        ? < ( __yaml_skip_sp text . r pos n ) n { = . p err 1 } {}
        ^ @ Json { JStr . r str }
    } {}
    ? | == c0 91 == c0 123 {
        : !Json YamlErr fr ( __yaml_parse_flow text )
        ^ ?? fr {
            T j → j
            F _ → { = . p err 1 ^ @ Json { JNull } }
        }
    } {}
    ^ ( __yaml_resolve_plain text )
}

// ── Mappings ──────────────────────────────────────────────────────────

// The keys of a mapping being read, once it has more than a few.
: __YKeys { ( Set String ) seen b filled }

@ __ykeys_new → __YKeys { ^ @ __YKeys { ( set_new [String] ) F } }

@ __ykeys_add inout __YKeys ks String key → b {
    ^ ( set_add [String] . ks seen ( string_clone key ) \ String k → i { ^ ( hash_untrusted_bytes ( string_bytes k ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
}

// Adds the pair to `obj`; F for a key it has already (YAML 1.2 §3.2.1.3: the
// keys of a mapping are unique), where one of the two values would be lost.
@ __yaml_put Json obj inout __YKeys ks String key Json val → b {
    ?? obj {
        JObj v → {
            : i n ( vec_len [Json] v )
            ? & ! . ks filled < n 16 {
                : ~ i k 0
                ~ < k n {
                    ?? ( vec_get [Json] v k ) {
                        T old → { ?? old { JStr s → { ? ( string_eq s key ) { ^ F } {} } _ → {} } }
                        F → {}
                    }
                    = k + k 2
                }
            } {
                ? ! . ks filled {
                    : ~ i k 0
                    ~ < k n {
                        ?? ( vec_get [Json] v k ) {
                            T old → { ?? old { JStr s → { : b _a ( __ykeys_add ks s ) } _ → {} } }
                            F → {}
                        }
                        = k + k 2
                    }
                    = . ks filled T
                } {}
                ? ! ( __ykeys_add ks key ) { ^ F } {}
            }
            ( vec_push [Json] v @ Json { JStr ( string_clone key ) } )
            ( vec_push [Json] v val )
        }
        _ → {}
    }
    ^ T
}

// ── Flow collections ([..] / {..]}) ───────────────────────────────────

: __YFlow { Json val i pos b ok }

@ __yaml_flow_plain_end s text i n i pos b stop_colon → i {
    : ~ i k pos
    : ~ b done F
    ~ & ! done < k n {
        : i c ( nurl_str_at text n k )
        ? | | == c 44 == c 93 == c 125 { = done T } {
            ? & stop_colon == c 58 {
                : i nx ( nurl_str_at text n + k 1 )
                : b atend == + k 1 n
                : b sep | | atend == nx 32 == nx 9
                ? sep { = done T } { = k + k 1 }
            } { = k + k 1 }
        }
    }
    ^ k
}

@ __yaml_flow_scalar s text i n i pos b stop_colon → __YFlow {
    : i c ( nurl_str_at text n pos )
    ? == c 34 {
        : __YStr r ( __yaml_scan_dquote text n pos )
        ^ @ __YFlow { @ Json { JStr . r str } . r pos . r ok }
    } {}
    ? == c 39 {
        : __YStr r ( __yaml_scan_squote text n pos )
        ^ @ __YFlow { @ Json { JStr . r str } . r pos . r ok }
    } {}
    : i e ( __yaml_flow_plain_end text n pos stop_colon )
    : String raw ( __yaml_substr text pos - e pos )
    : String tr ( __yaml_rtrim raw )
    : Json j ( __yaml_resolve_plain ( string_data tr ) )
    ^ @ __YFlow { j e T }
}

@ __yaml_json_as_key Json j → String {
    ^ ?? j {
        JStr s → ( string_clone s )
        JNum s → ( string_from ( string_data s ) )
        JBool b → ( string_from ? b `true` `false` )
        JNull → ( string_from `null` )
        _ → ( string_new )
    }
}

// Hard cap on flow-collection nesting depth. `[[[…` / `{a:{a:…` drive native
// recursion (__yaml_flow_value ↔ __yaml_flow_seq/__yaml_flow_map), so an
// unbounded document would overflow the C stack — a crafted-input DoS (YAML
// is commonly fed untrusted config). Exceeding the cap fails the parse
// (reported as YamlSyntax) instead.
: i YAML_MAX_DEPTH 256

@ __yaml_flow_value s text i n i pos i depth → __YFlow {
    ? >= depth YAML_MAX_DEPTH { ^ @ __YFlow { @ Json { JNull } pos F } } {}
    : i p ( __yaml_skip_sp text pos n )
    ? >= p n { ^ @ __YFlow { @ Json { JNull } p F } } {}
    : i c ( nurl_str_at text n p )
    ? == c 91 { ^ ( __yaml_flow_seq text n p depth ) } {}
    ? == c 123 { ^ ( __yaml_flow_map text n p depth ) } {}
    ^ ( __yaml_flow_scalar text n p F )
}

@ __yaml_flow_seq s text i n i pos i depth → __YFlow {
    : Json arr ( json_arr_new )
    : ~ i p + pos 1
    : ~ b done F
    : ~ b ok T
    = p ( __yaml_skip_sp text p n )
    ? & < p n == ( nurl_str_at text n p ) 93 { ^ @ __YFlow { arr + p 1 T } } {}
    ~ & ! done ok {
        : __YFlow ev ( __yaml_flow_value text n p + depth 1 )
        ? ! . ev ok { = ok F = done T } {
            ( json_arr_push arr . ev val )
            = p ( __yaml_skip_sp text . ev pos n )
            ? >= p n { = ok F = done T } {
                : i c ( nurl_str_at text n p )
                ? == c 44 {
                    // (a comma after the last one adds nothing)
                    = p ( __yaml_skip_sp text + p 1 n )
                    ? == ( nurl_str_at text n p ) 93 { ^ @ __YFlow { arr + p 1 T } } {}
                } {
                    ? == c 93 { = p + p 1 = done T } {
                        = ok F = done T
                    }
                }
            }
        }
    }
    ^ @ __YFlow { arr p ok }
}

@ __yaml_flow_map s text i n i pos i depth → __YFlow {
    : Json obj ( json_obj_new )
    : ~ __YKeys ks ( __ykeys_new )
    : ~ i p + pos 1
    : ~ b done F
    : ~ b ok T
    = p ( __yaml_skip_sp text p n )
    ? & < p n == ( nurl_str_at text n p ) 125 { ^ @ __YFlow { obj + p 1 T } } {}
    ~ & ! done ok {
        = p ( __yaml_skip_sp text p n )
        : __YFlow kv ( __yaml_flow_scalar text n p T )
        ? ! . kv ok { = ok F = done T } {
            : String keystr ( __yaml_json_as_key . kv val )
            = p ( __yaml_skip_sp text . kv pos n )
            : b nocolon | >= p n != ( nurl_str_at text n p ) 58
            ? nocolon { = ok F = done T } {
                = p ( __yaml_skip_sp text + p 1 n )
                : __YFlow vv ( __yaml_flow_value text n p + depth 1 )
                ? ! . vv ok { = ok F = done T } {
                    ? ! ( __yaml_put obj ks keystr . vv val ) { ^ @ __YFlow { obj p F } } {}
                    = p ( __yaml_skip_sp text . vv pos n )
                    ? >= p n { = ok F = done T } {
                        : i c ( nurl_str_at text n p )
                        ? == c 44 {
                            = p ( __yaml_skip_sp text + p 1 n )
                            ? == ( nurl_str_at text n p ) 125 { ^ @ __YFlow { obj + p 1 T } } {}
                        } {
                            ? == c 125 { = p + p 1 = done T } {
                                = ok F = done T
                            }
                        }
                    }
                }
            }
        }
    }
    ^ @ __YFlow { obj p ok }
}

// Parse a flow collection that spans the whole `text` (leading char is
// '[' or '{'); anything after the close is an error.
@ __yaml_parse_flow s text → !Json YamlErr {
    : i n ( nurl_str_len text )
    : __YFlow r ( __yaml_flow_value text n 0 0 )
    ? & . r ok >= ( __yaml_skip_sp text . r pos n ) n { ^ @ !Json YamlErr { T . r val } } {}
    ^ @ !Json YamlErr { F @ YamlErr { YamlSyntax } }
}

// ── Block parser (indentation-driven, over normalized lines) ──────────

@ __yp_indent_at inout YamlParser p i idx → i {
    ? | < idx 0 >= idx . p count { ^ -1 } {}
    : ?YamlLine lo ( vec_get [YamlLine] . p lines idx )
    ^ ?? lo { T l → . l indent F → -1 }
}

@ __yp_text_at inout YamlParser p i idx → s {
    ? | < idx 0 >= idx . p count { ^ `` } {}
    : ?YamlLine lo ( vec_get [YamlLine] . p lines idx )
    ^ ?? lo { T l → ( string_data . l text ) F → `` }
}

// Replace line `idx` with (newind, newtext); the old line is dropped.
@ __yp_rewrite_line inout YamlParser p i idx i newind String newtext → v {
    : b _s ( vec_set [YamlLine] . p lines idx @ YamlLine { newind newtext } )
}

@ __yaml_is_seq_item s text → b {
    : i n ( nurl_str_len text )
    ? == n 0 { ^ F } {}
    ? != ( nurl_str_at text n 0 ) 45 { ^ F } {}
    ? == n 1 { ^ T } {}
    : i c ( nurl_str_at text n 1 )
    ^ | == c 32 == c 9
}

// Index of the key/value `:` (followed by space or end), outside brackets
// and quotes; -1 if none → the line is not a block map entry.
@ __yaml_find_kv_colon s text → i {
    : i n ( nurl_str_len text )
    : ~ __YScan at @ __YScan { 0 0 T F }
    : ~ i k 0
    ~ < k n {
        ? & & == . at quote 0 == . at depth 0 & == ( nurl_str_at text n k ) 58 ( __yaml_gap text n k ) { ^ k } {}
        = k ( __yaml_step at text n k )
    }
    ^ -1
}

@ __yaml_parse_node inout YamlParser p i min_indent → Json {
    : i idx . p cur
    ? >= idx . p count { ^ @ Json { JNull } } {}
    : i ind ( __yp_indent_at p idx )
    ? < ind min_indent { ^ @ Json { JNull } } {}
    : s text ( __yp_text_at p idx )
    ? ( __yaml_is_seq_item text ) { ^ ( __yaml_parse_seq p ind ) } {}
    ? >= ( __yaml_find_kv_colon text ) 0 { ^ ( __yaml_parse_map p ind ) } {}
    = . p cur + . p cur 1
    ^ ( __yaml_scalar_to_json p text )
}

@ __yaml_parse_map inout YamlParser p i ind → Json {
    : Json obj ( json_obj_new )
    : ~ __YKeys ks ( __ykeys_new )
    : ~ b more T
    ~ more {
        : i idx . p cur
        ? >= idx . p count { = more F } {
            : i lind ( __yp_indent_at p idx )
            ? != lind ind { = more F } {
                : s text ( __yp_text_at p idx )
                : i col ( __yaml_find_kv_colon text )
                ? < col 0 { = more F } {
                    : i tn ( nurl_str_len text )
                    : String keyraw ( __yaml_rtrim ( __yaml_substr text 0 col ) )
                    : Json keyj ( __yaml_scalar_to_json p ( string_data keyraw ) )
                    : String key ( __yaml_json_as_key keyj )
                    : i rstart ( __yaml_skip_sp text + col 1 tn )
                    = . p cur + . p cur 1
                    : ~ Json val @ Json { JNull }
                    ? < rstart tn {
                        : String rests ( __yaml_substr text rstart - tn rstart )
                        = val ( __yaml_scalar_to_json p ( string_data rests ) )
                    } {
                        : i nind ( __yp_indent_at p . p cur )
                        : s ntext ( __yp_text_at p . p cur )
                        : b seqsame & == nind ind ( __yaml_is_seq_item ntext )
                        ? seqsame { = val ( __yaml_parse_seq p ind ) } { = val ( __yaml_parse_node p + ind 1 ) }
                    }
                    ? ! ( __yaml_put obj ks key val ) { = . p err 1 } {}
                }
            }
        }
    }
    ^ obj
}

@ __yaml_parse_seq inout YamlParser p i ind → Json {
    : Json arr ( json_arr_new )
    : ~ b more T
    ~ more {
        : i idx . p cur
        ? >= idx . p count { = more F } {
            : i lind ( __yp_indent_at p idx )
            ? != lind ind { = more F } {
                : s text ( __yp_text_at p idx )
                ? ! ( __yaml_is_seq_item text ) { = more F } {
                    : i tn ( nurl_str_len text )
                    : i after ( __yaml_skip_sp text 1 tn )
                    : ~ Json item @ Json { JNull }
                    ? >= after tn {
                        = . p cur + . p cur 1
                        = item ( __yaml_parse_node p + ind 1 )
                    } {
                        : i ccol + ind after
                        : String rest ( __yaml_substr text after - tn after )
                        ( __yp_rewrite_line p idx ccol rest )
                        = item ( __yaml_parse_node p ccol )
                    }
                    ( json_arr_push arr item )
                }
            }
        }
    }
    ^ arr
}

@ yaml_parse s src → !Json YamlErr {
    : ( Vec YamlLine ) lines ( vec_new [YamlLine] )
    : i splerr ( __yaml_split_lines src lines )
    ? != splerr 0 {
        ^ @ !Json YamlErr { F ( __yaml_errcode splerr ) }
    } {}
    : i nlines ( vec_len [YamlLine] lines )
    ? == nlines 0 {
        ^ @ !Json YamlErr { T @ Json { JNull } }
    } {}
    // The parser is a local the block parser advances in place (`inout`);
    // the lines move into it and go with it.
    : ~ YamlParser p @ YamlParser { lines nlines 0 0 }
    : Json root ( __yaml_parse_node p 0 )
    : i consumed . p cur
    : i perr . p err
    ? | != perr 0 < consumed nlines {
        ^ @ !Json YamlErr { F @ YamlErr { YamlSyntax } }
    } {}
    ^ @ !Json YamlErr { T root }
}

// ── Serializer (block style) ──────────────────────────────────────────

@ __yaml_indent String out i n → v {
    : ~ i k 0
    ~ < k n { ( string_push_char out 32 ) = k + k 1 }
}

@ __yaml_is_indicator i c → b {
    ? == c 45 { ^ T } {}  // -
    ? == c 63 { ^ T } {}  // ?
    ? == c 58 { ^ T } {}  // :
    ? == c 44 { ^ T } {}  // ,
    ? == c 91 { ^ T } {}  // [
    ? == c 93 { ^ T } {}  // ]
    ? == c 123 { ^ T } {}  // {
    ? == c 125 { ^ T } {}  // }
    ? == c 35 { ^ T } {}  // #
    ? == c 38 { ^ T } {}  // &
    ? == c 42 { ^ T } {}  // *
    ? == c 33 { ^ T } {}  // !
    ? == c 124 { ^ T } {}  // |
    ? == c 62 { ^ T } {}  // >
    ? == c 39 { ^ T } {}  // '
    ? == c 34 { ^ T } {}  // "
    ? == c 37 { ^ T } {}  // %
    ? == c 64 { ^ T } {}  // @
    ? == c 96 { ^ T } {}  // `
    ^ F
}

// True when `raw` can be emitted as a bare plain scalar and read back as
// the identical string (no quoting needed).
@ __yaml_plain_safe s raw → b {
    : i n ( nurl_str_len raw )
    ? == n 0 { ^ F } {}
    : i c0 ( nurl_str_at raw n 0 )
    ? ( __yaml_is_indicator c0 ) { ^ F } {}
    ? != 0 ( nurl_str_starts raw `...` ) { ^ F } {}  // the end of a document
    : i clast ( nurl_str_at raw n - n 1 )
    ? | | | == c0 32 == clast 32 == c0 9 == clast 9 { ^ F } {}
    : ~ i k 0
    : ~ b safe T
    ~ & safe < k n {
        : i c ( nurl_str_at raw n k )
        ? | < c 32 == c 127 { = safe F } {
            ? == c 58 {
                : i nx ( nurl_str_at raw n + k 1 )
                : b atend == + k 1 n
                ? | atend | == nx 32 == nx 9 { = safe F } {}
            } {
                ? == c 35 {
                    : i pv ( nurl_str_at raw n - k 1 )
                    ? | == pv 32 == pv 9 { = safe F } {}
                } {}
            }
        }
        = k + k 1
    }
    ? ! safe { ^ F } {}
    ? ( __yaml_eq_ci raw `null` ) { ^ F } {}
    ? == 1 ( nurl_str_eq raw `~` ) { ^ F } {}
    ? ( __yaml_eq_ci raw `true` ) { ^ F } {}
    ? ( __yaml_eq_ci raw `false` ) { ^ F } {}
    ^ ! ( __yaml_reads_typed raw )
}

// Text another parser reads as something else than text: a number in any
// spelling (`0x1f`, `.inf`, `1_000`, YAML 1.1's `12:30` and `2024-01-01`), or
// one of YAML 1.1's words for true and false. Quoted, it is text for all.
@ __yaml_reads_typed s raw → b {
    : i n ( nurl_str_len raw )
    : i c0 ( nurl_str_at raw n 0 )
    ? | ( __yaml_is_digit c0 ) & | ( __yaml_is_sign c0 ) == c0 46 > n 1 {
        : ~ i k 0
        : ~ b word T
        ~ & word < k n {
            : i c ( nurl_str_at raw n k )
            = word | | | != 0 ( is_alpha c ) ( __yaml_is_digit c ) ( __yaml_is_sign c ) | == c 46 | == c 58 == c 95
            = k + k 1
        }
        ^ word
    } {}
    // (`=` and `<<` are the "value" and "merge" keys)
    ? | ( nurl_str_eq raw `=` ) ( nurl_str_eq raw `<<` ) { ^ T } {}
    ^ | | | ( __yaml_eq_ci raw `yes` ) ( __yaml_eq_ci raw `no` ) | ( __yaml_eq_ci raw `on` ) ( __yaml_eq_ci raw `off` ) | ( __yaml_eq_ci raw `y` ) ( __yaml_eq_ci raw `n` )
}

@ __yaml_emit_dquoted String out ( Slice u ) raw → v {
    ( string_push_char out 34 )
    : i n ( slice_len [u] raw )
    : ~ i k 0
    ~ < k n {
        : i c # i ( slice_at [u] raw k )
        ? == c 34 { ( string_push_char out 92 ) ( string_push_char out 34 ) } {
            ? == c 92 { ( string_push_char out 92 ) ( string_push_char out 92 ) } {
                ? == c 10 { ( string_push_char out 92 ) ( string_push_char out 110 ) } {
                    ? == c 9 { ( string_push_char out 92 ) ( string_push_char out 116 ) } {
                        ? == c 13 { ( string_push_char out 92 ) ( string_push_char out 114 ) } {
                            ? | < c 32 == c 127 {
                                ( string_push_str out `\x` )
                                ( string_push_char out + 48 / c 16 )
                                : i lo % c 16
                                ( string_push_char out ? < lo 10 + 48 lo + 55 lo )
                            } { ( string_push_char out c ) }
                        } } } } }
        = k + k 1
    }
    ( string_push_char out 34 )
}

@ __yaml_render_string String out String text → v {
    : s raw ( string_data text )
    // (a text with a zero byte in it is longer than its C string)
    ? & == ( nurl_str_len raw ) ( string_len text ) ( __yaml_plain_safe raw ) { ( string_push_str out raw ) } { ( __yaml_emit_dquoted out ( string_bytes text ) ) }
}

@ __yaml_render_scalar String out Json j → v {
    ?? j {
        JNull → ( string_push_str out `null` )
        JBool b → ( string_push_str out ? b `true` `false` )
        JNum s → ( string_push_str out ( string_data s ) )
        JStr s → ( __yaml_render_string out s )
        _ → {}
    }
}

// Emit the right-hand side of a `key:` or `-`: ` scalar\n`, ` []`/` {}`
// for empties, or `\n` + a nested block at `child`.
@ __yaml_emit_valpart String out Json val i child → v {
    ?? val {
        JArr v → {
            ? == 0 ( vec_len [Json] v ) { ( string_push_str out ` []` ) ( string_push_char out 10 ) } {
                ( string_push_char out 10 )
                ( __yaml_emit_seq out v child )
            }
        }
        JObj v → {
            ? == 0 ( vec_len [Json] v ) { ( string_push_str out ` {}` ) ( string_push_char out 10 ) } {
                ( string_push_char out 10 )
                ( __yaml_emit_map out v child )
            }
        }
        _ → {
            ( string_push_char out 32 )
            ( __yaml_render_scalar out val )
            ( string_push_char out 10 )
        }
    }
}

@ __yaml_emit_map String out ( Vec Json ) v i indent → v {
    : i n ( vec_len [Json] v )
    : ~ i k 0
    ~ < k n {
        ( __yaml_indent out indent )
        : ?Json ek ( vec_get [Json] v k )
        ?? ek { T jk → ( __yaml_render_scalar out jk ) F → {} }
        ( string_push_char out 58 )
        ? < + k 1 n {
            : ?Json ev ( vec_get [Json] v + k 1 )
            ?? ev { T jv → ( __yaml_emit_valpart out jv + indent 2 ) F → ( string_push_char out 10 ) }
        } {
            ( string_push_char out 10 )
        }
        = k + k 2
    }
}

@ __yaml_emit_seq String out ( Vec Json ) v i indent → v {
    : i n ( vec_len [Json] v )
    : ~ i k 0
    ~ < k n {
        ( __yaml_indent out indent )
        ( string_push_char out 45 )
        : ?Json e ( vec_get [Json] v k )
        ?? e { T jv → ( __yaml_emit_valpart out jv + indent 2 ) F → ( string_push_char out 10 ) }
        = k + k 1
    }
}

@ __yaml_emit_node String out Json j i indent → v {
    ?? j {
        JArr v → {
            ? == 0 ( vec_len [Json] v ) { ( __yaml_indent out indent ) ( string_push_str out `[]` ) ( string_push_char out 10 ) } { ( __yaml_emit_seq out v indent ) }
        }
        JObj v → {
            ? == 0 ( vec_len [Json] v ) { ( __yaml_indent out indent ) ( string_push_str out `{}` ) ( string_push_char out 10 ) } { ( __yaml_emit_map out v indent ) }
        }
        _ → {
            ( __yaml_indent out indent )
            ( __yaml_render_scalar out j )
            ( string_push_char out 10 )
        }
    }
}

@ yaml_stringify Json j → String {
    : String out ( string_new )
    ( __yaml_emit_node out j 0 )
    ^ out
}
