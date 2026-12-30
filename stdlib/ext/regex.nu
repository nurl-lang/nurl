// stdlib/ext/regex.nu — NFA-based regular expression engine (pure NURL)
//
// Matching never backtracks: a pattern compiles to a Thompson NFA of m
// states and one simulation of it reads the text left to right. A search
// costs O(n·m) for a text of n bytes, whatever the pattern and whatever
// the text; so do `regex_find_all`, `regex_replace` and `regex_split` over
// all their matches together ("Match engine" below says why).
//
// ── Pattern grammar ─────────────────────────────────────────────────
//
//   re        ::= alt
//   alt       ::= seq ('|' seq)*
//   seq       ::= atom*
//   atom      ::= base quant?
//   base      ::= '.' | char | escape | class | '(' alt ')' | '^' | '$'
//   quant     ::= '*' | '+' | '?'
//   class     ::= '[' '^'? class_item+ ']'
//   class_item::= char | char '-' char | escape        (`[\w.-]`, `[^\s"]`)
//   escape    ::= '\.' | '\*' | '\+' | '\?' | '\(' | '\)' | '\[' | '\]'
//               | '\|' | '\^' | '\$' | '\\' | '\/' | '\n' | '\t' | '\r'
//               | '\d' (digits 0-9) | '\D' (non-digits)
//               | '\w' (word: [A-Za-z0-9_]) | '\W' (non-word)
//               | '\s' (whitespace: space/tab/cr/lf) | '\S' (non-ws)
//
// Nothing else: a letter or a digit after `\` that is not above (`\b`, `\1`),
// a counted repeat (`a{2}`), a lazy one (`a+?`) and `(?…)` are BadFormat, so
// that a pattern written for another engine is refused and not taken for text.
// So is a pattern whose groups nest more than 1,000 deep (REGEX_MAX_NEST).
//
// `.` matches any byte except `\n`. Anchors `^` and `$` are zero-width
// and match only at text start / end (no multiline mode). All
// quantifiers are greedy. Capture groups ARE supported: `(` … `)` both
// groups for precedence and records the span, readable through
// `regex_find_caps` and substitutable through `regex_expand`.
//
// ── API ─────────────────────────────────────────────────────────────
//
//   ( regex_compile pattern )       → ! Regex ParseErr
//   ( regex_test    r text )        → b              any match anywhere
//   ( regex_match   r text )        → b              entire text matches
//   ( regex_find    r text )        → ? Match        leftmost match
//   ( regex_find_caps r text slots ) → ? Match       …with capture groups
//   ( regex_ngroups r )             → i              capture groups in it
//   ( regex_expand  text slots tmpl ) → String       expand `&` / `\1`
//   ( regex_expand_into out text slots tmpl ) → v    …onto the end of `out`
//   ( regex_find_all r text )       → ( Vec Match )  non-overlapping
//   ( regex_find_all_in r text out ) → v             …of a slice, onto the end
//                                                    of a ( Vec Match )
//   ( regex_replace  r text repl )  → String         non-overlapping replace
//   ( regex_split    r text )       → ( Vec String ) split on matches
//   ( regex_scan     r )            → RegexScan      searches that share their
//   ( regex_scan_caps r )           → RegexScan      work, with groups or not:
//   ( regex_first  scan text )      → ? Match        the first match of a text
//   ( regex_next   scan text )      → ? Match        …and the one after it
//   ( regex_next_from scan text i ) → ? Match        …and the one from `i` on
//   ( regex_groups scan slots )     → v              the last match's groups
//                                        (`text` is a slice, `string_bytes`)
//   ( regex_free     r )            → v   early release (optional: the last
//                                        owner of a Regex releases it)
//
// `Match { i start, i len }` is a half-open span over the original text
// (text bytes [start, start+len)). Use `string_substr` on the text to
// project it to a String. A match is the leftmost one, and of those the
// longest. After an empty match the scan goes on one byte further, so
// find_all / replace / split always end; split cuts at no empty match.
//
// ── Errors ──────────────────────────────────────────────────────────
//
//   ParseErr::Empty           → empty pattern
//   ParseErr::BadFormat       → malformed pattern
//   ParseErr::TrailingGarbage → unmatched `)` or `]`

$ `stdlib/core/errors.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/ext/regex_table.nu`

// ── State kinds ─────────────────────────────────────────────────────
// 0 = Match  (accept; out1/out2 unused)
// 1 = Bytes  (a = its byte set's offset in `sets`; out1 = next on
//            consume; out2 = the byte, when the set is one literal)
// 4 = Anchor (a = 0 for '^', 1 for '$'; out1 = next, zero-width)
// 5 = Split  (out1, out2 are both ε-successors, out1 preferred)
// 6 = Eps    (out1 = next, zero-width) — the parser's glue between
//            fragments; a compiled pattern holds none
// 7 = Save   (a = capture slot; out1 = next, zero-width) — records the
//            current position into the thread's slots, which is how a
//            group's span survives to the end of the match

// ── Public types ────────────────────────────────────────────────────

: Match { i start i len }

// Regex is an opaque handle to a RegexImpl in an rcbox: every copy is the
// same compiled pattern, and the last owner releases it (Regex_drop) —
// nothing to free by hand. Single-field struct fits in i64, which is
// required for `! Regex ParseErr` to take the narrow-enum tag-fold path.
//
// `nullable` and the first two byte sets answer "can a match begin here?"
// without running the NFA: whether an empty one can, by which anchors hold
// at the position (bit `at_start + 2 * at_end`, __rx_place), and the bytes
// one can begin with past the text's start (the set at 0) and at it (4).
: RegexImpl {
    ( Vec i ) states  // 4 words/state: kind, a, out1, out2
    ( Vec i ) sets  // byte sets, 4 words (256 bits) each
    ( Vec u ) literal  // bytes every match begins with (may be empty)
    i nullable  // bit k: an empty match exists at place k
    i start
    i nstates
    i nlive  // Bytes states: the most threads one position holds
    i ngroups  // capture groups, numbered by opening paren
}

: Regex { ( Shared RegexImpl ) ctl }

// Parser state — a local of regex_compile the parser advances in place
// (`inout`).
: RxParser {
    s pat
    i len
    i pos
    ( Vec i ) states
    ( Vec i ) sets
    i nlive
    i ngroups
    i nest  // groups open where it is
}

// How deep groups may nest: a pattern may come from anyone, and is read by
// calls. (RE2 has the same; a pattern beyond it does not compile.)
: i REGEX_MAX_NEST 1000

// ── State table helpers ─────────────────────────────────────────────

@ __rx_add_state inout RxParser p i kind i a i out1 i out2 → i {
    : ( Vec i ) st . p states
    : i n / ( vec_len [i] st ) 4
    ( vec_push [i] st kind )
    ( vec_push [i] st a )
    ( vec_push [i] st out1 )
    ( vec_push [i] st out2 )
    ^ n
}

// Patch the exit state's out1 (uniform fragment-exit convention).
@ __rx_patch_exit inout RxParser p i exit_idx i target → v {
    : ( Vec i ) st . p states
    ( vec_put [i] st + * exit_idx 4 2 target )
}

// ── Byte sets ───────────────────────────────────────────────────────
// A set is 256 bits in four words, named by its offset in `sets`: testing
// a byte is one load, however the class was written.

// A new empty set.
@ __rx_set_new inout RxParser p → i {
    : ( Vec i ) sets . p sets
    : i at ( vec_len [i] sets )
    : b _r ( vec_resize_zeroed [i] sets + at 4 )
    ^ at
}

// Add the bytes lo..hi (none when lo > hi).
@ __rx_set_add inout RxParser p i at i lo i hi → v {
    : ( Vec i ) sets . p sets
    : ~ i c ? < lo 0 0 lo
    ~ & <= c hi < c 256 {
        : i w + at >> c 6
        ( vec_put [i] sets w | ( vec_at [i] sets w ) << 1 & c 63 )
        = c + c 1
    }
}

// Add every byte of the set at `from`.
@ __rx_set_union ( Vec i ) sets i at i from → v {
    : ~ i k 0
    ~ < k 4 {
        ( vec_put [i] sets + at k | ( vec_at [i] sets + at k ) ( vec_at [i] sets + from k ) )
        = k + k 1
    }
}

@ __rx_set_negate inout RxParser p i at → v {
    : ( Vec i ) sets . p sets
    : ~ i k 0
    ~ < k 4 {
        ( vec_put [i] sets + at k ^^ ( vec_at [i] sets + at k ) -1 )
        = k + k 1
    }
}

// The set of \d, \D, \w, \W, \s or \S.
@ __rx_builtin_set inout RxParser p i which → i {
    // which: 0=\d 1=\D 2=\w 3=\W 4=\s 5=\S
    : i at ( __rx_set_new p )
    ? <= which 3 { ( __rx_set_add p at 48 57 ) } {}
    ? | == which 2 == which 3 {
        ( __rx_set_add p at 65 90 )
        ( __rx_set_add p at 97 122 )
        ( __rx_set_add p at 95 95 )
    } {}
    ? >= which 4 {
        ( __rx_set_add p at 9 10 )
        ( __rx_set_add p at 13 13 )
        ( __rx_set_add p at 32 32 )
    } {}
    ? == 1 & which 1 { ( __rx_set_negate p at ) } {}
    ^ at
}

// ── Parser cursor helpers ───────────────────────────────────────────

@ __rx_eof inout RxParser p → b { ^ >= . p pos . p len }

@ __rx_peek inout RxParser p → i {
    ? ( __rx_eof p ) { ^ -1 } {}
    ^ ( nurl_str_at . p pat . p len . p pos )
}

