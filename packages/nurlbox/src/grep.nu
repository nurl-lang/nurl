// nurlbox/grep.nu — grep / egrep / fgrep.
//
// Three matchers behind one applet, because that is what the three
// names mean:
//
//   grep    POSIX BASIC regular expressions   (`\(`, `\|`, `\+`)
//   grep -E POSIX EXTENDED regular expressions (`(`, `|`, `+`)  = egrep
//   grep -F fixed strings, no metacharacters at all             = fgrep
//
// The engine is the stdlib's `ext/regex`, which speaks ERE. Basic
// regular expressions are therefore TRANSLATED to extended ones rather
// than approximated: in a BRE, `(` `)` `|` `+` `?` `{` `}` are literal
// characters and their backslashed forms are the operators, which is
// exactly the swap `_bre_to_ere` performs. A grep that quietly treated
// `a+` as "one or more a" would silently mis-answer every script that
// meant a literal plus.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bufio.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/cmp.nu`
$ `stdlib/ext/regex.nu`
$ `stdlib/std/panic.nu`
$ `bx.nu`
$ `filter.nu`
$ `stdlib/core/slice.nu`

: i GREP_INVERT 1
: i GREP_IGNORE 2
: i GREP_COUNT 4
: i GREP_LINENO 8
: i GREP_FILES 16
: i GREP_NOFILES 32
: i GREP_QUIET 64
: i GREP_WORD 128
: i GREP_LINE 256
: i GREP_ONLY 512
: i GREP_FIXED 1024
: i GREP_WITHNAME 2048
: i GREP_NOMATCH_FILES 4096
: i GREP_RECURSE 8192
: i GREP_SILENT 16384

// BRE → ERE. `\(` becomes `(` and a bare `(` becomes `\(`; same for
// `)`, `|`, `+`, `?`, `{`, `}`. Inside a bracket expression nothing is
// special, so the scan tracks that.
@ _bre_to_ere s pat → String {
    : ( Slice u ) pat_v ( slice_of_str pat )
    : String out ( string_new )
    : i n ( nurl_str_len pat )
    : ~ i i 0
    : ~ b in_class F
    ~ < i n {
        : i c ( slice_byte pat_v i )
        ? in_class {
            ( string_push_char out c )
            ? == c 93 { = in_class F } {}
            = i + i 1
        } {
            ? == c 91 {
                ( string_push_char out c )
                = in_class T
                = i + i 1
                // A `]` immediately after `[` or `[^` is a literal.
                ? & < i n == ( slice_byte pat_v i ) 94 {
                    ( string_push_char out 94 )
                    = i + i 1
                } {}
                ? & < i n == ( slice_byte pat_v i ) 93 {
                    ( string_push_char out 93 )
                    = i + i 1
                } {}
            } {
                ? & == c 92 < + i 1 n {
                    : i e ( slice_byte pat_v + i 1 )
                    ? | | | | | == e 40 == e 41 == e 124 == e 43 == e 63 | == e 123 == e 125 {
                        // The operator forms lose their backslash.
                        ( string_push_char out e )
                    } {
                        ( string_push_char out 92 )
                        ( string_push_char out e )
                    }
                    = i + i 2
                } {
                    ? | | | | | == c 40 == c 41 == c 124 == c 43 == c 63 | == c 123 == c 125 {
                        // …and the bare forms gain one: in a BRE they
                        // are ordinary characters.
                        ( string_push_char out 92 )
                        ( string_push_char out c )
                    } { ( string_push_char out c ) }
                    = i + i 1
                }
            }
        }
    }
    ^ out
}

@ __grep_is_word i c → b {
    ^ | | & >= c 97 <= c 122 & >= c 65 <= c 90 | & >= c 48 <= c 57 == c 95
}

