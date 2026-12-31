// nurlbox/sed.nu — the stream editor.
//
// Addresses (`N`, `$`, `/re/`, ranges, `!`), the substitute command with
// its `g` / `p` / `i` / Nth-occurrence flags and `&` / `\1` back
// references, the hold space, transliteration, branches and labels, and
// `{ }` blocks.
//
// Back references are why `stdlib/ext/regex.nu` grew capture groups: a
// sed whose `s/\(a\)\(b\)/\2\1/` silently produced nothing would be a
// sed nobody could use, and the honest place to fix that was the engine,
// not this file.
//
// Regular expressions follow POSIX: `sed` is BASIC (so `\(` groups and a
// bare `+` is a literal plus), `sed -E` is EXTENDED. The translation is
// grep.nu's `_bre_to_ere`, shared rather than written twice.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bufio.nu`
$ `stdlib/ext/regex.nu`
$ `bx.nu`
$ `grep.nu`
$ `stdlib/core/slice.nu`

: i SED_ADDR_NONE 0
: i SED_ADDR_LINE 1
: i SED_ADDR_LAST 2
: i SED_ADDR_RE 3

: SedCmd {
    i a1kind
    i a1line
    Regex a1re
    i a2kind
    i a2line
    Regex a2re
    b negate
    i cmd  // the command letter's byte
    Regex re  // s/// pattern
    b has_re
    String arg1  // s replacement / y source / a,i,c text / label / filename
    String arg2  // y destination
    i sflags  // 1 = g, 2 = p, 4 = i
    i soccur  // Nth occurrence (0 = first)
    i jump  // `{` → index just past the matching `}`
}

: i SED_S_GLOBAL 1
: i SED_S_PRINT 2
: i SED_S_ICASE 4

// ── Script parsing ────────────────────────────────────────────────

: ~ i g_sed_pos 0
: ~ b g_sed_bad F
: ~ b g_sed_ere F

@ __sed_at ( Slice u ) src_v → i { ^ ( slice_byte src_v g_sed_pos ) }

@ __sed_skip_ws ( Slice u ) src_v → v {
    : i n ( slice_len [u] src_v )
    ~ & < g_sed_pos n | | == ( slice_byte src_v g_sed_pos ) 32 == ( slice_byte src_v g_sed_pos ) 9 == ( slice_byte src_v g_sed_pos ) 59 {
        = g_sed_pos + g_sed_pos 1
    }
}

// Read a delimited chunk starting just past the delimiter; `\<delim>`
// escapes it, and the delimiter itself ends the chunk.
@ __sed_chunk ( Slice u ) src_v i delim String out → b {
    : i n ( slice_len [u] src_v )
    ( string_clear out )
    ~ < g_sed_pos n {
        : i c ( slice_byte src_v g_sed_pos )
        ? == c delim {
            = g_sed_pos + g_sed_pos 1
            ^ T
        } {}
        ? & == c 92 < + g_sed_pos 1 n {
            : i e ( slice_byte src_v + g_sed_pos 1 )
            ? == e delim {
                ( string_push_char out delim )
            } {
                ( string_push_char out 92 )
                ( string_push_char out e )
            }
            = g_sed_pos + g_sed_pos 2
        } {
            ( string_push_char out c )
            = g_sed_pos + g_sed_pos 1
        }
    }
    ^ F
}

@ __sed_compile_re String pat b icase → Regex {
    : String work ? icase ( _grep_lower ( string_data pat ) ) ( string_clone pat )
    : String ere ? g_sed_ere ( string_clone work ) ( _bre_to_ere ( string_data work ) )
    : ~ Regex out ( _grep_empty_regex )
    ?? ( regex_compile ( string_data ere ) ) {
        T r → { = out r }
        F _ → { = g_sed_bad T }
    }
    ^ out
}