@ __rx_bump inout RxParser p → i {
    : i c ( __rx_peek p )
    = . p pos + . p pos 1
    ^ c
}

// ── Escape decode ───────────────────────────────────────────────────
// The byte an escape stands for (0..255), or 256 + the offset of the set
// it stands for; -1 when the pattern ends at the backslash, or a letter or a
// digit follows that stands for nothing here (`\b`, `\1`): taken for itself it
// was a pattern that never matched what it was written for.

@ __rx_decode_escape inout RxParser p → i {
    : i c ( __rx_bump p )
    // Whitespace literals
    ? == c 110 { ^ 10 } {}  // \n
    ? == c 116 { ^ 9 } {}  // \t
    ? == c 114 { ^ 13 } {}  // \r
    ? == c 102 { ^ 12 } {}  // \f
    ? == c 118 { ^ 11 } {}  // \v
    ? == c 48 { ^ 0 } {}  // \0
    // Built-in classes
    : ~ i which -1
    ? == c 100 { = which 0 } {}  // \d
    ? == c 68 { = which 1 } {}  // \D
    ? == c 119 { = which 2 } {}  // \w
    ? == c 87 { = which 3 } {}  // \W
    ? == c 115 { = which 4 } {}  // \s
    ? == c 83 { = which 5 } {}  // \S
    ? >= which 0 { ^ + 256 ( __rx_builtin_set p which ) } {}
    // A metacharacter, or any other sign: the escaped byte itself.
    ? | != 0 ( is_alpha c ) != 0 ( is_digit c ) { ^ -1 } {}
    ^ c
}

// ── NFA fragment ─────────────────────────────────────────────────────
// A fragment encodes (entry_state_idx, exit_state_idx) as one i64:
// (entry << 32) | (exit & 0xFFFFFFFF). Both fit in 32 bits — patterns
// with 4-billion states are not a concern.

@ __frag i en i ex → i { ^ | * en 4294967296 & ex 4294967295 }

@ __frag_entry i f → i { ^ / f 4294967296 }

@ __frag_exit i f → i { ^ & f 4294967295 }

// ── Emit primitives ─────────────────────────────────────────────────
// Convention: every fragment's "exit" is a state whose out1 is unset
// and gets patched by the next concat.

// One byte out of the set at `at`; `c` names it when it is a literal.
@ __emit_set inout RxParser p i at i c → i {
    : i s2 ( __rx_add_state p 6 0 -1 -1 )
    : i s1 ( __rx_add_state p 1 at s2 c )
    = . p nlive + . p nlive 1
    ^ ( __frag s1 s2 )
}

@ __emit_char inout RxParser p i c → i {
    : i at ( __rx_set_new p )
    ( __rx_set_add p at c c )
    ^ ( __emit_set p at c )
}

@ __emit_any inout RxParser p → i {
    : i at ( __rx_set_new p )
    ( __rx_set_add p at 10 10 )
    ( __rx_set_negate p at )
    ^ ( __emit_set p at -1 )
}

@ __emit_anchor inout RxParser p i which → i {
    : i s2 ( __rx_add_state p 6 0 -1 -1 )
    : i s1 ( __rx_add_state p 4 which s2 -1 )
    ^ ( __frag s1 s2 )
}

@ __emit_concat inout RxParser p i fa i fb → i {
    ( __rx_patch_exit p ( __frag_exit fa ) ( __frag_entry fb ) )
    ^ ( __frag ( __frag_entry fa ) ( __frag_exit fb ) )
}

@ __emit_alt inout RxParser p i fa i fb → i {
    : i merge ( __rx_add_state p 6 0 -1 -1 )
    ( __rx_patch_exit p ( __frag_exit fa ) merge )
    ( __rx_patch_exit p ( __frag_exit fb ) merge )
    : i split ( __rx_add_state p 5 0 ( __frag_entry fa ) ( __frag_entry fb ) )
    ^ ( __frag split merge )
}

@ __emit_star inout RxParser p i fa → i {
    : i merge ( __rx_add_state p 6 0 -1 -1 )
    : i split ( __rx_add_state p 5 0 ( __frag_entry fa ) merge )
    ( __rx_patch_exit p ( __frag_exit fa ) split )
    ^ ( __frag split merge )
}

@ __emit_plus inout RxParser p i fa → i {
    : i merge ( __rx_add_state p 6 0 -1 -1 )
    : i split ( __rx_add_state p 5 0 ( __frag_entry fa ) merge )
    ( __rx_patch_exit p ( __frag_exit fa ) split )
    ^ ( __frag ( __frag_entry fa ) merge )
}

@ __emit_optional inout RxParser p i fa → i {
    : i merge ( __rx_add_state p 6 0 -1 -1 )
    : i split ( __rx_add_state p 5 0 ( __frag_entry fa ) merge )
    ( __rx_patch_exit p ( __frag_exit fa ) merge )
    ^ ( __frag split merge )
}

// ── Pattern parser (recursive descent) ──────────────────────────────
// Returns a fragment encoded as i, or -1 on parse error. The caller
// translates -1 into ParseErr::BadFormat.

@ __parse_class inout RxParser p → i {
    // ASSUMES position past '['. Builds a set and emits a state testing
    // it. Returns the fragment, or -1 on error.
    : ~ b neg F
    ? == ( __rx_peek p ) 94 {
        = . p pos + . p pos 1
        = neg T
    } {}
    : i at ( __rx_set_new p )
    : ~ i items 0
    ~ T {
        ? ( __rx_eof p ) { ^ -1 } {}
        : i c ( __rx_bump p )
        ? == c 93 { break } {}  // ']'
        = items + items 1
        : i lo ? == c 92 ( __rx_decode_escape p ) c
        ? < lo 0 { ^ -1 } {}
        ? >= lo 256 {
            ( __rx_set_union . p sets at - lo 256 )
            continue
        } {}
        // Possibly a range like 'a-z'; a '-' before the ']' is itself.
        : ~ i hi lo
        : i p2 + . p pos 1
        ? & & == ( __rx_peek p ) 45 < p2 . p len != ( nurl_str_at . p pat . p len p2 ) 93 {
            = . p pos p2  // consume '-'
            : i nx ( __rx_bump p )
            = hi ? == nx 92 ( __rx_decode_escape p ) nx
            ? | >= hi 256 < hi 0 { ^ -1 } {}
        } {}
        ( __rx_set_add p at lo hi )
    }
    ? == items 0 { ^ -1 } {}
    ? neg { ( __rx_set_negate p at ) } {}
    ^ ( __emit_set p at -1 )
}

// Forward declaration via mutual recursion: __parse_alt and __parse_atom
// reference each other through __parse_seq.

// Does a counted repeat, `{2}`, `{1,}`, `{,3}` or `{1,3}`, stand here? The grammar has
// none, and taken for text it matched itself. A `{` of any other kind is text.
@ __rx_counted inout RxParser p → b {
    ? | ( __rx_eof p ) != ( __rx_peek p ) 123 { ^ F } {}
    : ~ i at + . p pos 1
    : ~ i digits 0
    ~ & < at . p len != 0 ( is_digit ( nurl_str_at . p pat . p len at ) ) { = at + at 1 = digits + digits 1 }
    ? & < at . p len == ( nurl_str_at . p pat . p len at ) 44 { = at + at 1 } {}
    ~ & < at . p len != 0 ( is_digit ( nurl_str_at . p pat . p len at ) ) { = at + at 1 = digits + digits 1 }
    ^ & & > digits 0 < at . p len == ( nurl_str_at . p pat . p len at ) 125
}

@ __parse_atom inout RxParser p → i {
    ? ( __rx_eof p ) { ^ -1 } {}
    : i c ( __rx_peek p )
    : ~ i frag -1
    ? == c 46 {  // '.'
        = . p pos + . p pos 1
        = frag ( __emit_any p )
    } {
        ? == c 94 {  // '^'
            = . p pos + . p pos 1
            = frag ( __emit_anchor p 0 )
        } {
            ? == c 36 {  // '$'
                = . p pos + . p pos 1
                = frag ( __emit_anchor p 1 )
            } {
                ? == c 40 {  // '('
                    = . p pos + . p pos 1
                    // Number the group at its OPENING paren, before the
                    // body is parsed, so nested groups number the way
                    // every regex dialect promises: `((a)(b))` is 1, 2, 3.
                    = . p ngroups + . p ngroups 1
                    : i g . p ngroups
                    ? >= . p nest REGEX_MAX_NEST { ^ -1 } {}
                    = . p nest + . p nest 1
                    : i inner ( __parse_alt p )
                    = . p nest - . p nest 1
                    ? < inner 0 { ^ -1 } {}
                    ? != ( __rx_peek p ) 41 { ^ -1 } {}
                    = . p pos + . p pos 1
                    : i s_open ( __rx_add_state p 7 * 2 g -1 -1 )
                    : i s_close ( __rx_add_state p 7 + * 2 g 1 -1 -1 )
                    : i f_open ( __frag s_open s_open )
                    : i f_close ( __frag s_close s_close )
                    = frag ( __emit_concat p ( __emit_concat p f_open inner ) f_close )
                } {
                    ? == c 91 {  // '['
                        = . p pos + . p pos 1
                        : i fc ( __parse_class p )
                        ? < fc 0 { ^ -1 } {}
                        = frag fc
                    } {
                        ? == c 92 {  // '\\'
                            = . p pos + . p pos 1
                            : i enc ( __rx_decode_escape p )
                            ? < enc 0 { ^ -1 } {}
                            = frag ? >= enc 256 ( __emit_set p - enc 256 -1 ) ( __emit_char p enc )
                        } {
                            // Reject metachars that should not appear at atom start.
                            ? | | | | | == c 42 == c 43 == c 63 == c 41 == c 124 == c 93 { ^ -1 } {}
                            = . p pos + . p pos 1
                            = frag ( __emit_char p c )
                        }
                    }
                }
            }
        }
    }
    // Quantifier
    ? < frag 0 { ^ -1 } {}
    ? ( __rx_counted p ) { ^ -1 } {}
    ? ! ( __rx_eof p ) {
        : i q ( __rx_peek p )
        ? == q 42 { = . p pos + . p pos 1 = frag ( __emit_star p frag ) } {
            ? == q 43 { = . p pos + . p pos 1 = frag ( __emit_plus p frag ) } {
                ? == q 63 { = . p pos + . p pos 1 = frag ( __emit_optional p frag ) } {}
            }
        }
    } {}
    ^ frag
}