// A Regex for a slot that holds none: a fixed-string pattern's, or one
// whose pattern failed to compile (the error is reported first). `^`
// always compiles; it is a real Regex, safe to drop or to run.
@ _grep_empty_regex → Regex {
    ?? ( regex_compile `^` ) {
        T r → { ^ r }
        F _ → { ( panic `the regular expression ^ did not compile` ) ^ ( _grep_empty_regex ) }
    }
}

// What a line has to contain: every pattern in one, compiled, or a single
// literal. -x and -w are part of the pattern, so that a line is accepted when
// ANY of its matches has the boundaries, not only the leftmost and longest;
// `group` is then the one that holds the match without them. Under -w the
// `core`, the pattern alone, is looked for first: most lines have no match of
// it, or one with the boundaries, and it can be skipped to by its letters.
: GrepWant {
    RegexScan scan
    RegexScan core
    b word
    b begun  // `scan` has seen this line
    String lit
    b fixed
    i group
}

// A literal as a pattern.
@ __grep_quote String out s lit → v {
    : ( Slice u ) t ( slice_of_str lit )
    : ~ i k 0
    ~ < k . t len {
        : i c ( slice_byte t k )
        // (A backslash before a letter or a digit would mean something.)
        ? | ( __grep_is_word c ) >= c 128 {} { ( string_push_char out 92 ) }
        ( string_push_char out c )
        = k + k 1
    }
}

// Case folding is done by lowering both the pattern and the line — the
// engine has no case-insensitive mode, and lowering the input is what
// every grep without one does.
@ _grep_lower s text → String {
    : String out ( string_new )
    ( _grep_lower_into out text )
    ^ out
}

// The same, appended to `out` — a per-line loop reuses one buffer.
@ _grep_lower_into String out s text → v {
    : ( Slice u ) text_v ( slice_of_str text )
    : i n ( nurl_str_len text )
    : ~ i i 0
    ~ < i n {
        : i c ( slice_byte text_v i )
        ( string_push_char out ? & >= c 65 <= c 90 + c 32 c )
        = i + i 1
    }
}

// Does `line` contain a match? The leftmost one is then in `mstart` and
// `mlen`.
@ __grep_hit inout GrepWant w ( Slice u ) line inout i mstart inout i mlen → b {
    ? . w fixed {
        = mstart ( slice_find_bytes line 0 ( string_bytes . w lit ) )
        = mlen ( string_len . w lit )
        ^ >= mstart 0
    } {}
    = . w begun F
    ? . w word {
        ?? ( regex_first . w core line ) {
            T m → {
                = mstart . m start
                = mlen . m len
                : i end + mstart mlen
                : b before & > mstart 0 ( __grep_is_word ( slice_byte line - mstart 1 ) )
                ? ! | before & < end . line len ( __grep_is_word ( slice_byte line end ) ) { ^ T } {}
            }
            F _ → { ^ F }
        }
    } {}
    = . w begun T
    ?? ( regex_first . w scan line ) {
        T m → { ( __grep_span w m mstart mlen ) ^ T }
        F _ → { ^ F }
    }
}

// The match without its boundaries.
@ __grep_span inout GrepWant w Match m inout i mstart inout i mlen → v {
    = mstart . m start
    = mlen . m len
    ? > . w group 0 {
        : ( Vec i ) slots ( vec_new [i] )
        ( regex_groups . w scan slots )
        = mstart ( vec_at [i] slots * 2 . w group )
        = mlen - ( vec_at [i] slots + * 2 . w group 1 ) mstart
    } {}
}

// The match after the one at `mstart`, for -o. F: that was the last.
@ __grep_again inout GrepWant w ( Slice u ) line inout i mstart inout i mlen → b {
    ? == . w group 0 {
        ?? ( regex_next . w scan line ) {
            T m → { ( __grep_span w m mstart mlen ) ^ T }
            F _ → { ^ F }
        }
    } {}
    ? ! . w begun { ?? ( regex_first . w scan line ) { T _ → {} F _ → { ^ F } } = . w begun T } {}
    // Under -w a match takes the byte before it along, which may be the last
    // one's own, or the one an empty match stood before. What then turns out
    // to begin before the last one ended is passed over.
    : i begun mstart
    : i end + mstart mlen
    : ~ i from ? & > mlen 0 ! ( __grep_is_word ( slice_byte line - end 1 ) ) - end 1 end
    ~ T {
        ?? ( regex_next_from . w scan line from ) {
            T m → {
                ( __grep_span w m mstart mlen )
                ? & >= mstart end | > mlen 0 > mstart begun { ^ T } {}
                = from + . m start 1
            }
            F _ → { ^ F }
        }
    }
    ^ F
}