// One address, if there is one at the cursor.
@ __sed_addr ( Slice u ) src_v inout i kind inout i line inout Regex re → v {
    : i n ( slice_len [u] src_v )
    = kind SED_ADDR_NONE
    = line 0
    : i c ( __sed_at src_v )
    ? == c 36 {
        = kind SED_ADDR_LAST
        = g_sed_pos + g_sed_pos 1
        ^
    } {}
    ? ( bx_is_digit c ) {
        : ~ i v 0
        ~ & < g_sed_pos n ( bx_is_digit ( slice_byte src_v g_sed_pos ) ) {
            = v + * v 10 - ( slice_byte src_v g_sed_pos ) 48
            = g_sed_pos + g_sed_pos 1
        }
        = kind SED_ADDR_LINE
        = line v
        ^
    } {}
    ? == c 47 {
        = g_sed_pos + g_sed_pos 1
        : String pat ( string_new )
        ? ! ( __sed_chunk src_v 47 pat ) { = g_sed_bad T } {}
        // A trailing `I` asks for a case-insensitive address.
        : ~ b icase F
        ? & < g_sed_pos n == ( slice_byte src_v g_sed_pos ) 73 {
            = icase T
            = g_sed_pos + g_sed_pos 1
        } {}
        = re ( __sed_compile_re pat icase )
        = kind SED_ADDR_RE
        ^
    } {}
}

// Text for `a` / `i` / `c`: either `a\` + newline + text, or the GNU
// one-liner `a text`.
@ __sed_text ( Slice u ) src_v String out → v {
    : i n ( slice_len [u] src_v )
    ( string_clear out )
    ? & < g_sed_pos n == ( slice_byte src_v g_sed_pos ) 92 { = g_sed_pos + g_sed_pos 1 } {}
    ? & < g_sed_pos n == ( slice_byte src_v g_sed_pos ) 10 { = g_sed_pos + g_sed_pos 1 } {}
    ~ & < g_sed_pos n | == ( slice_byte src_v g_sed_pos ) 32 == ( slice_byte src_v g_sed_pos ) 9 {
        = g_sed_pos + g_sed_pos 1
    }
    ~ < g_sed_pos n {
        : i c ( slice_byte src_v g_sed_pos )
        ? == c 10 {
            = g_sed_pos + g_sed_pos 1
            ^
        } {}
        ? & == c 92 < + g_sed_pos 1 n {
            ( string_push_char out ( slice_byte src_v + g_sed_pos 1 ) )
            = g_sed_pos + g_sed_pos 2
        } {
            ( string_push_char out c )
            = g_sed_pos + g_sed_pos 1
        }
    }
}

@ __sed_word ( Slice u ) src_v String out → v {
    : i n ( slice_len [u] src_v )
    ( string_clear out )
    ~ & < g_sed_pos n | == ( slice_byte src_v g_sed_pos ) 32 == ( slice_byte src_v g_sed_pos ) 9 {
        = g_sed_pos + g_sed_pos 1
    }
    ~ < g_sed_pos n {
        : i c ( slice_byte src_v g_sed_pos )
        ? | | | == c 10 == c 59 == c 32 == c 125 { ^ } {}
        ( string_push_char out c )
        = g_sed_pos + g_sed_pos 1
    }
}