@ __parse_seq inout RxParser p → i {
    // Empty seq → epsilon fragment (one Eps state pointing nowhere; will
    // be patched).
    : ~ i acc -1
    : ~ b done F
    ~ ! done {
        ? ( __rx_eof p ) { = done T } {
            : i c ( __rx_peek p )
            ? | == c 124 == c 41 { = done T } {
                : i atom ( __parse_atom p )
                ? < atom 0 { ^ -1 } {}
                ? < acc 0 { = acc atom } { = acc ( __emit_concat p acc atom ) }
            }
        }
    }
    ? < acc 0 {
        // Empty seq → single Eps state.
        : i s1 ( __rx_add_state p 6 0 -1 -1 )
        = acc ( __frag s1 s1 )
    } {}
    ^ acc
}

@ __parse_alt inout RxParser p → i {
    : i first ( __parse_seq p )
    ? < first 0 { ^ -1 } {}
    : ~ i acc first
    : ~ b done F
    ~ ! done {
        ? ( __rx_eof p ) { = done T } {
            ? != ( __rx_peek p ) 124 { = done T } {
                = . p pos + . p pos 1
                : i rhs ( __parse_seq p )
                ? < rhs 0 { ^ -1 } {}
                = acc ( __emit_alt p acc rhs )
            }
        }
    }
    ^ acc
}

// ── Compile entry ───────────────────────────────────────────────────

// The first state past a chain of Eps states from `q`; the chain is
// shortened to it, so all the walks together are linear.
@ __rx_target ( Vec i ) st i q → i {
    : ~ i t q
    ~ == 6 ( vec_at [i] st * t 4 ) { = t ( vec_at [i] st + * t 4 2 ) }
    : ~ i k q
    ~ != k t {
        : i next ( vec_at [i] st + * k 4 2 )
        ( vec_put [i] st + * k 4 2 t )
        = k next
    }
    ^ t
}

// Drop the parser's Eps glue from the states, in place: a state moves down
// to its number among the ones kept, and `num` holds it for every state
// there was (for an Eps, of the state its chain ends in).
@ __rx_link ( Vec i ) st ( Vec i ) num → v {
    : i n ( vec_len [i] num )
    : ~ i kept 0
    : ~ i q 0
    ~ < q n {
        ? != 6 ( vec_at [i] st * q 4 ) {
            ( vec_put [i] num q kept )
            = kept + kept 1
        } {}
        = q + q 1
    }
    = q 0
    ~ < q n {
        ? == 6 ( vec_at [i] st * q 4 ) {
            ( vec_put [i] num q ( vec_at [i] num ( __rx_target st q ) ) )
        } {}
        = q + q 1
    }
    = q 0
    : ~ i to 0
    ~ < q n {
        : i from * q 4
        : i kind ( vec_at [i] st from )
        ? != kind 6 {
            : i out1 ( vec_at [i] st + from 2 )
            : i out2 ( vec_at [i] st + from 3 )
            ( vec_put [i] st to kind )
            ( vec_put [i] st + to 1 ( vec_at [i] st + from 1 ) )
            ( vec_put [i] st + to 2 ? < out1 0 -1 ( vec_at [i] num out1 ) )
            ( vec_put [i] st + to 3 ? == kind 5 ( vec_at [i] num out2 ) out2 )
            = to + to 4
        } {}
        = q + q 1
    }
    : b _t ( vec_truncate [i] st to )
}

// Walk what `start` reaches without reading a byte, for all four places
// (`__rx_place`) at once: a state is entered with the set of places whose
// anchors let the walk through, bit k for place k. The byte sets reached
// at places 0 and 1 are gathered into the sets at 0 and 4; the places
// Match is reached at come back.
@ __rx_reach ( Vec i ) states ( Vec i ) sets i start i nstates → i {
    : ( Vec i ) seen ( vec_zeroed [i] nstates )
    : ( Vec i ) todo ( vec_with_cap [i] 16 )
    : ~ i nullable 0
    ( vec_push [i] todo + * start 16 15 )
    ~ > ( vec_len [i] todo ) 0 {
        : i top - ( vec_len [i] todo ) 1
        : i e ( vec_at [i] todo top )
        : b _t ( vec_truncate [i] todo top )
        : i q >> e 4
        : i old ( vec_at [i] seen q )
        : ~ i places & & e 15 ^^ old -1
        ? == places 0 { continue } {}
        ( vec_put [i] seen q | old places )
        : i kind ( vec_at [i] states * q 4 )
        : i a ( vec_at [i] states + * q 4 1 )
        ? == kind 0 { = nullable | nullable places continue } {}
        ? == kind 1 {
            ? != 0 & places 1 { ( __rx_set_union sets 0 a ) } {}
            ? != 0 & places 2 { ( __rx_set_union sets 4 a ) } {}
            continue
        } {}
        ? == kind 4 { = places & places ? == a 0 10 12 } {}
        ? == kind 5 { ( vec_push [i] todo + * 16 ( vec_at [i] states + * q 4 3 ) places ) } {}
        ( vec_push [i] todo + * 16 ( vec_at [i] states + * q 4 2 ) places )
    }
    ^ nullable
}