@ __grep_emit String out s name s line i lineno i flags b with_name b only i mstart i mlen → v {
    : ( Slice u ) line_v ( slice_of_str line )
    ? with_name {
        ( string_push_str out name )
        ( string_push_char out 58 )
    } {}
    ? != 0 & flags GREP_LINENO {
        ( string_push_int out lineno )
        ( string_push_char out 58 )
    } {}
    ? only {
        : ~ i k 0
        ~ < k mlen {
            ( string_push_char out ( slice_byte line_v + mstart k ) )
            = k + k 1
        }
    } {
        ( string_push_str out line )
    }
    ( string_push_char out 10 )
}

// Returns 0 when the file had at least one selected line, 1 when it had
// none, 2 on an I/O error — grep's own exit-code alphabet.
@ __grep_file inout GrepWant want s path s label i flags b with_name i maxcount inout i total → i {
    ?? ( bx_reader path ) {
        F _ → { ^ 2 }
        T br → {
            : String line ( string_new )
            : String lower ( string_new )
            : String out ( string_new )
            : ~ i lineno 0
            : ~ i hits 0
            : ~ b more T
            ~ more {
                ? ( bufreader_read_line_into br line ) {
                    = lineno + lineno 1
                    : b lowered != 0 & flags GREP_IGNORE
                    ? lowered {
                        ( string_clear lower )
                        ( _grep_lower_into lower ( string_data line ) )
                    } {}
                    : ( Slice u ) probe ( string_bytes ? lowered lower line )
                    : ~ i mstart -1
                    : ~ i mlen 0
                    : ~ b hit ( __grep_hit want probe mstart mlen )
                    ? != 0 & flags GREP_INVERT { = hit ! hit } {}
                    ? hit {
                        = hits + hits 1
                        = total + total 1
                        ? == 0 & flags | | GREP_COUNT GREP_QUIET | GREP_FILES GREP_NOMATCH_FILES {
                            ? | == 0 & flags GREP_ONLY != 0 & flags GREP_INVERT {
                                ( __grep_emit out label ( string_data line ) lineno flags with_name F 0 0 )
                            } {
                                // Each match on a line of its own, an empty one on none.
                                : ~ b another T
                                ~ another {
                                    ? > mlen 0 { ( __grep_emit out label ( string_data line ) lineno flags with_name T mstart mlen ) } {}
                                    = another ( __grep_again want probe mstart mlen )
                                }
                            }
                            ? > ( string_len out ) 32768 { ( bx_write out ) ( string_clear out ) } {}
                        } {}
                        ? & > maxcount 0 >= hits maxcount { = more F } {}
                        ? != 0 & flags GREP_QUIET { = more F } {}
                    } {}
                } { = more F }
            }
            ? != 0 & flags GREP_COUNT {
                ( string_clear out )
                ? with_name {
                    ( string_push_str out label )
                    ( string_push_char out 58 )
                } {}
                ( string_push_int out hits )
                ( string_push_char out 10 )
            } {}
            ? & != 0 & flags GREP_FILES > hits 0 {
                ( string_clear out )
                ( string_push_str out label )
                ( string_push_char out 10 )
            } {}
            ? & != 0 & flags GREP_NOMATCH_FILES == hits 0 {
                ( string_clear out )
                ( string_push_str out label )
                ( string_push_char out 10 )
            } {}
            ? == 0 & flags GREP_QUIET { ( bx_write out ) } {}
            ( bufreader_close br )
            ^ ? > hits 0 0 1
        }
    }
}