@ __sed_parse s src ( Vec SedCmd ) out → v {
    : ( Slice u ) src_v ( slice_of_str src )
    : i n ( slice_len [u] src_v )
    = g_sed_pos 0
    ~ < g_sed_pos n {
        ( __sed_skip_ws src_v )
        ~ & < g_sed_pos n == ( slice_byte src_v g_sed_pos ) 10 { = g_sed_pos + g_sed_pos 1 ( __sed_skip_ws src_v ) }
        ? >= g_sed_pos n { ^ } {}
        // A comment runs to end of line.
        ? == ( slice_byte src_v g_sed_pos ) 35 {
            ~ & < g_sed_pos n != ( slice_byte src_v g_sed_pos ) 10 { = g_sed_pos + g_sed_pos 1 }
        } {
            : ~ i a1kind 0
            : ~ i a1line 0
            : ~ Regex a1re ( _grep_empty_regex )
            : ~ i a2kind 0
            : ~ i a2line 0
            : ~ Regex a2re ( _grep_empty_regex )
            ( __sed_addr src_v a1kind a1line a1re )
            ? & != a1kind SED_ADDR_NONE == ( __sed_at src_v ) 44 {
                = g_sed_pos + g_sed_pos 1
                ( __sed_addr src_v a2kind a2line a2re )
            } {}
            : ~ b negate F
            ~ & < g_sed_pos n == ( slice_byte src_v g_sed_pos ) 33 {
                = negate ! negate
                = g_sed_pos + g_sed_pos 1
            }
            ( __sed_skip_ws src_v )
            ? >= g_sed_pos n { ^ } {}
            : i cmd ( slice_byte src_v g_sed_pos )
            = g_sed_pos + g_sed_pos 1
            : String arg1 ( string_new )
            : String arg2 ( string_new )
            : ~ Regex re ( _grep_empty_regex )
            : ~ b has_re F
            : ~ i sflags 0
            : ~ i soccur 0
            ? == cmd 115 {  // s
                : i delim ( __sed_at src_v )
                = g_sed_pos + g_sed_pos 1
                : String pat ( string_new )
                ? ! ( __sed_chunk src_v delim pat ) { = g_sed_bad T } {}
                ? ! ( __sed_chunk src_v delim arg1 ) { = g_sed_bad T } {}
                // Flags run until the command separator.
                : ~ b more T
                ~ & more < g_sed_pos n {
                    : i f ( slice_byte src_v g_sed_pos )
                    ? == f 103 { = sflags | sflags SED_S_GLOBAL = g_sed_pos + g_sed_pos 1 } {
                        ? == f 112 { = sflags | sflags SED_S_PRINT = g_sed_pos + g_sed_pos 1 } {
                            ? | == f 105 == f 73 { = sflags | sflags SED_S_ICASE = g_sed_pos + g_sed_pos 1 } {
                                ? ( bx_is_digit f ) {
                                    : ~ i v 0
                                    ~ & < g_sed_pos n ( bx_is_digit ( slice_byte src_v g_sed_pos ) ) {
                                        = v + * v 10 - ( slice_byte src_v g_sed_pos ) 48
                                        = g_sed_pos + g_sed_pos 1
                                    }
                                    = soccur ? > v 0 - v 1 0
                                } { = more F } } } }
                }
                = re ( __sed_compile_re pat != 0 & sflags SED_S_ICASE )
                = has_re T
            } {
                ? == cmd 121 {  // y
                    : i delim ( __sed_at src_v )
                    = g_sed_pos + g_sed_pos 1
                    ? ! ( __sed_chunk src_v delim arg1 ) { = g_sed_bad T } {}
                    ? ! ( __sed_chunk src_v delim arg2 ) { = g_sed_bad T } {}
                } {
                    ? | | == cmd 97 == cmd 105 == cmd 99 {  // a i c
                        ( __sed_text src_v arg1 )
                    } {
                        ? | | | | == cmd 98 == cmd 116 == cmd 58 == cmd 114 == cmd 119 {  // b t : r w
                            ( __sed_word src_v arg1 )
                        } {}
                    }
                }
            }
            ( vec_push [SedCmd] out @ SedCmd {
                a1kind a1line a1re a2kind a2line a2re negate cmd re has_re arg1 arg2 sflags soccur -1
            } )
        }
    }
}

// Resolve every `{` to the index just past its `}`.
@ __sed_link ( Vec SedCmd ) cmds → v {
    : i n ( vec_len [SedCmd] cmds )
    : ( Vec i ) stack ( vec_new [i] )
    : ~ i i 0
    ~ < i n {
        ?? ( vec_get [SedCmd] cmds i ) {
            T c → {
                ? == . c cmd 123 { ( vec_push [i] stack i ) } {}
                ? == . c cmd 125 {
                    ?? ( vec_pop [i] stack ) {
                        T open → {
                            ?? ( vec_get [SedCmd] cmds open ) {
                                T oc → {
                                    : b _ok ( vec_set [SedCmd] cmds open @ SedCmd {
                                        . oc a1kind . oc a1line . oc a1re . oc a2kind . oc a2line . oc a2re
                                        . oc negate . oc cmd . oc re . oc has_re . oc arg1 . oc arg2
                                        . oc sflags . oc soccur + i 1
                                    } )
                                }
                                F _ → {}
                            }
                        }
                        F _ → {}
                    }
                } {}
            }
            F _ → {}
        }
        = i + i 1
    }
}