// The bytes every match begins with: the literals up to the first state
// that leaves a choice (or asks for an anchor).
@ __rx_literal ( Vec i ) states i start → ( Vec u ) {
    : ( Vec u ) lit ( vec_with_cap [u] 16 )
    : ~ i q start
    ~ T {
        : i kind ( vec_at [i] states * q 4 )
        : i c ( vec_at [i] states + * q 4 3 )
        ? & == kind 1 >= c 0 { ( vec_push [u] lit # u c ) } {
            ? != kind 7 { break } {}
        }
        = q ( vec_at [i] states + * q 4 2 )
    }
    ^ lit
}

@ regex_compile s pattern → !Regex ParseErr {
    : i n ( nurl_str_len pattern )
    ? == n 0 {
        ^ @ !Regex ParseErr { F @ ParseErr { Empty } }
    } {}
    // Room for two states and one byte set per pattern byte, so few
    // patterns grow a table; __rx_reach fills the first two sets.
    : ~ RxParser p @ RxParser { pattern n 0 ( vec_with_cap [i] + 8 * n 8 ) ( vec_with_cap [i] + 8 * n 4 ) 0 0 0 }
    : i _start ( __rx_set_new p )
    : i _later ( __rx_set_new p )
    : i frag ( __parse_alt p )
    ? < frag 0 {
        ^ @ !Regex ParseErr { F @ ParseErr { BadFormat } }
    } {}
    ? < . p pos . p len {
        // Trailing `)` or `]` is not consumed by parser → reject.
        ^ @ !Regex ParseErr { F @ ParseErr { TrailingGarbage } }
    } {}
    // Patch the fragment exit to a fresh Match state.
    : i match_state ( __rx_add_state p 0 0 -1 -1 )
    ( __rx_patch_exit p ( __frag_exit frag ) match_state )
    : ( Vec i ) states . p states
    : ( Vec i ) num ( vec_zeroed [i] / ( vec_len [i] states ) 4 )
    ( __rx_link states num )
    : i start ( vec_at [i] num ( __frag_entry frag ) )
    : i nstates / ( vec_len [i] states ) 4
    : i nullable ( __rx_reach states . p sets start nstates )
    : ( Vec u ) literal ( __rx_literal states start )
    // The parser's tables move into the pattern.
    ^ @ !Regex ParseErr { T @ Regex { ( shared_new [RegexImpl] @ RegexImpl { . p states . p sets literal nullable start nstates . p nlive . p ngroups } ) } }
}

@ Regex_share Regex r → Regex { ^ @ Regex { ( shared_clone [RegexImpl] . r ctl ) } }

@ Regex_drop sink Regex r → v {}

// Let go of `r` now rather than at the end of its owner's scope.
@ regex_free sink Regex r → v {}

// ── Match engine ────────────────────────────────────────────────────
// One simulation finds the leftmost-longest match (a Pike VM). It walks
// the text once, holding a list of threads — an NFA state, the position
// its match began at and, when asked for, its capture slots — and adds a
// new thread at each position until a match is found. The list is ordered
// by where the match began, then by preference, and a state is entered
// once per position, by the first thread to get there. So:
//
//   - a position costs O(m), a search O(n·m);
//   - a thread that loses a state to one that began earlier loses
//     nothing: either both reach Match, and the leftmost wins, or neither;
//   - reaching Match ends every thread that began later, and seeding; the
//     rest go on, to make the match longer or replace it by one further
//     left. The search ends when no thread is left.
//
// Where no thread is live, the text is skipped to the next byte a match
// can begin with (`literal`, else the first byte set).
//
// Scanning for every match runs one search after another, each from the
// end of the last match. A search can read far past the match it settles
// on (`a|a+b` over `aaaa…` reads to the end for each `a`), and what it
// entered past its match is dead: had such a state led to Match, the match
// would have been longer. The scan keeps those (position, state) pairs in
// a bit table and no later search enters one again (T. Reps, "Maximal-munch
// tokenization in linear time", TOPLAS 20(2), 1998), so the searches of
// one scan cost O(n·m) together. The table starts once a search has read
// further past its match than the match is long; short of that the match
// itself pays for the reading, and most patterns never make a table.

// A search that keeps no groups goes over to a table after a while (a lazy
// DFA). What the thread list becomes at the next position depends on the
// list and on the byte read, not on where the matches began: so the list,
// with a number for each beginning in place of the position, is a state of
// the table, and the positions are kept beside it, one per number. A step is
// worked out by the simulation the first time and is one load after that,
// about a twentieth of the time. The simulation has the text's first and
// last position (where an anchor can hold), the start (building states takes
// longer than running a short text through), and what a scan reads far past
// a match (the bit table). The states are the run's own, up to a fixed
// memory; a text that makes new ones faster than it uses them goes back to
// the simulation for good.

// In a long text neither is asked first. ext/regex_table.nu marks the places
// where a match could begin, 64 bytes at a time, and reads on from those by a
// table of the pattern alone. What it reads for nothing is counted, and when it
// is as much as the text it has gone through, the rest of the text is the
// simulation's: so this costs O(n) at the most, besides. A pattern with an
// anchor, or of more than 256 states, has no such table; a search for groups
// goes this way to where its match begins.

// The state of one call's searches, or of a RegexScan. A Regex holds none
// of it, so any number of searches run over one Regex at once.
//
// `buf` is one block, in this order: per state, the round it was last
// entered in; the slots of the thread being advanced; the slots of the
// best match; the ε-walk's stack; the two thread lists. A thread is its
// state followed by its slots; slot 0 is where its match began. The
// block is made when the first search has a position to start from.
: RxRun {
    ( Vec i ) buf
    i nslots
    i round  // positions entered so far, over all searches: the cost, in units of m
    ( Vec i ) dead  // the bit table, a row of `( nstates + 63 ) / 64` words a position
    i dead_from  // the position of row 0
    i dead_rows
    i settled  // rows below this position are out of date
    i start  // the match found, [start, end)
    i end
    ? RxDfa dfa
    i dfa_at  // go over to the table from this round on
}

// What the searches of a long text have besides, and those that follow one
// another.
: RxHunt {
    // The quick way (ext/regex_table.nu), when there is one, and the matches
    // it has found that nobody has asked for yet: pairs of their ends.
    ( Vec RxTable ) quick
    b never  // the pattern has none
    b not_here  // it was given up in this text
    i gone  // how far into the text it has been, or -1
    ( Vec i ) ahead
    i ahead_at
    i ahead_n
    i ahead_from  // the next one is for a search from here
    i ahead_most  // how many to look for at once
}

// The table. A state is a row of `next`, one entry per byte class and one
// more, and is named by the row's offset. An entry is 0 while unknown; else
// `1 + hit + 2 * row` of the state it leads to, where the beginnings keep
// their numbers, or `-1 - at` of a move in `moves`: that value, how many
// beginnings there are after it, then the old number of each (`__RX_NEW` for
// the position itself). A state with `hit` was entered by reaching Match, by
// its last beginning. The row at 0 is the empty list of a search that goes on
// seeding, whose last entry leads to a fresh start; the row value -1 is the
// end of a search, and -2 one with nothing but a fresh start on its list: the
// text is skipped to where a match can begin.
: RxDfa {
    ( Vec u ) class  // per byte
    ( Vec i ) next
    ( Vec i ) states  // per state: where its key is in `keys`
    ( Vec i ) keys  // `seeding + 2 * hit`, beginnings, threads, then an NFA state and a number each
    ( Vec i ) index  // open hash table of the keys: 1 + a state's number
    ( Vec i ) moves
    ( Vec i ) begin  // where the match with each number began
    i width  // of a row
}

: i __RX_NEW -1

// The searches of a run go over to the table when they have entered this
// many positions, and its memory is this many words.
: i __RX_DFA_AFTER 200
: i __RX_DFA_WORDS 16384

// They go the quick way when they have entered this many, or, before that,
// where so many bytes are ahead.
: i __RX_QUICK_AFTER 200
: i __RX_QUICK_LONG 16384
: i __RX_QUICK_LEAST 512  // …and never for less than this, but to go on with it

@ _rx_run_new i nslots → RxRun {
    ^ @ RxRun { ( vec_new [i] ) nslots 0 ( vec_new [i] ) 0 0 0 0 0 @ ?RxDfa { F } ? == nslots 1 __RX_DFA_AFTER 9223372036854775807 }
}

@ _rx_hunt → RxHunt { ^ @ RxHunt { ( vec_new [RxTable] ) F F -1 ( vec_new [i] ) 0 0 -1 1 } }

// Which anchors hold at `at`: 1 for the text's start, 2 for its end.
inline @ __rx_place ( Slice u ) text i at → i {
    ^ + ? == at 0 1 0 ? == at . text len 2 0
}

// Whether a match can begin at `at`.
inline @ __rx_may_start * RegexImpl re ( Slice i ) sets ( Slice u ) text i at → b {
    : i place ( __rx_place text at )
    ? != 0 & 1 >> . re nullable place { ^ T } {}
    ^ & < at . text len ( _rxt_has sets * place 4 ( slice_byte text at ) )
}

// The first position at or past `from` where a match can begin, or -1.
@ __rx_next_start * RegexImpl re ( Slice u ) text i from → i {
    : i len . text len
    ? > from len { ^ -1 } {}
    : ( Slice i ) sets ( slice_from_vec [i] . re sets )
    : ~ i at from
    ? & == at 0 ! ( __rx_may_start re sets text 0 ) { = at 1 } {}
    ? & & > at 0 < at len == 0 & 1 . re nullable {
        ? > ( vec_len [u] . re literal ) 0 {
            : i hit ( slice_find_bytes text at ( slice_from_vec [u] . re literal ) )
            = at ? < hit 0 len hit
        } {
            ~ & < at len ! ( _rxt_has sets 0 ( slice_byte text at ) ) { = at + at 1 }
        }
    } {}
    ? & <= at len ( __rx_may_start re sets text at ) { ^ at } {}
    ^ -1
}

// Enter `q` in a row of the table: F when an earlier search left it there.
// (Entered before this search's match, it is put there all the same: the
// row is then out of date by the time the next search looks.)
@ __rx_enter ( Slice i ) row i q → b {
    : i w ( slice_at [i] row >> q 6 )
    : i bit << 1 & q 63
    ? != 0 & w bit { ^ F } {}
    ( slice_put [i] row >> q 6 | w bit )
    ^ T
}

// Enter `from` at position `at` with the slots in `buf`, and everything it
// reaches without reading a byte, depth first and out1 before out2: that
// order is what makes `(a*)(a*)` put everything in the first group. The
// Bytes states go on the thread list at `list`. Returns twice the list's
// new end, plus 1 if Match was reached (its slots are then the best).
//
// The stack holds states to go on from (>= 0) and, over a slot's old
// value, `-1 - slot` for a slot to put back.
inline @ __rx_follow ( Slice i ) states ( Slice i ) buf ( Slice i ) row i nstates i nslots i round i from i at i len i list → i {
    : i best + nstates nslots
    : i stack + best nslots
    : ~ i top stack
    : ~ i end list
    : ~ i hit 0
    : ~ i q from
    ~ T {
        : ~ b fresh != round ( slice_at [i] buf q )
        ? fresh {
            ( slice_put [i] buf q round )
            ? > . row len 0 { = fresh ( __rx_enter row q ) } {}
        } {}
        ? fresh {
            : i s * q 4
            : i kind ( slice_at [i] states s )
            : i a ( slice_at [i] states + s 1 )
            : ~ i next ( slice_at [i] states + s 2 )
            ? <= kind 1 {
                // Bytes: a thread. Match: the best so far.
                : i to ? == kind 1 + end 1 best
                ? == kind 1 { ( slice_put [i] buf end q ) = end + + end 1 nslots } { = hit 1 }
                ( slice_put [i] buf to ( slice_at [i] buf nstates ) )
                : ~ i k 1
                ~ < k nslots {
                    ( slice_put [i] buf + to k ( slice_at [i] buf + nstates k ) )
                    = k + k 1
                }
                = next -1
            } {
                ? == kind 5 {
                    ( slice_put [i] buf top ( slice_at [i] states + s 3 ) )
                    = top + top 1
                } {
                    ? == kind 7 {
                        ? < a nslots {
                            ( slice_put [i] buf top ( slice_at [i] buf + nstates a ) )
                            ( slice_put [i] buf + top 1 - -1 a )
                            ( slice_put [i] buf + nstates a at )
                            = top + top 2
                        } {}
                    } {
                        ? != at ? == a 0 0 len { = next -1 } {}
                    }
                }
            }
            ? >= next 0 { = q next continue } {}
        } {}
        ~ & > top stack < ( slice_at [i] buf - top 1 ) 0 {
            ( slice_put [i] buf - + nstates -1 ( slice_at [i] buf - top 1 ) ( slice_at [i] buf - top 2 ) )
            = top - top 2
        }
        ? == top stack { break } {}
        = top - top 1
        = q ( slice_at [i] buf top )
    }
    ^ + * 2 end hit
}

// ── The table (lazy DFA) ──

@ __rx_dfa_new * RegexImpl re → RxDfa {
    : ( Vec u ) class ( vec_with_cap [u] 256 )
    : i width + ( _rxt_classes ( slice_from_vec [i] . re sets ) class ) 1
    : RxDfa d @ RxDfa {
        class ( vec_new [i] ) ( vec_new [i] ) ( vec_with_cap [i] 64 ) ( vec_zeroed [i] 64 ) ( vec_with_cap [i] 64 )
        ( vec_zeroed [i] + . re nlive 2 ) width
    }
    // The empty list of a search that seeds: row 0.
    ( vec_push [i] . d keys 1 )
    ( vec_push [i] . d keys 0 )
    ( vec_push [i] . d keys 0 )
    : i _row ( __rx_dfa_state d 0 )
    ^ d
}

@ __rx_key_hash ( Slice i ) keys i at → i {
    : ~ i h 0
    : ~ i k at
    ~ < k + + at 3 * 2 ( slice_at [i] keys + at 2 ) {
        = h * ^^ h ( slice_at [i] keys k ) 1099511628211
        = h ^^ h >> h 29
        = k + k 1
    }
    ^ h
}

// The row of the state whose key begins at `at`, the last in `keys`: a new
// one, or the one there was, and the key is taken away again.
@ __rx_dfa_state RxDfa d i at → i {
    : i n ( vec_len [i] . d states )
    ? >= * 2 + n 1 ( vec_len [i] . d index ) {
        // Twice the room, and everything in it anew.
        : i room * 2 ( vec_len [i] . d index )
        ( vec_clear [i] . d index )
        : b _z ( vec_resize_zeroed [i] . d index room )
        : ~ i k 0
        ~ < k n {
            ( vec_put [i] . d index ( __rx_dfa_slot d ( vec_at [i] . d states k ) ) + k 1 )
            = k + k 1
        }
    } {}
    : i slot ( __rx_dfa_slot d at )
    : i there ( vec_at [i] . d index slot )
    ? > there 0 {
        : b _t ( vec_truncate [i] . d keys at )
        ^ * - there 1 . d width
    } {}
    ( vec_put [i] . d index slot + n 1 )
    ( vec_push [i] . d states at )
    : b _r ( vec_resize_zeroed [i] . d next * + n 1 . d width )
    ^ * n . d width
}

// Where in `index` the key at `at` is, or belongs.
@ __rx_dfa_slot RxDfa d i at → i {
    : ( Slice i ) keys ( slice_from_vec [i] . d keys )
    : ( Slice i ) index ( slice_from_vec [i] . d index )
    : i mask - . index len 1
    : ~ i slot & ( __rx_key_hash keys at ) mask
    ~ T {
        : i there ( slice_at [i] index slot )
        ? == there 0 { ^ slot } {}
        ? ( __rx_same_key keys at ( vec_at [i] . d states - there 1 ) ) { ^ slot } {}
        = slot & + slot 1 mask
    }
    ^ slot
}

@ __rx_same_key ( Slice i ) keys i a i b2 → b {
    : i n + 3 * 2 ( slice_at [i] keys + a 2 )
    ? != ( slice_at [i] keys + a 2 ) ( slice_at [i] keys + b2 2 ) { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( slice_at [i] keys + a k ) ( slice_at [i] keys + b2 k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// __rx_follow without slots, between the text's ends, where no anchor holds:
// the thread's one number is at `nstates` in `buf`.
@ __rx_dfa_follow ( Slice i ) states ( Slice i ) buf i nstates i round i from i list → i {
    : i stack + nstates 2
    : i begun ( slice_at [i] buf nstates )
    : ~ i top stack
    : ~ i end list
    : ~ i hit 0
    : ~ i q from
    ~ T {
        ? != round ( slice_at [i] buf q ) {
            ( slice_put [i] buf q round )
            : i kind ( slice_at [i] states * q 4 )
            ? >= kind 5 {
                ? == kind 5 { ( slice_put [i] buf top ( slice_at [i] states + * q 4 3 ) ) = top + top 1 } {}
                = q ( slice_at [i] states + * q 4 2 )
                continue
            } {}
            ? == kind 0 { = hit 1 } {}
            ? == kind 1 {
                ( slice_put [i] buf end q )
                ( slice_put [i] buf + end 1 begun )
                = end + end 2
            } {}
        } {}
        ? == top stack { ^ + * 2 end hit } {}
        = top - top 1
        = q ( slice_at [i] buf top )
    }
    ^ 0
}

// Work out the entry of `row` for the bytes of class `col`, of which `c` is
// one (the last column: a fresh start), by one step of the simulation with
// the numbers of the beginnings in place of their positions.
@ __rx_dfa_step * RegexImpl re RxDfa d ( Slice i ) buf i lists i round i row i col i c → i {
    : ( Slice i ) states ( slice_from_vec [i] . re states )
    : ( Slice i ) sets ( slice_from_vec [i] . re sets )
    : i nstates . re nstates
    : i from ( vec_at [i] . d states / row . d width )
    : b seeding != 0 & 1 ( vec_at [i] . d keys from )
    : i old ( vec_at [i] . d keys + from 1 )  // the number of a match that begins here, too
    : i threads ( vec_at [i] . d keys + from 2 )
    : ~ i end lists
    : ~ i hit -1
    : ~ i t 0
    ~ <= t threads {
        : ~ i q -1
        ? < t threads {
            : i s * 4 ( vec_at [i] . d keys + + from 3 * 2 t )
            : i begun ( vec_at [i] . d keys + + from 4 * 2 t )
            ? ( _rxt_has sets ( slice_at [i] states + s 1 ) c ) {
                ? & >= hit 0 > begun hit { break } {}
                = q ( slice_at [i] states + s 2 )
                ( slice_put [i] buf nstates begun )
            } {}
        } {
            ? & seeding < hit 0 { = q . re start ( slice_put [i] buf nstates old ) } {}
        }
        ? >= q 0 {
            : i res ( __rx_dfa_follow states buf nstates round q end )
            = end >> res 1
            ? != 0 & res 1 { = hit ( slice_at [i] buf nstates ) } {}
        } {}
        = t + t 1
    }
    // The new key and the move, the beginnings numbered anew in their order;
    // that of a match is the last one.
    : i key ( vec_len [i] . d keys )
    : i move ( vec_len [i] . d moves )
    : b seeds & seeding < hit 0
    ( vec_push [i] . d keys + ? seeds 1 0 ? >= hit 0 2 0 )
    ( vec_push [i] . d keys 0 )
    ( vec_push [i] . d keys >> - end lists 1 )
    ( vec_push [i] . d moves 0 )
    ( vec_push [i] . d moves 0 )
    : ~ i count 0
    : ~ i last -1
    : ~ b moved F
    : ~ i at lists
    ~ <= at end {
        : i begun ? < at end ( slice_at [i] buf + at 1 ) hit
        ? & >= begun 0 != begun last {
            ( vec_push [i] . d moves ? == begun old __RX_NEW begun )
            ? | != begun count == begun old { = moved T } {}
            = count + count 1
            = last begun
        } {}
        ? < at end {
            ( vec_push [i] . d keys ( slice_at [i] buf at ) )
            ( vec_push [i] . d keys - count 1 )
        } {}
        = at + at 2
    }
    ( vec_put [i] . d keys + key 1 count )
    ( vec_put [i] . d moves + move 1 count )
    : i hits ? >= hit 0 1 0
    : ~ i target ? == end lists ? seeds -2 -1 0
    ? & & seeds < + col 1 . d width & == count 1 == last old { = target -2 } {}
    ? < target 0 { : b _t ( vec_truncate [i] . d keys key ) } { = target ( __rx_dfa_state d key ) }
    : ~ i entry - -1 move
    ? | moved < target 0 { ( vec_put [i] . d moves move + * 2 target hits ) } {
        : b _t ( vec_truncate [i] . d moves move )
        = entry + + 1 hits * 2 target
    }
    ( vec_put [i] . d next + row col entry )
    ^ entry
}

// A search on the table, from the list [cur, cur_end) in `buf` at `at` - 1
// (or the empty one) to the text's last position, the end of the search, the
// place where a scan needs its bit table, or a full table (`full`). What is
// left of the list is put back; its new end is the result, the rest comes
// back in `at` … `round`.
@ __rx_dfa_run * RegexImpl re RxDfa d ( Slice u ) text ( Slice i ) buf i lists i cur i cur_end i from i mode inout i at__o inout b seeding inout i start__o inout i end__o inout i round__o inout b full → i {
    : i width . d width
    : i fresh - width 1
    : ( Slice u ) class ( slice_from_vec [u] . d class )
    : ~ ( Slice i ) next ( slice_from_vec [i] . d next )
    : ( Slice i ) begin ( slice_from_vec [i] . d begin )
    : ~ i at at__o
    : i at0 at
    : ~ i start start__o
    : ~ i end end__o
    : ~ i round round__o
    // The list as a state.
    : ~ i row 0
    : ~ i col fresh
    ? != cur cur_end {
        : i key ( vec_len [i] . d keys )
        ( vec_push [i] . d keys ? seeding 1 0 )
        ( vec_push [i] . d keys 0 )
        ( vec_push [i] . d keys >> - cur_end cur 1 )
        : ~ i count 0
        : ~ i t cur
        ~ < t cur_end {
            : i begun ( slice_at [i] buf + t 1 )
            ? | == count 0 != begun ( slice_at [i] begin ? == count 0 0 - count 1 ) {
                ( slice_put [i] begin count begun )
                = count + count 1
            } {}
            ( vec_push [i] . d keys ( slice_at [i] buf t ) )
            ( vec_push [i] . d keys - count 1 )
            = t + t 2
        }
        ( vec_put [i] . d keys + key 1 count )
        = row ( __rx_dfa_state d key )
        = next ( slice_from_vec [i] . d next )
        = col -1
    } {}
    : ~ i stop ? & == mode 3 >= end 0 ( __rx_dfa_stop from end . text len ) . text len
    : ~ i hit -1  // the row `end` was reached at, while `start` is not looked up
    ~ T {
        : ~ i entry 0
        ? >= col 0 { = entry ( slice_at [i] next + row col ) } {
            ~ < at stop {
                = entry ( slice_at [i] next + row ( slice_byte class ( slice_byte text - at 1 ) ) )
                ? <= entry 0 { break } {}
                = row >> - entry 1 1
                ? == 0 & entry 1 {
                    = end at
                    = hit row
                    ? == mode 1 { break } {}
                    ? == mode 3 { = stop ( __rx_dfa_stop from end . text len ) } {}
                } {}
                = at + at 1
            }
            ? | >= at stop & == mode 1 >= hit 0 { break } {}
        }
        ? == entry 0 {
            ? > + . next len + ( vec_len [i] . d keys ) ( vec_len [i] . d moves ) __RX_DFA_WORDS { = full T break } {}
            : i c ( slice_byte text - at 1 )
            = round + round 1
            = entry ( __rx_dfa_step re d buf lists round row ? >= col 0 col ( slice_byte class c ) c )
            = next ( slice_from_vec [i] . d next )
            ? > entry 0 { continue } {}
        } {}
        // A move.
        ? >= hit 0 { = start ( __rx_dfa_begin d hit ) = hit -1 } {}
        : i move - -1 entry
        : i to ( vec_at [i] . d moves move )
        : i count ( vec_at [i] . d moves + move 1 )
        : ~ i k 0
        ~ < k count {
            : i old ( vec_at [i] . d moves + + move 2 k )
            ( slice_put [i] begin k ? == old __RX_NEW at ( slice_at [i] begin old ) )
            = k + k 1
        }
        = row >> to 1
        = col -1
        ? != 0 & to 1 {
            = end at
            = start ( slice_at [i] begin - count 1 )
            ? == mode 1 { break } {}
            ? == mode 3 { = stop ( __rx_dfa_stop from end . text len ) } {}
        } {}
        ? == row -1 { break } {}
        ? == row -2 {
            : i skip ( __rx_next_start re text at )
            ? >= skip 0 { = at skip } {}
            ? | < skip 0 >= at stop { break } {}
            = row 0
            = col fresh
        } { = at + at 1 }
    }
    ? >= hit 0 { = start ( __rx_dfa_begin d hit ) } {}
    : ~ i put cur
    ? >= row 0 {
        : i key ( vec_at [i] . d states / row width )
        : i threads ( vec_at [i] . d keys + key 2 )
        = seeding != 0 & 1 ( vec_at [i] . d keys key )
        : ~ i t 0
        ~ < t threads {
            ( slice_put [i] buf put ( vec_at [i] . d keys + + key 3 * 2 t ) )
            ( slice_put [i] buf + put 1 ( slice_at [i] begin ( vec_at [i] . d keys + + key 4 * 2 t ) ) )
            = put + put 2
            = t + t 1
        }
    } { = seeding == row -2 }
    = at__o at
    = start__o start
    = end__o end
    = round__o + round - at at0
    ^ put
}

// Where the match began that the state at `row` was entered by.
@ __rx_dfa_begin RxDfa d i row → i {
    ^ ( vec_at [i] . d begin - ( vec_at [i] . d keys + ( vec_at [i] . d states / row . d width ) 1 ) 1 )
}

// A search's turn on the run's table (__rx_dfa_run), which is made here and
// given up when full. No turn where a scan has its bit table.
@ __rx_dfa_turn * RegexImpl re ( Slice u ) text ( Slice i ) buf i lists i cur i cur_end i from i mode inout i at inout b seeding inout i start inout i end inout i round inout RxRun run → i {
    ? == mode 3 {
        ? < at + . run dead_from . run dead_rows { ^ cur_end } {}
        ? >= end 0 { ? >= at ( __rx_dfa_stop from end . text len ) { ^ cur_end } {} } {}
    } {}
    ?? . run dfa { T _ → {} F → { = . run dfa @ ?RxDfa { T ( __rx_dfa_new re ) } = . run dfa_at round } }
    : ~ b full F
    : ~ i made 0
    : ~ i left cur_end
    ?? . run dfa {
        T d → {
            = left ( __rx_dfa_run re d text buf lists cur cur_end from mode at seeding start end round full )
            = made ( vec_len [i] . d states )
        }
        F → {}
    }
    ? full {
        // It pays when a state is used ten times over.
        = . run dfa_at ? < - round . run dfa_at * 10 made 9223372036854775807 round
        = . run dfa @ ?RxDfa { F }
    } {}
    ^ left
}

// The first position a scan reads with its bit table (__rx_dead_row).
@ __rx_dfa_stop i from i end i len → i {
    : i stop + - * 2 end from 2
    ? < stop len { ^ stop } {}
    ^ len
}

// The table's row for `at` as an offset into `dead`, or -1 for none. A row
// is made once the search has read further past its match [from, end) than
// the match is long (`end` < 0: no match yet).
@ __rx_dead_row inout RxRun run i words i from i end i at → i {
    ? & >= end 0 > - at end + - end from 1 {
        ? <= + . run dead_from . run dead_rows + end 1 {
            = . run dead_from + end 1
            = . run dead_rows 0
            ( vec_clear [i] . run dead )
        } {}
        : i rows + - at . run dead_from 1
        ? > rows . run dead_rows {
            : b _r ( vec_resize_zeroed [i] . run dead * rows words )
            = . run dead_rows rows
        } {}
    } {}
    : i row - at . run dead_from
    ? | | < at . run settled < row 0 >= row . run dead_rows { ^ -1 } {}
    ^ * row words
}

// The leftmost-longest match at or past `from`, into `. run start` /
// `. run end` and, with capture slots, the best-match part of `. run buf`.
// `mode`: 0 = one search; 1 = is there a match at all (the span is not
// settled); 2 = a match beginning at `from` only; 3 = one of a scan's
// searches, each from where the last match ended.
@ _rx_search Regex r ( Slice u ) text i from i mode inout RxRun run inout RxHunt h → b {
    // A short text, on its own or not, is the simulation's.
    ? & == . h ahead_n 0 < - . text len from __RX_QUICK_LEAST { ^ ( __rx_walk r text from mode run ) } {}
    ? ( __rx_ahead run h from mode ) { ^ T } {}
    : ~ i at0 from
    ? && != mode 2 ! | . h never . h not_here {
        : i left - . text len from
        ? || == from . h ahead_from && >= left __RX_QUICK_LEAST || >= . run round __RX_QUICK_AFTER > left __RX_QUICK_LONG {
            = at0 ( __rx_quick r text from mode run h )
            ? < at0 0 { ^ == at0 -2 } {}
        } {}
    } {}
    = . h ahead_n 0
    = . h ahead_from -1
    ^ ( __rx_walk r text at0 mode run )
}

// Where in `ahead` the next match is, now given out, or -1.
inline @ __rx_given_next inout RxHunt h → i {
    : i k . h ahead_at
    ? >= k . h ahead_n { ^ -1 } {}
    = . h ahead_at + k 2
    ^ k
}

// The search goes on somewhere else, or in another text.
@ __rx_elsewhere inout RxHunt h → v {
    = . h ahead_n 0
    = . h ahead_at 0
    = . h ahead_from -1
}

@ __rx_new_text inout RxHunt h → v {
    ( __rx_elsewhere h )
    = . h not_here F
    = . h gone -1
}

// The match for a search from `from`, when it was found with the one before.
inline @ __rx_ahead inout RxRun run inout RxHunt h i from i mode → b {
    ? | >= . h ahead_at . h ahead_n | != from . h ahead_from != mode 3 { ^ F } {}
    : i k . h ahead_at
    : i start ( vec_at [i] . h ahead k )
    : i end ( vec_at [i] . h ahead + k 1 )
    = . run start start
    = . run end end
    = . h ahead_from ? > end start end + end 1
    = . h ahead_at + k 2
    ^ T
}

// Search the quick way: -2 with a match in `run`, -1 where there is none, else
// where the simulation has to begin.
@ __rx_quick Regex r ( Slice u ) text i from i mode inout RxRun run inout RxHunt h → i {
    ? > from . text len { = . h ahead_n 0 ^ -1 } {}
    ? == ( nurl_cpu_x86_v3 ) 0 { = . h never T ^ from } {}
    : b goes_on & == from . h ahead_from == mode 3
    ? ! goes_on { = . h ahead_most 1 } {}
    ? == ( vec_len [RxTable] . h quick ) 0 {
        : *RegexImpl re ( shared_ptr [RegexImpl] . r ctl )
        ?? ( _rxt_new ( slice_from_vec [i] . re states ) ( slice_from_vec [i] . re sets ) . re start ( slice_from_vec [u] . re literal ) ) {
            T t → { ( vec_push [RxTable] . h quick t ) }
            F → { = . h never T }
        }
    } {}
    : ~ i res from
    ?? ( vec_pop [RxTable] . h quick ) {
        T t0 → {
            : ~ RxTable t t0
            ? ! goes_on { ? & >= . h gone 0 >= from . h gone { ( _rxt_move t from ) } { ( _rxt_begin t from ) } } {}
            // Groups are the simulation's: it is told where the match begins.
            : i most ? && == mode 3 == . run nslots 1 . h ahead_most 1
            ? < ( vec_len [i] . h ahead ) + RXT_MORE * 2 most { ( vec_resize_zeroed [i] . h ahead + RXT_MORE * 2 most ) } {}
            : i n ? | . t over . t slow 0 ( _rxt_find t text ( slice_from_vec [i] . h ahead ) most )
            // (What the table reads counts as places entered.)
            = . run round + . run round . t read
            = . t read 0
            = . h ahead_at 0
            = . h ahead_n * 2 n
            ? > n 0 {
                = . h ahead_from from
                ? < most 256 { = . h ahead_most * 2 most } {}
                = res ( vec_at [i] . h ahead 0 )
                ? == . run nslots 1 { : b _got ( __rx_ahead run h from 3 ) = res -2 } { = . h ahead_n 0 = . h ahead_from -1 }
            } { = res ? . t slow . t at -1 }
            ? & . t slow == n 0 { = . h not_here T } {}
            = . h gone . t at
            ( vec_push [RxTable] . h quick t )
        }
        F → {}
    }
    ^ res
}

// The same by the simulation, and by its table.
@ __rx_walk Regex r ( Slice u ) text i from i mode inout RxRun run → b {
    : *RegexImpl re ( shared_ptr [RegexImpl] . r ctl )
    : ~ i at ( __rx_next_start re text from )
    ? | < at 0 & == mode 2 != at from { ^ F } {}
    : i len . text len
    : i nstates . re nstates
    : i nslots . run nslots
    : i stride + nslots 1
    : i lists + * 3 nstates * 2 nslots
    : i words >> + nstates 63 6
    ? == 0 ( vec_len [i] . run buf ) {
        = . run buf ( vec_zeroed [i] + lists * * 2 . re nlive stride )
    } {}
    : ( Slice i ) states ( slice_from_vec [i] . re states )
    : ( Slice i ) sets ( slice_from_vec [i] . re sets )
    : ( Slice i ) buf ( slice_from_vec [i] . run buf )
    : ~ i round . run round
    : ~ i table_at . run dfa_at
    : ~ i cur lists  // the threads at `at` - 1: [cur, cur_end)
    : ~ i cur_end cur
    : ~ i nxt + lists * . re nlive stride  // the threads at `at`
    : ~ b seeding T
    : ~ i start 9223372036854775807
    : ~ i end -1
    ~ T {
        // Over to the table: from a list, or from none where a match may begin
        // further on.
        ? >= round table_at {
            ? && && < at len > at 0 || != cur cur_end != mode 2 {
                // (Copies, so that the loop's own stay in registers.)
                : i here at
                : ~ i at2 at
                : ~ b seeding2 seeding
                : ~ i start2 start
                : ~ i end2 end
                : ~ i round2 round
                = cur_end ( __rx_dfa_turn re text buf lists cur cur_end from mode at2 seeding2 start2 end2 round2 run )
                = at at2
                = seeding seeding2
                = start start2
                = end end2
                = round round2
                ? & == mode 1 >= end 0 { ^ T } {}
                = table_at . run dfa_at
                ? == cur cur_end {
                    ? ! seeding { break } {}
                    = at ( __rx_next_start re text at )
                    ? < at 0 { break } {}
                    // (No turn was had: this position is the simulation's.)
                    ? != at here { continue } {}
                } {}
            } {}
        } {}
        = round + round 1
        : i c ( slice_byte text - at 1 )
        : i drow ? == mode 3 ( __rx_dead_row run words from end at ) -1
        : ( Slice i ) row ? < drow 0 ( slice_empty [i] ) ( slice_window [i] ( slice_from_vec [i] . run dead ) drow words )
        : ~ i nxt_end nxt
        : ~ i t cur
        ~ <= t cur_end {
            : ~ i q -1
            ? < t cur_end {
                // A thread reads the byte before `at`.
                : i s * 4 ( slice_at [i] buf t )
                ? ( _rxt_has sets ( slice_at [i] states + s 1 ) c ) {
                    ? > ( slice_at [i] buf + t 1 ) start { break } {}
                    = q ( slice_at [i] states + s 2 )
                    ( slice_put [i] buf nstates ( slice_at [i] buf + t 1 ) )
                    : ~ i k 1
                    ~ < k nslots {
                        ( slice_put [i] buf + nstates k ( slice_at [i] buf + + t 1 k ) )
                        = k + k 1
                    }
                } {}
            } {
                // Last in line: a match beginning at `at`.
                ? & seeding ( __rx_may_start re sets text at ) {
                    = q . re start
                    ( slice_put [i] buf nstates at )
                    : ~ i k 1
                    ~ < k nslots { ( slice_put [i] buf + nstates k -1 ) = k + k 1 }
                } {}
            }
            ? >= q 0 {
                : i res ( __rx_follow states buf row nstates nslots round q at len nxt_end )
                = nxt_end >> res 1
                ? != 0 & res 1 {
                    ? == mode 1 { ^ T } {}
                    = start ( slice_at [i] buf nstates )
                    = end at
                    = seeding F
                } {}
            } {}
            = t + t stride
        }
        ? == at len { break } {}
        = at + at 1
        ? == mode 2 { = seeding F } {}
        : i old cur
        = cur nxt
        = cur_end nxt_end
        = nxt old
        ? == cur cur_end {
            ? ! seeding { break } {}
            = at ( __rx_next_start re text at )
            ? < at 0 { break } {}
        } {}
    }
    = . run round round
    ? < end 0 { ^ F } {}
    = . run start start
    = . run end end
    = . run settled + end 1
    ^ T
}

// ── Public match API ────────────────────────────────────────────────

// Capture groups in the pattern. Group `k` occupies slots 2k and 2k+1;
// slots 0 and 1 are the whole match.
@ regex_ngroups Regex r → i {
    : *RegexImpl re ( shared_ptr [RegexImpl] . r ctl )
    ^ . re ngroups
}

// A text's only search is the simulation's, unless the text is long.
inline @ __rx_once Regex r ( Slice u ) text i mode inout RxRun run → b {
    ^ ? <= . text len __RX_QUICK_LONG ( __rx_walk r text 0 mode run ) ( __rx_once_long r text mode run )
}

@ __rx_once_long Regex r ( Slice u ) text i mode inout RxRun run → b {
    : ~ RxHunt h ( _rx_hunt )
    ^ ( _rx_search r text 0 mode run h )
}

@ regex_test Regex r s text → b {
    : ~ RxRun run ( _rx_run_new 1 )
    ^ ( __rx_once r ( slice_of_str text ) 1 run )
}

@ regex_match Regex r s text → b {
    : ( Slice u ) t ( slice_of_str text )
    : ~ RxRun run ( _rx_run_new 1 )
    ^ & ( __rx_walk r t 0 2 run ) == . run end . t len
}

@ regex_find Regex r s text → ?Match {
    : ~ RxRun run ( _rx_run_new 1 )
    ? ( __rx_once r ( slice_of_str text ) 0 run ) {
        ^ @ ?Match { T @ Match { . run start - . run end . run start } }
    } {}
    ^ @ ?Match { F @ Match { 0 0 } }
}

// The leftmost match, WITH its capture groups.
//
// `slots` is cleared and refilled with `2 * (ngroups + 1)` entries of
// absolute byte offsets into `text`: slots 0 and 1 are the whole match's
// start and end, and group k occupies 2k and 2k+1. A group that did not
// take part in the match (the untaken side of an alternation, a `?` that
// matched nothing) reads -1 in BOTH of its slots — the caller must test
// for it rather than assume a span.
//
//     : ( Vec i ) slots ( vec_new [i] )
//     ?? ( regex_find_caps r line slots ) {
//       T m → { : i g1s ( vec_at [i] slots 2 ) … }
//       F _ → { }
//     }
@ regex_find_caps Regex r s text ( Vec i ) slots → ?Match {
    : *RegexImpl re ( shared_ptr [RegexImpl] . r ctl )
    : i nslots * 2 + . re ngroups 1
    : ~ RxRun run ( _rx_run_new nslots )
    : b hit ( __rx_once r ( slice_of_str text ) 0 run )
    ( __rx_slots . re nstates run hit slots )
    ? ! hit { ^ @ ?Match { F @ Match { 0 0 } } } {}
    ^ @ ?Match { T @ Match { . run start - . run end . run start } }
}

// The slots of the match in `run`, all of them -1 when there is none.
@ __rx_slots i nstates RxRun run b hit ( Vec i ) slots → v {
    ( vec_clear [i] slots )
    : ~ i k 0
    ~ < k . run nslots {
        ( vec_push [i] slots ? hit ( vec_at [i] . run buf + + nstates . run nslots k ) -1 )
        = k + k 1
    }
    ? & hit > . run nslots 1 { ( vec_put [i] slots 1 . run end ) } {}
}

// Many searches with one pattern: the matches of a text one after another,
// at a cost linear in the text however many there are, and text after text,
// each search finding what the ones before it worked out.
//
//     : ~ RegexScan scan ( regex_scan r )
//     ~ line lines { ?? ( regex_first scan ( string_bytes line ) ) { T m → … F → {} } }
//
// `regex_next` goes on in the text `regex_first` was given: the same bytes.
// Every offset is one of that text, and `^` and `$` are its ends alone. One
// thread uses a scan at a time; the Regex may have any number of them.
: RegexScan {
    Regex re
    RxRun run
    RxHunt h
    i from  // where the next search begins; past the text: none is left
    b hit
}

@ __rx_scan Regex r i nslots → RegexScan { ^ @ RegexScan { ( Regex_share r ) ( _rx_run_new nslots ) ( _rx_hunt ) 0 F } }

@ regex_scan Regex r → RegexScan { ^ ( __rx_scan r 1 ) }

// The same with the groups of each match, for regex_groups. (It costs more:
// ask for the groups only where they are read.)
@ regex_scan_caps Regex r → RegexScan { ^ ( __rx_scan r * 2 + ( regex_ngroups r ) 1 ) }

@ regex_first inout RegexScan scan ( Slice u ) text → ?Match {
    // What is dead in one text is not in another.
    ( vec_clear [i] . . scan run dead )
    = . . scan run dead_from 0
    = . . scan run dead_rows 0
    = . . scan run settled 0
    ( __rx_new_text . scan h )
    = . scan from 0
    ^ ( regex_next scan text )
}

// …from `from` on in place of the last match's end: for a caller that wants
// matches that overlap, or none that it has turned down.
@ regex_next_from inout RegexScan scan ( Slice u ) text i from → ?Match {
    = . scan from ( __rx_given . scan run . scan h . scan from )
    ? != from . scan from { ( __rx_elsewhere . scan h ) } {}
    = . scan from ? < from 0 0 from
    ( __rx_go_back scan )
    ^ ( regex_next scan text )
}

@ regex_next inout RegexScan scan ( Slice u ) text → ?Match {
    // Most of the time it was found with the one before.
    : i k ( __rx_given_next . scan h )
    ? >= k 0 {
        : i start ( vec_at [i] . . scan h ahead k )
        ^ @ ?Match { T @ Match { start - ( vec_at [i] . . scan h ahead + k 1 ) start } }
    } {}
    = . scan from ( __rx_given . scan run . scan h . scan from )
    : Regex r ( Regex_share . scan re )
    = . scan hit ( _rx_search r text . scan from 3 . scan run . scan h )
    ? ! . scan hit {
        = . scan from + . text len 1
        ^ @ ?Match { F @ Match { 0 0 } }
    } {}
    = . scan from ( _rx_after . scan run )
    : i start . . scan run start
    ^ @ ?Match { T @ Match { start - . . scan run end start } }
}

// A search that begins before the end of the last match comes by rows of the bit
// table that are out of date (`settled`): they are emptied, for they are not
// told from the others once that match is no longer the last.
@ __rx_go_back inout RegexScan scan → v {
    : i settled . . scan run settled
    ? >= . scan from settled { ^ } {}
    : *RegexImpl re ( shared_ptr [RegexImpl] . . scan re ctl )
    : i words >> + . re nstates 63 6
    : i first . . scan run dead_from
    : i from ? > . scan from first . scan from first
    : i to ? < settled + first . . scan run dead_rows settled + first . . scan run dead_rows
    : ~ i k * words - from first
    ~ < k * words - to first {
        ( vec_put [i] . . scan run dead k 0 )
        = k + k 1
    }
    = . . scan run settled . scan from
}

// What regex_next has given out by itself is written down: the last match and
// where the search goes on.
@ __rx_given inout RxRun run inout RxHunt h i from → i {
    : i k - . h ahead_at 2
    ? | == . h ahead_n 0 < k 0 { ^ from } {}
    = . run start ( vec_at [i] . h ahead k )
    = . run end ( vec_at [i] . h ahead + k 1 )
    = . h ahead_from ( _rx_after run )
    ^ . h ahead_from
}

// The groups of the match a regex_scan_caps found last, as regex_find_caps
// gives them; of a regex_scan's, group 0 alone: the whole match.
@ regex_groups RegexScan scan ( Vec i ) slots → v {
    ? == . . scan run nslots 1 {
        ( vec_clear [i] slots )
        : i k - . . scan h ahead_at 2
        ? & > . . scan h ahead_n 0 >= k 0 {
            ( vec_push [i] slots ( vec_at [i] . . scan h ahead k ) )
            ( vec_push [i] slots ( vec_at [i] . . scan h ahead + k 1 ) )
            ^
        } {}
        ( vec_push [i] slots ? . scan hit . . scan run start -1 )
        ( vec_push [i] slots ? . scan hit . . scan run end -1 )
        ^
    } {}
    : *RegexImpl re ( shared_ptr [RegexImpl] . . scan re ctl )
    ( __rx_slots . re nstates . scan run . scan hit slots )
}

// Expand a replacement template against a match's capture slots — the
// `s///` right-hand side every editor and every sed writes:
//
//   &        the whole match          \1 … \9   capture group 1 … 9
//   \&       a literal ampersand      \\        a literal backslash
//   \n \t \r the usual escapes        \0        the whole match
//
// A reference to a group that did not participate expands to nothing,
// which is what makes `s/(a)|(b)/[\1\2]/` produce `[a]` and `[b]`
// rather than one of them failing.
//
// `regex_replace` deliberately does NOT do this — it inserts its
// replacement verbatim, which is what a caller substituting arbitrary
// user text needs. Use this when the template is a pattern language.
@ regex_expand s text ( Vec i ) slots s tmpl → String {
    : String out ( string_new )
    ( regex_expand_into out ( slice_of_str text ) slots tmpl )
    ^ out
}

// The same onto the end of `out`, from a text whose length is known: for a
// scan's every match, at the cost of what is written.
@ regex_expand_into String out ( Slice u ) t ( Vec i ) slots s tmpl → v {
    : i tn ( nurl_str_len tmpl )
    : ~ i i 0
    ~ < i tn {
        : i c ( nurl_str_at tmpl tn i )
        ? == c 38 {
            ( __rx_push_slot out t slots 0 )
            = i + i 1
        } {
            ? & == c 92 < + i 1 tn {
                : i e ( nurl_str_at tmpl tn + i 1 )
                = i + i 2
                ? & >= e 48 <= e 57 {
                    ( __rx_push_slot out t slots - e 48 )
                } {
                    ? == e 110 { ( string_push_char out 10 ) } {
                        ? == e 116 { ( string_push_char out 9 ) } {
                            ? == e 114 { ( string_push_char out 13 ) } {
                                ( string_push_char out e )
                            } } }
                }
            } {
                ( string_push_char out c )
                = i + i 1
            }
        }
    }
}

@ __rx_push_slot String out ( Slice u ) text ( Vec i ) slots i group → v {
    : i a * 2 group
    ? >= + a 1 ( vec_len [i] slots ) { ^ } {}
    : i from ( vec_at [i] slots a )
    : i to ( vec_at [i] slots + a 1 )
    : i end ? < to . text len to . text len
    ? | < from 0 <= end from { ^ } {}
    ( string_push_window out text from - end from )
}

// Where a scan goes on after the last match.
@ _rx_after inout RxRun run → i {
    ^ ? > . run end . run start . run end + . run end 1
}

@ regex_find_all Regex r s text → ( Vec Match ) {
    : ( Vec Match ) out ( vec_new [Match] )
    ( regex_find_all_in r ( slice_of_str text ) out )
    ^ out
}

// All matches of a view, behind what `out` holds already.
@ regex_find_all_in Regex r ( Slice u ) text ( Vec Match ) out → v {
    : ~ RxRun run ( _rx_run_new 1 )
    : ~ RxHunt h ( _rx_hunt )
    : ~ i from 0
    ~ ( _rx_search r text from 3 run h ) {
        ( vec_push [Match] out @ Match { . run start - . run end . run start } )
        // Those that were found with it, all at once.
        : i more - . h ahead_n . h ahead_at
        ? > more 0 {
            : i n ( vec_len [Match] out )
            ( vec_reserve [Match] out >> more 1 )
            ( vec_set_len [Match] out + n >> more 1 )
            ( __rx_spans ( slice_window [i] ( slice_from_vec [i] . h ahead ) . h ahead_at more ) ( slice_window [Match] ( slice_from_vec [Match] out ) n >> more 1 ) )
            = . run start ( vec_at [i] . h ahead - . h ahead_n 2 )
            = . run end ( vec_at [i] . h ahead - . h ahead_n 1 )
            = . h ahead_at . h ahead_n
            = . h ahead_from ( _rx_after run )
        } {}
        = from ( _rx_after run )
    }
}

@ __rx_spans ( Slice i ) ends ( Slice Match ) out → v {
    : ~ i k 0
    ~ < k ( slice_len [Match] out ) {
        : i start ( slice_at [i] ends * 2 k )
        ( slice_put [Match] out k @ Match { start - ( slice_at [i] ends + 1 * 2 k ) start } )
        = k + k 1
    }
}

@ regex_replace Regex r s text s repl → String {
    : ( Slice u ) t ( slice_of_str text )
    : String out ( string_with_cap . t len )
    : ~ RxRun run ( _rx_run_new 1 )
    : ~ RxHunt h ( _rx_hunt )
    : ~ i from 0
    : ~ i copied 0
    ~ ( _rx_search r t from 3 run h ) {
        ( string_push_window out t copied - . run start copied )
        ( string_push_str out repl )
        = copied . run end
        = from ( _rx_after run )
    }
    ( string_push_window out t copied - . t len copied )
    ^ out
}

@ regex_split Regex r s text → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( Slice u ) t ( slice_of_str text )
    : ~ RxRun run ( _rx_run_new 1 )
    : ~ RxHunt h ( _rx_hunt )
    : ~ i from 0
    : ~ i seg_start 0
    ~ ( _rx_search r t from 3 run h ) {
        ? > . run end . run start {
            ( vec_push [String] out ( string_from_slice t seg_start - . run start seg_start ) )
            = seg_start . run end
        } {}
        = from ( _rx_after run )
    }
    ( vec_push [String] out ( string_from_slice t seg_start - . t len seg_start ) )
    ^ out
}