@ __grep_walk inout GrepWant want s path i flags b with_name i maxcount inout i total inout i rc → v {
    ?? ( fs_lstat path ) {
        F e → {
            ? == 0 & flags GREP_SILENT { ( bx_err_at path ( bx_ioerr e ) ) } {}
            = rc 2
        }
        T st → {
            ? ( stat_is_dir st ) {
                ?? ( dir_list path ) {
                    T names → {
                        ( sort_by [String] names \ String a String b → i { ^ ( cmp_string a b ) } )
                        : i n ( vec_len [String] names )
                        : ~ i k 0
                        ~ < k n {
                            : String sub ( path_join path ( bx_at names k ) )
                            ( __grep_walk want ( string_data sub ) flags with_name maxcount total rc )
                            = k + k 1
                        }
                    }
                    F e2 → {
                        ? == 0 & flags GREP_SILENT { ( bx_err_at path ( bx_ioerr e2 ) ) } {}
                        = rc 2
                    }
                }
            } {
                ? ( stat_is_symlink st ) {} {
                    : i one ( __grep_file want path path flags with_name maxcount total )
                    ? & == one 2 != rc 0 {} {}
                    ? == one 2 { = rc 2 } {}
                }
            }
        }
    }
}

@ ap_grep ( Vec String ) argv → i {
    // egrep / fgrep are grep with a matcher preselected.
    : String me_s ( bx_name )
    : s me ( string_data me_s )
    : BxOpts o ( bx_getopt argv 1 `EFivnce:lLqwxohHrRsm:f:` `extended-regexp=E,fixed-strings=F,ignore-case=i,invert-match=v,line-number=n,count=c,files-with-matches=l,files-without-match=L,quiet=q,silent=q,word-regexp=w,line-regexp=x,only-matching=o,no-filename=h,with-filename=H,recursive=r,regexp=e,file=f,max-count=m` )
    : ~ i rc 1
    ? ! ( bx_ok o ) { = rc 2 } {
        : ~ i flags 0
        : ~ b extended | ( bx_has o `E` ) ( bx_streq me `egrep` )
        ? | ( bx_has o `F` ) ( bx_streq me `fgrep` ) { = flags | flags GREP_FIXED } {}
        ? ( bx_has o `i` ) { = flags | flags GREP_IGNORE } {}
        ? ( bx_has o `v` ) { = flags | flags GREP_INVERT } {}
        ? ( bx_has o `n` ) { = flags | flags GREP_LINENO } {}
        ? ( bx_has o `c` ) { = flags | flags GREP_COUNT } {}
        ? ( bx_has o `l` ) { = flags | flags GREP_FILES } {}
        ? ( bx_has o `L` ) { = flags | flags GREP_NOMATCH_FILES } {}
        ? ( bx_has o `q` ) { = flags | flags GREP_QUIET } {}
        ? ( bx_has o `w` ) { = flags | flags GREP_WORD } {}
        ? ( bx_has o `x` ) { = flags | flags GREP_LINE } {}
        ? ( bx_has o `o` ) { = flags | flags GREP_ONLY } {}
        ? | ( bx_has o `r` ) ( bx_has o `R` ) { = flags | flags GREP_RECURSE } {}
        ? ( bx_has o `s` ) { = flags | flags GREP_SILENT } {}
        : i maxcount ? ( bx_has o `m` ) ( nurl_str_to_int ( bx_val o `m` ) ) 0
        // Pattern sources: -e, -f, or the first operand.
        : ( Vec String ) rawpats ( vec_new [String] )
        ? ( bx_has o `e` ) { ( bx_vals o `e` rawpats ) } {}
        ? ( bx_has o `f` ) {
            ( bx_read_lines ( bx_val o `f` ) rawpats )
        } {}
        : i nops ( bx_operand_count o )
        : ~ i first_file 0
        ? == ( vec_len [String] rawpats ) 0 {
            ? > nops 0 {
                ( vec_push [String] rawpats ( string_from ( bx_operand o 0 ) ) )
                = first_file 1
            } {}
        } {}
        ? == ( vec_len [String] rawpats ) 0 {
            ( bx_err `usage: grep [-EFivncl] PATTERN [FILE]...` )
            = rc 2
        } {
            // One pattern of them all: `(one)|(two)`, within the boundaries
            // that -x and -w ask for.
            : String all ( string_new )
            : ~ b compiled T
            : i npat ( vec_len [String] rawpats )
            : ~ i pi 0
            ~ < pi npat {
                : s raw ( bx_at rawpats pi )
                : String src ? != 0 & flags GREP_IGNORE ( _grep_lower raw ) ( string_from raw )
                : String ere ( string_new )
                ? != 0 & flags GREP_FIXED { ( __grep_quote ere ( string_data src ) ) } {
                    ( string_append ere ? extended src ( _bre_to_ere ( string_data src ) ) )
                }
                // (Alone, too: `a)|(b` is no pattern, though `(a)|(b)` is.)
                ? | == 0 ( string_len ere ) ?? ( regex_compile ( string_data ere ) ) { T _ → T F _ → F } {} {
                    ( bx_err_at ( string_data src ) `invalid regular expression` )
                    = compiled F
                }
                ? > pi 0 { ( string_push_char all 124 ) } {}
                ( string_push_char all 40 )
                ( string_append all ere )
                ( string_push_char all 41 )
                = pi + pi 1
            }
            ? ! compiled { = rc 2 } {
                : b word & != 0 & flags GREP_WORD == 0 & flags GREP_LINE
                : b only & != 0 & flags GREP_ONLY == 0 & flags GREP_INVERT
                : String pat ( string_from ? != 0 & flags GREP_LINE `^(` ? word `(^|\\W)(` `` )
                ( string_append pat all )
                ( string_push_str pat ? != 0 & flags GREP_LINE `)$` ? word `)(\\W|$)` `` )
                : Regex rx ?? ( regex_compile ( string_data pat ) ) { T r → r F _ → ( _grep_empty_regex ) }
                : Regex core ? word ?? ( regex_compile ( string_data all ) ) { T r → r F _ → ( _grep_empty_regex ) } ( Regex_share rx )
                : b fixed & & & != 0 & flags GREP_FIXED == npat 1 == 0 & flags | GREP_LINE GREP_WORD ! only
                : String lit ? != 0 & flags GREP_IGNORE ( _grep_lower ( bx_at rawpats 0 ) ) ( string_from ( bx_at rawpats 0 ) )
                : i group ? & word only 2 0
                : ~ GrepWant want @ GrepWant { ? > group 0 ( regex_scan_caps rx ) ( regex_scan rx ) ( regex_scan core ) word F lit fixed group }
                : i nfiles - nops first_file
                : b with_name & == 0 & flags GREP_NOFILES | ( bx_has o `H` ) | > nfiles 1 != 0 & flags GREP_RECURSE
                : ~ i total 0
                : ~ i walkrc 0
                ? == nfiles 0 {
                    : i one ( __grep_file want `-` `(standard input)` flags F maxcount total )
                    ? == one 2 { = walkrc 2 } {}
                } {
                    : ~ i i first_file
                    ~ < i nops {
                        : s p ( bx_operand o i )
                        ? != 0 & flags GREP_RECURSE {
                            ( __grep_walk want p flags with_name maxcount total walkrc )
                        } {
                            : i one ( __grep_file want p p flags with_name maxcount total )
                            ? == one 2 {
                                ? == 0 & flags GREP_SILENT {} {}
                                = walkrc 2
                            } {}
                        }
                        = i + i 1
                    }
                }
                = rc ? == walkrc 2 2 ? > total 0 0 1
            }
        }
    }
    ^ rc
}