// ── Execution ─────────────────────────────────────────────────────

// A command's searches, kept from line to line with what they worked out.
: SedScans {
    RegexScan a1
    RegexScan a2
    RegexScan re
}

@ __sed_scans SedCmd c → SedScans {
    : b groups ( __sed_names_group ( string_data . c arg1 ) )
    ^ @ SedScans { ( regex_scan . c a1re ) ( regex_scan . c a2re ) ? groups ( regex_scan_caps . c re ) ( regex_scan . c re ) }
}

@ __sed_re_hit inout RegexScan scan String line → b { ^ ?? ( regex_first scan ( string_bytes line ) ) { T _ → T F _ → F } }

// Does this command apply to the current line? `ranges` carries each
// command's open/closed range state across lines.
@ __sed_selects SedCmd c inout SedScans scans ( Vec i ) ranges i idx i lineno b is_last String line → b {
    : ~ b hit F
    ? == . c a1kind SED_ADDR_NONE {
        = hit T
    } {
        : ~ i state 0
        ?? ( vec_get [i] ranges idx ) { T x → { = state x } F _ → {} }
        ? == . c a2kind SED_ADDR_NONE {
            ? == . c a1kind SED_ADDR_LINE { = hit == lineno . c a1line } {}
            ? == . c a1kind SED_ADDR_LAST { = hit is_last } {}
            ? == . c a1kind SED_ADDR_RE { = hit ( __sed_re_hit . scans a1 line ) } {}
        } {
            ? == state 0 {
                : ~ b starts F
                ? == . c a1kind SED_ADDR_LINE { = starts == lineno . c a1line } {}
                ? == . c a1kind SED_ADDR_LAST { = starts is_last } {}
                ? == . c a1kind SED_ADDR_RE { = starts ( __sed_re_hit . scans a1 line ) } {}
                ? starts {
                    = hit T
                    // A numeric end address already passed means the
                    // range covers exactly this one line.
                    : ~ b closes F
                    ? == . c a2kind SED_ADDR_LINE { = closes <= . c a2line lineno } {}
                    : b _s ( vec_set [i] ranges idx ? closes 0 1 )
                } {}
            } {
                = hit T
                : ~ b ends F
                ? == . c a2kind SED_ADDR_LINE { = ends >= lineno . c a2line } {}
                ? == . c a2kind SED_ADDR_LAST { = ends is_last } {}
                ? == . c a2kind SED_ADDR_RE { = ends ( __sed_re_hit . scans a2 line ) } {}
                ? ends { : b _s ( vec_set [i] ranges idx 0 ) } {}
            }
        }
    }
    ^ ? . c negate ! hit hit
}

// Does the replacement name a group, `\1` to `\9`?
@ __sed_names_group s tmpl → b {
    : ( Slice u ) t ( slice_of_str tmpl )
    : ~ i k 0
    ~ < + k 1 . t len {
        ? == ( slice_byte t k ) 92 {
            : i e ( slice_byte t + k 1 )
            ? & >= e 49 <= e 57 { ^ T } {}
            = k + k 2
        } { = k + k 1 }
    }
    ^ F
}

// s/// over the pattern space. Returns T when anything changed.
@ __sed_subst SedCmd c inout RegexScan scan String space → b {
    : b global != 0 & . c sflags SED_S_GLOBAL
    : String probe ? != 0 & . c sflags SED_S_ICASE ( _grep_lower ( string_data space ) ) ( string_clone space )
    : ( Slice u ) looked ( string_bytes probe )
    : ( Slice u ) text ( string_bytes space )
    : s tmpl ( string_data . c arg1 )
    : ( Vec i ) slots ( vec_new [i] )
    : String out ( string_new )
    : ~ i copied 0
    : ~ i seen 0
    : ~ i ended -1  // where the last match did
    : ~ b changed F
    : ~ b more T
    : ~ ? Match found ( regex_first scan looked )
    ~ more {
        ?? found {
            F _ → { = more F }
            T m → {
                : i end + . m start . m len
                // (An empty match where the last one ended is none.)
                ? | > . m len 0 != end ended {
                    ? ? global >= seen . c soccur == seen . c soccur {
                        ( string_push_window out text copied - . m start copied )
                        ( regex_groups scan slots )
                        ( regex_expand_into out text slots tmpl )
                        = copied end
                        = changed T
                        ? ! global { = more F } {}
                    } {}
                    = seen + seen 1
                    = ended end
                } {}
                ? more { = found ( regex_next scan looked ) } {}
            }
        }
    }
    ? changed {
        ( string_push_window out text copied - . text len copied )
        ( string_clear space )
        ( string_append space out )
    } {}
    ^ changed
}

@ __sed_translit SedCmd c String space → v {
    : s from ( string_data . c arg1 )
    : ( Slice u ) from_v ( slice_of_str from )
    : s to ( string_data . c arg2 )
    : ( Slice u ) to_v ( slice_of_str to )
    : i fn ( nurl_str_len from )
    : i tn ( nurl_str_len to )
    : i n ( string_len space )
    : String out ( string_new )
    : ~ i i 0
    ~ < i n {
        : i ch ( string_get space i )
        : ~ i outc ch
        : ~ i j 0
        ~ < j fn {
            ? == ( slice_byte from_v j ) ch {
                = outc ? < j tn ( slice_byte to_v j ) ch
                = j fn
            } { = j + j 1 }
        }
        ( string_push_char out outc )
        = i + i 1
    }
    ( string_clear space )
    ( string_append space out )
}

// A file whose last line has no newline must not grow one — `sed` is a
// filter, and a filter that silently appends a byte breaks every
// checksum downstream of it. The missing terminator is therefore
// remembered rather than invented: if anything else is printed after
// such a line, the newline that separates them is emitted then.
: ~ b g_sed_nonl F

@ __sed_out_prep String out → v {
    ? g_sed_nonl {
        ( string_push_char out 10 )
        = g_sed_nonl F
    } {}
}

@ __sed_emit String out String line b had_nl → v {
    ( __sed_out_prep out )
    ( string_append out line )
    ? had_nl { ( string_push_char out 10 ) } { = g_sed_nonl T }
}

// Find the index of a label, or -1.
@ __sed_label ( Vec SedCmd ) cmds String name → i {
    : i n ( vec_len [SedCmd] cmds )
    : ~ i i 0
    ~ < i n {
        ?? ( vec_get [SedCmd] cmds i ) {
            T c → {
                ? & == . c cmd 58 ( string_eq . c arg1 name ) { ^ i } {}
            }
            F _ → {}
        }
        = i + i 1
    }
    ^ -1
}

: ~ b g_sed_quit F
: ~ i g_sed_rc 0

// Where the text goes: standard output, or for -i the file that is to take the
// place of the one that is read.
: SedTo {
    File f
    b in_file
    b ok
}

@ __sed_put inout SedTo to String out → v {
    ? ! . to in_file { ( bx_write out ) } {
        ? & . to ok > ( string_len out ) 0 { ?? ( file_write_chunk . to f ( slice_to_vec [u] ( string_bytes out ) ) ) { T _ → {} F _ → { = . to ok F } } } {}
    }
    ( string_clear out )
}

@ __sed_stream ( Vec SedCmd ) cmds ( Vec i ) ranges s path b quiet String out inout SedTo to → i {
    ?? ( bx_reader path ) {
        F _ → { ^ 1 }
        T br → {
            : String space ( string_new )
            : String ahead ( string_new )
            : ~ b space_nl T
            : ~ b ahead_nl T
            : String hold ( string_new )
            : String append ( string_new )
            : ~ b have_space F
            : ~ b have_ahead F
            : ~ i lineno 0
            : i ncmds ( vec_len [SedCmd] cmds )
            : ~ ( Vec SedScans ) scans ( vec_with_cap [SedScans] ncmds )
            ~ c cmds { ( vec_push [SedScans] scans ( __sed_scans c ) ) }
            = g_sed_nonl F
            // (Only '\n' is a terminator: a '\r' is DATA, and every sed keeps it
            // in the pattern space so `s/\r$//` has something to remove.)
            = have_space ( bufreader_read_line_lf br space space_nl )
            = have_ahead ( bufreader_read_line_lf br ahead ahead_nl )
            ~ & have_space ! g_sed_quit {
                = lineno + lineno 1
                : ~ b is_last ! have_ahead
                : ~ b deleted F
                : ~ b tflag F
                : ~ b restart T
                ~ restart {
                    = restart F
                    : ~ i pc 0
                    ~ & < pc ncmds ! deleted {
                        : ~ i next + pc 1
                        ?? ( vec_get [SedCmd] cmds pc ) {
                            T c → {
                                : b sel ( vec_apply [SedScans b] scans pc F \ inout SedScans x → b { ^ ( __sed_selects c x ranges pc lineno is_last space ) } )
                                : i k . c cmd
                                // A flat chain of guarded statements, not
                                // a nested ternary: the dispatch is two
                                // dozen arms deep and one mis-nested
                                // brace in a prefix-ternary tower is a
                                // bug you find by counting.
                                ? & == k 123 ! sel { = next . c jump } {}
                                ? & sel == k 115 {
                                    ? ( vec_apply [SedScans b] scans pc F \ inout SedScans x → b { ^ ( __sed_subst c . x re space ) } ) {
                                        = tflag T
                                        ? != 0 & . c sflags SED_S_PRINT { ( __sed_emit out space space_nl ) } {}
                                    } {}
                                } {}
                                ? & sel == k 112 { ( __sed_emit out space space_nl ) } {}
                                ? & sel == k 80 {
                                    : i pn ( string_len space )
                                    : ~ i e 0
                                    ~ & < e pn != ( string_get space e ) 10 { = e + e 1 }
                                    ( __sed_out_prep out )
                                    ( string_push_window out ( string_bytes space ) 0 e )
                                    ( string_push_char out 10 )
                                } {}
                                ? & sel == k 100 { = deleted T } {}
                                ? & sel == k 68 {
                                    : i pn ( string_len space )
                                    : ~ i e 0
                                    ~ & < e pn != ( string_get space e ) 10 { = e + e 1 }
                                    ? >= e pn { = deleted T } {
                                        : String rest ( string_substr space + e 1 - pn + e 1 )
                                        ( string_clear space )
                                        ( string_append space rest )
                                        = restart T
                                        = next ncmds
                                    }
                                } {}
                                ? & sel == k 113 {
                                    ? ! quiet { ( __sed_emit out space space_nl ) } {}
                                    = g_sed_quit T
                                    = deleted T
                                } {}
                                ? & sel == k 110 {
                                    ? ! quiet { ( __sed_emit out space space_nl ) } {}
                                    ? have_ahead {
                                        ( string_clear space )
                                        ( string_append space ahead )
                                        = space_nl ahead_nl
                                        = lineno + lineno 1
                                        = have_ahead ( bufreader_read_line_lf br ahead ahead_nl )
                                        = is_last ! have_ahead
                                    } {
                                        = deleted T
                                        = have_space F
                                    }
                                } {}
                                ? & sel == k 78 {
                                    ? have_ahead {
                                        ( string_push_char space 10 )
                                        ( string_append space ahead )
                                        = space_nl ahead_nl
                                        = lineno + lineno 1
                                        = have_ahead ( bufreader_read_line_lf br ahead ahead_nl )
                                        = is_last ! have_ahead
                                    } { = next ncmds }
                                } {}
                                ? & sel == k 61 {
                                    ( __sed_out_prep out )
                                    ( string_push_int out lineno )
                                    ( string_push_char out 10 )
                                } {}
                                ? & sel == k 97 {
                                    ( string_append append . c arg1 )
                                    ( string_push_char append 10 )
                                } {}
                                ? & sel == k 105 {
                                    ( __sed_out_prep out )
                                    ( string_append out . c arg1 )
                                    ( string_push_char out 10 )
                                } {}
                                ? & sel == k 99 {
                                    ( __sed_out_prep out )
                                    ( string_append out . c arg1 )
                                    ( string_push_char out 10 )
                                    = deleted T
                                } {}
                                ? & sel == k 121 { ( __sed_translit c space ) } {}
                                ? & sel == k 104 {
                                    ( string_clear hold )
                                    ( string_append hold space )
                                } {}
                                ? & sel == k 72 {
                                    ( string_push_char hold 10 )
                                    ( string_append hold space )
                                } {}
                                ? & sel == k 103 {
                                    ( string_clear space )
                                    ( string_append space hold )
                                } {}
                                ? & sel == k 71 {
                                    ( string_push_char space 10 )
                                    ( string_append space hold )
                                } {}
                                ? & sel == k 120 {
                                    : String tmp ( string_clone space )
                                    ( string_clear space )
                                    ( string_append space hold )
                                    ( string_clear hold )
                                    ( string_append hold tmp )
                                } {}
                                ? & sel == k 98 {
                                    ? == ( string_len . c arg1 ) 0 { = next ncmds } {
                                        : i t ( __sed_label cmds . c arg1 )
                                        = next ? >= t 0 t ncmds
                                    }
                                } {}
                                ? & sel == k 116 {
                                    ? tflag {
                                        = tflag F
                                        ? == ( string_len . c arg1 ) 0 { = next ncmds } {
                                            : i t ( __sed_label cmds . c arg1 )
                                            = next ? >= t 0 t ncmds
                                        }
                                    } {}
                                } {}
                                ? & sel == k 114 {
                                    ?? ( read_file ( string_data . c arg1 ) ) {
                                        T txt → {
                                            ( string_append append txt )
                                        }
                                        F _ → {}
                                    }
                                } {}
                                ? & sel == k 119 {
                                    ?? ( file_append ( string_data . c arg1 ) ) {
                                        T f → {
                                            : ( Vec u ) bytes ( vec_new [u] )
                                            : i sn ( string_len space )
                                            : ~ i q 0
                                            ~ < q sn { ( vec_push [u] bytes # u ( string_get space q ) ) = q + q 1 }
                                            ( vec_push [u] bytes # u 10 )
                                            ?? ( file_write_chunk f bytes ) { T _ → {} F _ → {} }
                                            ( file_close f )
                                        }
                                        F _ → {}
                                    }
                                } {}
                            }
                            F _ → {}
                        }
                        = pc next
                    }
                }
                ? & ! deleted ! quiet { ( __sed_emit out space space_nl ) } {}
                ? > ( string_len append ) 0 {
                    ( __sed_out_prep out )
                    ( string_append out append )
                    ( string_clear append )
                } {}
                ? > ( string_len out ) 32768 { ( __sed_put to out ) } {}
                ? & have_space ! g_sed_quit {
                    ? have_ahead {
                        ( string_clear space )
                        ( string_append space ahead )
                        = space_nl ahead_nl
                        = have_ahead ( bufreader_read_line_lf br ahead ahead_nl )
                    } { = have_space F }
                } {}
            }
            // (Half of the input is not all of it: with -i it must not take the place
            // of the file.)
            : b broken ( bufreader_error br )
            ( bufreader_close br )
            ? broken { ( bx_err_at path ( bx_ioerr @ IoErr { ReadFailed } ) ) } {}
            ^ ? broken 1 0
        }
    }
}

// -i: what the script makes of `p` takes its place when it is whole; until then, and
// if anything fails, `p` is as it was.
@ __sed_in_place ( Vec SedCmd ) cmds ( Vec i ) ranges s p b quiet → i {
    : FileStat st ?? ( fs_stat p ) { T x → x F e → { ( bx_err_at p ( bx_ioerr e ) ) ^ 1 } }
    ? ! ( stat_is_file st ) { ( bx_err_at p `not a file; not edited` ) ^ 1 } {}
    : String beside ?? ( fs_tempfile ( string_data ( path_dirname p ) ) `.sed-` ) { T name → name F e → { ( bx_err_at p ( bx_ioerr e ) ) ^ 1 } }
    : s tmp ( string_data beside )
    : ~ SedTo to @ SedTo { ?? ( file_create tmp ) { T f → f F _ → ( file_none ) } T T }
    : String out ( string_new )
    : b read == 0 ( __sed_stream cmds ranges p quiet out to )
    ( __sed_put to out )
    : b closed ?? ( file_close . to f ) { T _ → T F _ → F }
    ? & read ! & . to ok closed { ( bx_err_at p ( bx_ioerr @ IoErr { WriteFailed } ) ) } {}
    : ~ b whole & & read . to ok closed
    ? whole {
        ( bx_as p tmp st )
        ?? ( fs_rename tmp p ) { T _ → {} F e → { ( bx_err_at p ( bx_ioerr e ) ) = whole F } }
    } {}
    ? ! whole { ?? ( file_delete tmp ) { T _ → {} F _ → {} } } {}
    ^ ? whole 0 1
}

@ ap_sed ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `ne:f:iErs` `quiet=n,silent=n,expression=e,file=f,in-place=i,regexp-extended=E,separate=s` )
    : ~ i rc 0
    = g_sed_quit F
    = g_sed_rc 0
    = g_sed_bad F
    = g_sed_ere | ( bx_has o `E` ) ( bx_has o `r` )
    ? ! ( bx_ok o ) { = rc 1 } {
        : String script ( string_new )
        : ( Vec String ) exprs ( vec_new [String] )
        ? ( bx_has o `e` ) { ( bx_vals o `e` exprs ) } {}
        ? ( bx_has o `f` ) {
            ?? ( read_file ( bx_val o `f` ) ) {
                T txt → {
                    ( vec_push [String] exprs txt )
                }
                F e → {
                    ( bx_err_at ( bx_val o `f` ) ( bx_ioerr e ) )
                    = rc 1
                }
            }
        } {}
        : i nops ( bx_operand_count o )
        : ~ i first_file 0
        ? == ( vec_len [String] exprs ) 0 {
            ? > nops 0 {
                ( vec_push [String] exprs ( string_from ( bx_operand o 0 ) ) )
                = first_file 1
            } {
                ( bx_err `no script` )
                = rc 1
            }
        } {}
        : i ne ( vec_len [String] exprs )
        : ~ i k 0
        ~ < k ne {
            ? > k 0 { ( string_push_char script 10 ) } {}
            ( string_push_str script ( bx_at exprs k ) )
            = k + k 1
        }
        ? == rc 0 {
            : ( Vec SedCmd ) cmds ( vec_new [SedCmd] )
            ( __sed_parse ( string_data script ) cmds )
            ( __sed_link cmds )
            ? g_sed_bad {
                ( bx_err `invalid script` )
                = rc 1
            } {
                : ( Vec i ) ranges ( vec_new [i] )
                : ~ i q 0
                ~ < q ( vec_len [SedCmd] cmds ) { ( vec_push [i] ranges 0 ) = q + q 1 }
                : b quiet ( bx_has o `n` )
                : i nfiles - nops first_file
                : String out ( string_new )
                ? == nfiles 0 {
                    : ~ SedTo to @ SedTo { ( file_none ) F T }
                    : i one ( __sed_stream cmds ranges `-` quiet out to )
                    ? != one 0 { = rc 1 } {}
                    ( __sed_put to out )
                } {
                    : ~ i i first_file
                    ~ & < i nops ! g_sed_quit {
                        : s p ( bx_operand o i )
                        ? ( bx_has o `i` ) { ? != 0 ( __sed_in_place cmds ranges p quiet ) { = rc 1 } {} } {
                            : ~ SedTo to @ SedTo { ( file_none ) F T }
                            ? != 0 ( __sed_stream cmds ranges p quiet out to ) { = rc 1 } {}
                            ( __sed_put to out )
                        }
                        = i + i 1
                    }
                }
            }
        } {}
    }
    ^ ? != g_sed_rc 0 g_sed_rc rc
}
