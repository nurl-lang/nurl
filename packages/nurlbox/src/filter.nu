// nurlbox/filter.nu — the line-shaped filters.
//
// tac / rev / nl / cut / tr / sort / uniq / tee / comm / paste / fold /
// expand / unexpand / split / cmp.
//
// Each reads its inputs through `bx_reader`, so `-` and a missing
// operand both mean stdin, and each writes through one String buffer so
// a long run costs one write per few thousand lines rather than one per
// line.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bufio.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/cmp.nu`
$ `bx.nu`
$ `stdlib/core/slice.nu`

// Collect every line of one input, newlines stripped.
@ bx_read_lines s path ( Vec String ) out → b {
    ?? ( bx_reader path ) {
        F _ → { ^ F }
        T br → {
            : String line ( string_new )
            : ~ b more T
            ~ more {
                ? ( bx_line br line ) {
                    ( vec_push [String] out ( string_clone line ) )
                } { = more F }
            }
            ( bufreader_close br )
            ^ T
        }
    }
}

// ── tac ───────────────────────────────────────────────────────────

// A file is read from its end, a piece at a time: its last lines are there at
// once, however long it is. What has no end to go to is read whole first.
@ ap_tac ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `` `` )
    ? ! ( bx_ok o ) { ^ 1 } {}
    : ( Vec String ) ins ( vec_new [String] )
    ( bx_inputs o ins )
    : ~ i rc 0
    : ~ i k 0
    ~ < k ( vec_len [String] ins ) {
        : s path ( bx_at ins k )
        : ~ b ok T
        : ~ BxSource src ( bx_source path )
        ? && ( bx_open src ok ) ! ( __tac_file . src f path ok ) {
            : ( Vec u ) data ( bx_rest src ok )
            : String out ( string_new )
            : ( Vec ( Vec u ) ) rest ( vec_new [( Vec u )] )
            ( __tac_piece out ( slice_from_vec [u] data ) rest )
            ( __tac_line out ( slice_empty [u] ) rest )
            ( bx_write out )
        } {}
        ? ! ok { = rc 1 } {}
        = k + k 1
    }
    ^ rc
}

// The lines of `f` from the last to the first; F, and nothing done, when it is
// not a file one can go to the end of.
@ __tac_file File f s path inout b ok → b {
    ? ! ( file_is_open f ) { ^ F } {}
    : i size ?? ( file_seek f 0 FS_SEEK_END ) { T n → n F _ → { ^ F } }
    // (What the kernel makes up has no size: it is read whole.)
    ? <= size 0 {
        ?? ( file_seek f 0 FS_SEEK_SET ) { T _ → {} F _ → {} }
        ^ F
    } {}
    : String out ( string_new )
    : ( Vec ( Vec u ) ) rest ( vec_new [( Vec u )] )
    : ~ i at size
    ~ > at 0 {
        : i n ? < at BX_PIECE at BX_PIECE
        = at - at n
        ?? ( file_read_at f at n ) {
            T piece → {
                ( __tac_piece out ( slice_from_vec [u] piece ) rest )
                ( bx_spill out )
            }
            F e → {
                ( bx_write out )
                ( bx_err_at path ( bx_ioerr e ) )
                = ok F
                ^ T
            }
        }
    }
    ( __tac_line out ( slice_empty [u] ) rest )
    ( bx_write out )
    ^ T
}

// The lines that begin in `t`, last first. `rest` is what comes behind it and
// belongs to its last line, the piece nearest to `t` last; it is left with what
// `t` has of a line that begins before it.
@ __tac_piece String out ( Slice u ) t ( Vec ( Vec u ) ) rest → v {
    : ~ i end ( slice_len [u] t )
    : ~ i k end
    ~ > k 0 {
        = k - k 1
        ? == # i ( slice_at [u] t k ) 10 {
            ( __tac_line out ( slice_window [u] t + k 1 - end + k 1 ) rest )
            = end + k 1
        } {}
    }
    ? > end 0 { ( vec_push [( Vec u )] rest ( slice_to_vec [u] ( slice_window [u] t 0 end ) ) ) } {}
}

// One line: `head`, and then `rest`, which it uses up.
@ __tac_line String out ( Slice u ) head ( Vec ( Vec u ) ) rest → v {
    ( string_push_window out head 0 ( slice_len [u] head ) )
    : ~ i k ( vec_len [( Vec u )] rest )
    ~ > k 0 {
        = k - k 1
        : ( Slice u ) more ( slice_from_vec [u] ( vec_at [( Vec u )] rest k ) )
        ( string_push_window out more 0 ( slice_len [u] more ) )
    }
    ( vec_clear [( Vec u )] rest )
}

// ── rev ───────────────────────────────────────────────────────────

@ ap_rev ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `` `` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : ( Vec String ) ins ( vec_new [String] )
        ( bx_inputs o ins )
        : i ni ( vec_len [String] ins )
        : ~ i k 0
        ~ < k ni {
            ?? ( bx_reader ( bx_at ins k ) ) {
                F _ → { = rc 1 }
                T br → {
                    : String line ( string_new )
                    : String out ( string_new )
                    : ~ b whole T
                    ~ ( bufreader_read_line_lf br line whole ) {
                        : ~ i j ( string_len line )
                        ~ > j 0 {
                            ( string_push_char out ( string_get line - j 1 ) )
                            = j - j 1
                        }
                        ? whole { ( string_push_char out 10 ) } {}
                        ( bx_spill out )
                    }
                    ( bx_write out )
                    ( bufreader_close br )
                }
            }
            = k + k 1
        }
    }
    ^ rc
}

// ── nl ────────────────────────────────────────────────────────────

@ ap_nl ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `b:n:s:w:v:i:` `body-numbering=b,number-format=n,number-separator=s,number-width=w,starting-line-number=v,line-increment=i` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : s style ? ( bx_has o `b` ) ( bx_val o `b` ) `t`
        : s fmt ? ( bx_has o `n` ) ( bx_val o `n` ) `rn`
        : b every ( bx_streq style `a` )
        : b some ( bx_streq style `t` )
        : b left ( bx_streq fmt `ln` )
        : i fill ? ( bx_streq fmt `rz` ) 48 32
        : s sep ? ( bx_has o `s` ) ( bx_val o `s` ) `\t`
        : i width ? ( bx_has o `w` ) ( nurl_str_to_int ( bx_val o `w` ) ) 6
        : i start ? ( bx_has o `v` ) ( nurl_str_to_int ( bx_val o `v` ) ) 1
        : i step ? ( bx_has o `i` ) ( nurl_str_to_int ( bx_val o `i` ) ) 1
        : ( Vec String ) ins ( vec_new [String] )
        ( bx_inputs o ins )
        : ~ i num start
        : i ni ( vec_len [String] ins )
        : ~ i k 0
        ~ < k ni {
            ?? ( bx_reader ( bx_at ins k ) ) {
                F _ → { = rc 1 }
                T br → {
                    : String line ( string_new )
                    : String out ( string_new )
                    : ~ b more T
                    ~ more {
                        ? ( bx_line br line ) {
                            : b blank == ( string_len line ) 0
                            : b numbered | every & some ! blank
                            ? numbered {
                                : i before ( string_len out )
                                ? left {
                                    ( string_push_int out num )
                                    ~ < ( string_len out ) + before width { ( string_push_char out 32 ) }
                                } { ( bx_push_int out num width fill ) }
                                ( string_push_str out sep )
                                = num + num step
                            } {
                                // (As many blanks as the number and what follows it take.)
                                : ~ i q + width ( nurl_str_len sep )
                                ~ > q 0 { ( string_push_char out 32 ) = q - q 1 }
                            }
                            ( string_append out line )
                            ( string_push_char out 10 )
                            ( bx_spill out )
                        } { = more F }
                    }
                    ( bx_write out )
                    ( bufreader_close br )
                }
            }
            = k + k 1
        }
    }
    ^ rc
}

// ── cut ───────────────────────────────────────────────────────────

// A LIST like `1,3-5,7-`. Ranges are 1-based and `N-` means "to the end",
// which is how every cut spells it. In order, and none touching another: one
// walk over them goes along with the walk over a line.
: CutRange {
    i lo
    i hi
}

: CutList {
    ( Vec CutRange ) ranges
    b ok
}

// Past the end of any line: what `N-` goes to, and what a longer number is.
: i CUT_FAR 4611686018427387904

// The number at `i` of `t`, which is left past it; -1 where there is none.
@ __cut_number ( Slice u ) t inout i i → i {
    : i n ( slice_len [u] t )
    : ~ i v -1
    ~ & < i n ( bx_is_digit ( slice_byte t i ) ) {
        = v ? < v / CUT_FAR 10 + * ? < v 0 0 v 10 - ( slice_byte t i ) 48 CUT_FAR
        = i + i 1
    }
    ^ v
}

@ __cut_parse s spec → CutList {
    : ( Slice u ) spec_v ( slice_of_str spec )
    : ( Vec CutRange ) all ( vec_new [CutRange] )
    : ~ b ok T
    : i n ( nurl_str_len spec )
    : ~ i i 0
    ~ < i n {
        : i a ( __cut_number spec_v i )
        : ~ i b a
        ? & < i n == ( slice_byte spec_v i ) 45 {
            = i + i 1
            = b ( __cut_number spec_v i )
            ? & < a 0 < b 0 { = ok F } {}
            ? < b 0 { = b CUT_FAR } {}
        } {
            ? < a 0 { = ok F } {}
        }
        // (`-3` is from the first on. There is no byte 0, and no range backwards.)
        : i from ? < a 0 1 a
        ? | == from 0 < b from { = ok F } {}
        ( vec_push [CutRange] all @ CutRange { from b } )
        ? & < i n == ( slice_byte spec_v i ) 44 { = i + i 1 } {
            ? < i n { = ok F = i n } {}
        }
    }
    ? == ( vec_len [CutRange] all ) 0 { = ok F } {}
    ( sort_by [CutRange] all \ CutRange x CutRange y → i { ^ - . x lo . y lo } )
    : ( Vec CutRange ) ranges ( vec_new [CutRange] )
    : i na ( vec_len [CutRange] all )
    : ~ i k 0
    ~ < k na {
        : CutRange r ( vec_at [CutRange] all k )
        : i last - ( vec_len [CutRange] ranges ) 1
        ? & >= last 0 <= . r lo + . ( vec_at [CutRange] ranges ? < last 0 0 last ) hi 1 {
            : CutRange l ( vec_at [CutRange] ranges last )
            ? > . r hi . l hi { : b _s ( vec_set [CutRange] ranges last @ CutRange { . l lo . r hi } ) } {}
        } { ( vec_push [CutRange] ranges r ) }
        = k + k 1
    }
    ^ @ CutList { ranges ok }
}

// Is `k` in the list? `at_` is the range the walk has come to: `k` only grows
// from one question to the next.
@ __cut_has CutList c i k inout i at_ → b {
    : i n ( vec_len [CutRange] . c ranges )
    ~ & < at_ n < . ( vec_at [CutRange] . c ranges at_ ) hi k { = at_ + at_ 1 }
    ^ & < at_ n >= k . ( vec_at [CutRange] . c ranges at_ ) lo
}

@ ap_cut ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `b:c:f:d:sn` `bytes=b,characters=c,fields=f,delimiter=d,only-delimited=s` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : ~ i mode 0  // 0 none, 1 bytes/chars, 2 fields
        : ~ s spec ``
        ? | ( bx_has o `b` ) ( bx_has o `c` ) {
            = mode 1
            = spec ? ( bx_has o `b` ) ( bx_val o `b` ) ( bx_val o `c` )
        } {}
        ? ( bx_has o `f` ) {
            = mode 2
            = spec ( bx_val o `f` )
        } {}
        ? == mode 0 {
            ( bx_err `you must specify a list of bytes, characters, or fields` )
            = rc 1
        } {
            : CutList list ( __cut_parse spec )
            ? ! . list ok {
                ( bx_err_at spec `invalid list` )
                = rc 1
            } {
                : i delim ? ( bx_has o `d` ) ( nurl_str_get ( bx_val o `d` ) 0 ) 9
                : b only ( bx_has o `s` )
                : ( Vec String ) ins ( vec_new [String] )
                ( bx_inputs o ins )
                : i ni ( vec_len [String] ins )
                : ~ i k 0
                ~ < k ni {
                    ?? ( bx_reader ( bx_at ins k ) ) {
                        F _ → { = rc 1 }
                        T br → {
                            : String line ( string_new )
                            : String out ( string_new )
                            : ~ b more T
                            ~ more {
                                ? ( bx_line br line ) {
                                    : i ln ( string_len line )
                                    ? == mode 1 {
                                        : i nr ( vec_len [CutRange] . list ranges )
                                        : ~ i j 0
                                        ~ < j nr {
                                            : CutRange r ( vec_at [CutRange] . list ranges j )
                                            : i to ? < . r hi ln . r hi ln
                                            ? > . r lo ln { = j nr } {
                                                ( string_push_window out ( string_bytes line ) - . r lo 1 + - to . r lo 1 )
                                                = j + j 1
                                            }
                                        }
                                        ( string_push_char out 10 )
                                    } {
                                        : ~ i mark 0
                                        ~ & < mark ln != ( string_get line mark ) delim { = mark + mark 1 }
                                        : b has_delim < mark ln
                                        ? & only ! has_delim {} {
                                            ? ! has_delim {
                                                ( string_push_window out ( string_bytes line ) 0 ln )
                                                ( string_push_char out 10 )
                                            } {
                                                : ~ i range 0
                                                : ~ i field 1
                                                : ~ i from 0
                                                : ~ b first T
                                                // (Nothing is wanted past the last range.)
                                                : i last . ( vec_at [CutRange] . list ranges - ( vec_len [CutRange] . list ranges ) 1 ) hi
                                                : ~ i j mark
                                                ~ <= j ln {
                                                    ? | == j ln == ( string_get line j ) delim {
                                                        ? ( __cut_has list field range ) {
                                                            ? first { = first F } { ( string_push_char out delim ) }
                                                            ( string_push_window out ( string_bytes line ) from - j from )
                                                        } {}
                                                        = field + field 1
                                                        = from + j 1
                                                        ? > field last { = j ln } {}
                                                    } {}
                                                    = j + j 1
                                                }
                                                ( string_push_char out 10 )
                                            }
                                        }
                                    }
                                    ( bx_spill out )
                                } { = more F }
                            }
                            ( bx_write out )
                            ( bufreader_close br )
                        }
                    }
                    = k + k 1
                }
            }
        }
    }
    ^ rc
}

// ── tr ────────────────────────────────────────────────────────────

// Expand `a-z`, `[:alpha:]`, `\n` and friends into a byte list.
@ __tr_expand s spec ( Vec u ) out → v {
    : ( Slice u ) spec_v ( slice_of_str spec )
    : i n ( nurl_str_len spec )
    : ~ i i 0
    ~ < i n {
        : ~ i c ( slice_byte spec_v i )
        ? & & == c 91 < + i 1 n == ( slice_byte spec_v + i 1 ) 58 {
            : ~ i e + i 2
            ~ & < e n != ( slice_byte spec_v e ) 58 { = e + e 1 }
            : s name ( nurl_str_slice spec + i 2 - e + i 2 )
            : ~ i b 0
            ~ < b 256 {
                : ~ b hit F
                ? ( bx_streq name `alpha` ) { = hit | & >= b 65 <= b 90 & >= b 97 <= b 122 } {}
                ? ( bx_streq name `digit` ) { = hit & >= b 48 <= b 57 } {}
                ? ( bx_streq name `alnum` ) { = hit | | & >= b 65 <= b 90 & >= b 97 <= b 122 & >= b 48 <= b 57 } {}
                ? ( bx_streq name `upper` ) { = hit & >= b 65 <= b 90 } {}
                ? ( bx_streq name `lower` ) { = hit & >= b 97 <= b 122 } {}
                ? ( bx_streq name `space` ) { = hit | == b 32 & >= b 9 <= b 13 } {}
                ? ( bx_streq name `blank` ) { = hit | == b 32 == b 9 } {}
                ? ( bx_streq name `punct` ) {
                    = hit & > b 32 & < b 127 ! | | & >= b 65 <= b 90 & >= b 97 <= b 122 & >= b 48 <= b 57
                } {}
                ? ( bx_streq name `print` ) { = hit & >= b 32 < b 127 } {}
                ? ( bx_streq name `graph` ) { = hit & > b 32 < b 127 } {}
                ? ( bx_streq name `cntrl` ) { = hit | < b 32 == b 127 } {}
                ? ( bx_streq name `xdigit` ) { = hit ( bx_is_hex b ) } {}
                ? hit { ( vec_push [u] out # u b ) } {}
                = b + b 1
            }
            = i ? < e n + e 2 n
        } {
            ? & == c 92 < + i 1 n {
                : i e ( slice_byte spec_v + i 1 )
                = i + i 2
                ? == e 110 { = c 10 } {
                    ? == e 116 { = c 9 } {
                        ? == e 114 { = c 13 } {
                            ? == e 92 { = c 92 } {
                                ? & >= e 48 <= e 55 {
                                    : ~ i val - e 48
                                    : ~ i got 1
                                    ~ & < got 3 & < i n & >= ( slice_byte spec_v i ) 48 <= ( slice_byte spec_v i ) 55 {
                                        = val + * val 8 - ( slice_byte spec_v i ) 48
                                        = i + i 1
                                        = got + got 1
                                    }
                                    = c & val 255
                                } { = c e } } } } }
            } { = i + i 1 }
            // A range `a-z`, but only when a real `-` sits between two
            // characters — a trailing `-` is a literal dash.
            ? & & < + i 1 ( nurl_str_len spec ) == ( slice_byte spec_v i ) 45 < + i 1 n {
                : i hi ( slice_byte spec_v + i 1 )
                : ~ i b c
                ~ <= b hi {
                    ( vec_push [u] out # u b )
                    = b + b 1
                }
                = i + i 2
            } {
                ( vec_push [u] out # u c )
            }
        }
    }
}

@ ap_tr ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `dsc` `delete=d,squeeze-repeats=s,complement=c` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        : b del ( bx_has o `d` )
        : b squeeze ( bx_has o `s` )
        : b comp ( bx_has o `c` )
        ? == nops 0 {
            ( bx_err `missing operand` )
            = rc 1
        } {
            : ( Vec u ) set1 ( vec_new [u] )
            : ( Vec u ) set2 ( vec_new [u] )
            ( __tr_expand ( bx_operand o 0 ) set1 )
            ? > nops 1 { ( __tr_expand ( bx_operand o 1 ) set2 ) } {}
            // A 256-entry table beats a search per byte, and makes -c a
            // single inversion pass instead of a special case everywhere.
            : ( Vec u ) inset_tab ( vec_zeroed [u] 256 )
            : ( Slice u ) inset ( slice_from_vec [u] inset_tab )
            : ~ i j 0
            ~ < j ( vec_len [u] set1 ) {
                ?? ( vec_get [u] set1 j ) {
                    T b → { ( slice_put [u] inset # i b # u 1 ) }
                    F _ → {}
                }
                = j + j 1
            }
            ? comp {
                : ~ i b 0
                ~ < b 256 {
                    ( slice_put [u] inset b # u ? == 0 # i ( slice_at [u] inset b ) 1 0 )
                    = b + b 1
                }
            } {}
            // Translation target per byte: the matching member of SET2,
            // with the last one repeated once SET2 runs out.
            : ( Vec u ) xlat_tab ( vec_zeroed [u] 256 )
            : ( Slice u ) xlat ( slice_from_vec [u] xlat_tab )
            : ~ i b2 0
            ~ < b2 256 { ( slice_put [u] xlat b2 # u b2 ) = b2 + b2 1 }
            ? & ! del > ( vec_len [u] set2 ) 0 {
                : i n2 ( vec_len [u] set2 )
                : ~ i idx 0
                : ~ i b 0
                ~ < b 256 {
                    ? != 0 # i ( slice_at [u] inset b ) {
                        : i pick ? < idx n2 idx - n2 1
                        ?? ( vec_get [u] set2 pick ) {
                            T t → { ( slice_put [u] xlat b t ) }
                            F _ → {}
                        }
                        = idx + idx 1
                    } {}
                    = b + b 1
                }
            } {}
            : String out ( string_new )
            : ~ i last -1
            : ~ b more T
            ~ more {
                : ( Vec u ) chunk ( read_n_bytes 65536 )
                : i cn ( vec_len [u] chunk )
                ? == cn 0 { = more F } {
                    : ( Slice u ) p ( slice_from_vec [u] chunk )
                    : ~ i q 0
                    ~ < q cn {
                        : i c & 255 # i ( slice_at [u] p q )
                        : b inset_hit != 0 # i ( slice_at [u] inset c )
                        ? & del inset_hit {} {
                            : i outc ? del c & 255 # i ( slice_at [u] xlat c )
                            : ~ b emit T
                            ? squeeze {
                                // -s collapses a run only when the byte
                                // was in the set that produced it.
                                : b member ? del != 0 # i ( slice_at [u] inset outc ) inset_hit
                                ? & member == outc last { = emit F } {}
                            } {}
                            ? emit { ( string_push_char out outc ) } {}
                            = last outc
                        }
                        = q + q 1
                    }
                    ( bx_spill out )
                }
            }
            ( bx_write out )
        }
    }
    ^ rc
}

// ── sort ──────────────────────────────────────────────────────────

: ~ i g_sort_flags 0
: ~ i g_sort_key 0
: ~ i g_sort_key_end 0
: ~ i g_sort_delim -1

: i SORT_REVERSE 1
: i SORT_NUMERIC 2
: i SORT_FOLD 4
: i SORT_BLANKS 8

// The comparison field of `line`, as [from, to).
@ __sort_field String line inout i from inout i to → v {
    = from 0
    = to ( string_len line )
    ? == g_sort_key 0 {
        ? != 0 & g_sort_flags SORT_BLANKS {
            ~ & < from to ( bx_is_blank ( string_get line from ) ) { = from + from 1 }
        } {}
        ^
    } {}
    : i n ( string_len line )
    : ~ i field 1
    : ~ i start 0
    : ~ i i 0
    : ~ i want_start -1
    : ~ i want_end -1
    ~ <= i n {
        : b at_sep ? == i n T ? >= g_sort_delim 0 == ( string_get line i ) g_sort_delim
        & ( bx_is_blank ( string_get line i ) ) ! ( bx_is_blank ( string_get line - i 1 ) )
        ? at_sep {
            ? == field g_sort_key { = want_start start } {}
            ? == field g_sort_key_end { = want_end i } {}
            = field + field 1
            = start ? >= g_sort_delim 0 + i 1 i
        } {}
        = i + i 1
    }
    ? >= want_start 0 {
        = from want_start
        = to ? >= want_end 0 want_end n
    } {}
    ? != 0 & g_sort_flags SORT_BLANKS {
        ~ & < from to ( bx_is_blank ( string_get line from ) ) { = from + from 1 }
    } {}
}

@ __sort_numeric String line i from i to → f {
    : ~ i i from
    ~ & < i to ( bx_is_blank ( string_get line i ) ) { = i + i 1 }
    : String piece ( string_new )
    ~ < i to {
        : i c ( string_get line i )
        ? | | ( bx_is_digit c ) | == c 45 == c 43 | == c 46 == c 101 {
            ( string_push_char piece c )
            = i + i 1
        } { = i to }
    }
    : f v ( nurl_str_to_float ( string_data piece ) )
    ^ v
}

@ __sort_upper i c → i { ^ ? & >= c 97 <= c 122 - c 32 c }

// A line and what it is compared by, found out once and not at each
// comparison: where its key stands, and its number under -n.
: SortLine {
    String line
    i from
    i to
    f num
}

@ __sort_line sink String line → SortLine {
    : ~ i from 0
    : ~ i to 0
    ( __sort_field line from to )
    : f num ? != 0 & g_sort_flags SORT_NUMERIC ( __sort_numeric line from to ) 0.0
    ^ @ SortLine { line from to num }
}

@ __sort_cmp SortLine x SortLine y → i {
    : String a . x line
    : String b . y line
    : i af . x from
    : i at . x to
    : i bf . y from
    : i bt . y to
    : ~ i r 0
    ? != 0 & g_sort_flags SORT_NUMERIC { = r ( cmp_float . x num . y num ) } {
        ? == 0 & g_sort_flags SORT_FOLD {
            = r ( slice_bytes_cmp ( slice_window [u] ( string_bytes a ) af ? > at af - at af 0 ) ( slice_window [u] ( string_bytes b ) bf ? > bt bf - bt bf 0 ) )
        } {
            : ~ i i af
            : ~ i j bf
            ~ & & == r 0 < i at < j bt {
                = r ( cmp_int ( __sort_upper ( string_get a i ) ) ( __sort_upper ( string_get b j ) ) )
                = i + i 1
                = j + j 1
            }
            ? == r 0 { = r ( cmp_int - at i - bt j ) } {}
        }
    }
    // A tie on the key falls back to the whole line, which is what makes
    // `sort -k2` deterministic instead of merely grouped.
    ? & == r 0 != g_sort_key 0 { = r ( cmp_string a b ) } {}
    ^ ? != 0 & g_sort_flags SORT_REVERSE - 0 r r
}

@ ap_sort ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `rnufbck:t:sz` `reverse=r,numeric-sort=n,unique=u,ignore-case=f,ignore-leading-blanks=b,check=c,key=k,field-separator=t,stable=s` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        = g_sort_flags 0
        ? ( bx_has o `r` ) { = g_sort_flags | g_sort_flags SORT_REVERSE } {}
        ? ( bx_has o `n` ) { = g_sort_flags | g_sort_flags SORT_NUMERIC } {}
        ? ( bx_has o `f` ) { = g_sort_flags | g_sort_flags SORT_FOLD } {}
        ? ( bx_has o `b` ) { = g_sort_flags | g_sort_flags SORT_BLANKS } {}
        = g_sort_key 0
        = g_sort_key_end 0
        = g_sort_delim ? ( bx_has o `t` ) ( nurl_str_get ( bx_val o `t` ) 0 ) -1
        ? ( bx_has o `k` ) {
            : s spec ( bx_val o `k` )
            : i comma ( nurl_str_find spec `,` )
            = g_sort_key ( nurl_str_to_int ? > comma -1 ( nurl_str_slice spec 0 comma ) spec )
            = g_sort_key_end ? > comma -1 ( nurl_str_to_int ( nurl_str_slice spec + comma 1 - ( nurl_str_len spec ) + comma 1 ) ) 0
        } {}
        : ( Vec String ) ins ( vec_new [String] )
        ( bx_inputs o ins )
        : ( Vec String ) texts ( vec_new [String] )
        : i ni ( vec_len [String] ins )
        : ~ i k 0
        ~ < k ni {
            ? ( bx_read_lines ( bx_at ins k ) texts ) {} { = rc 1 }
            = k + k 1
        }
        : ( Vec SortLine ) lines ( vec_with_cap [SortLine] ( vec_len [String] texts ) )
        ( vec_reverse [String] texts )
        : ~ b more T
        ~ more {
            ?? ( vec_pop [String] texts ) {
                T t → { ( vec_push [SortLine] lines ( __sort_line t ) ) }
                F _ → { = more F }
            }
        }
        ? ( bx_has o `c` ) {
            : i n ( vec_len [SortLine] lines )
            : ~ i j 1
            ~ < j n {
                : ~ i bad -1
                ?? ( vec_get [SortLine] lines - j 1 ) {
                    T a → {
                        ?? ( vec_get [SortLine] lines j ) {
                            T b → { ? > ( __sort_cmp a b ) 0 { = bad j } {} }
                            F _ → {}
                        }
                    }
                    F _ → {}
                }
                ? >= bad 0 {
                    ( bx_err `disorder` )
                    = rc 1
                    = j n
                } { = j + j 1 }
            }
        } {
            ( sort_by [SortLine] lines \ SortLine a SortLine b → i { ^ ( __sort_cmp a b ) } )
            : String out ( string_new )
            : i n ( vec_len [SortLine] lines )
            : ~ i j 0
            : ~ i prev -1
            ~ < j n {
                ?? ( vec_get [SortLine] lines j ) {
                    T l → {
                        : ~ b emit T
                        ? & ( bx_has o `u` ) > j 0 {
                            ?? ( vec_get [SortLine] lines - j 1 ) {
                                T p → { ? == ( __sort_cmp p l ) 0 { = emit F } {} }
                                F _ → {}
                            }
                        } {}
                        ? emit {
                            ( string_append out . l line )
                            ( string_push_char out ? ( bx_has o `z` ) 0 10 )
                        } {}
                    }
                    F _ → {}
                }
                ( bx_spill out )
                = j + j 1
            }
            ( bx_write out )
        }
    }
    ^ rc
}

// ── uniq ──────────────────────────────────────────────────────────

@ __uniq_key String line i skip_fields i skip_chars b fold String out → v {
    ( string_clear out )
    : i n ( string_len line )
    : ~ i i 0
    : ~ i f 0
    ~ < f skip_fields {
        ~ & < i n ( bx_is_blank ( string_get line i ) ) { = i + i 1 }
        ~ & < i n ! ( bx_is_blank ( string_get line i ) ) { = i + i 1 }
        = f + f 1
    }
    : ~ i c 0
    ~ & < c skip_chars < i n { = i + i 1 = c + c 1 }
    ? ! fold {
        ( string_push_window out ( string_bytes line ) i - n i )
        ^
    } {}
    ~ < i n {
        : ~ i ch ( string_get line i )
        ? & >= ch 65 <= ch 90 { = ch + ch 32 } {}
        ( string_push_char out ch )
        = i + i 1
    }
}

@ ap_uniq ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `cduif:s:w:` `count=c,repeated=d,unique=u,ignore-case=i,skip-fields=f,skip-chars=s,check-chars=w` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i skip_fields ? ( bx_has o `f` ) ( nurl_str_to_int ( bx_val o `f` ) ) 0
        : i skip_chars ? ( bx_has o `s` ) ( nurl_str_to_int ( bx_val o `s` ) ) 0
        : i check ? ( bx_has o `w` ) ( nurl_str_to_int ( bx_val o `w` ) ) -1
        : b fold ( bx_has o `i` )
        : b want_dup ( bx_has o `d` )
        : b want_uniq ( bx_has o `u` )
        : b count ( bx_has o `c` )
        : s input ? > ( bx_operand_count o ) 0 ( bx_operand o 0 ) `-`
        ?? ( bx_reader input ) {
            F _ → { = rc 1 }
            T br → {
                : String line ( string_new )
                : String key ( string_new )
                : String prev ( string_new )
                : String prevkey ( string_new )
                : String out ( string_new )
                : ~ i run 0
                : ~ b have F
                : ~ b more T
                ~ more {
                    ? ( bx_line br line ) {
                        ( __uniq_key line skip_fields skip_chars fold key )
                        ? & >= check 0 > ( string_len key ) check {
                            : String cut ( string_substr key 0 check )
                            ( string_clear key )
                            ( string_append key cut )
                        } {}
                        : b same & have ( string_eq key prevkey )
                        ? same { = run + run 1 } {
                            ? have { ( __uniq_emit out prev run count want_dup want_uniq ) } {}
                            ( bx_spill out )
                            ( string_clear prev )
                            ( string_append prev line )
                            ( string_clear prevkey )
                            ( string_append prevkey key )
                            = run 1
                            = have T
                        }
                    } { = more F }
                }
                ? have { ( __uniq_emit out prev run count want_dup want_uniq ) } {}
                ( bx_write out )
                ( bufreader_close br )
            }
        }
    }
    ^ rc
}

@ __uniq_emit String out String line i run b count b want_dup b want_uniq → v {
    ? & want_dup < run 2 { ^ } {}
    ? & want_uniq > run 1 { ^ } {}
    ? count {
        ( bx_push_int out run 7 32 )
        ( string_push_char out 32 )
    } {}
    ( string_append out line )
    ( string_push_char out 10 )
}

// ── tee ───────────────────────────────────────────────────────────

@ ap_tee ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `ai` `append=a,ignore-interrupts=i` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        : ( Vec File ) outs ( vec_new [File] )
        : ~ i i 0
        ~ < i nops {
            : s p ( bx_operand o i )
            : !File IoErr r ? ( bx_has o `a` ) ( file_append p ) ( file_create p )
            ?? r {
                T f → { ( vec_push [File] outs f ) }
                F e → {
                    ( bx_err_at p ( bx_ioerr e ) )
                    = rc 1
                }
            }
            = i + i 1
        }
        : ~ b more T
        ~ more {
            : ( Vec u ) chunk ( read_n_bytes 65536 )
            ? == ( vec_len [u] chunk ) 0 { = more F } {
                ( bx_write_bytes chunk )
                : i no ( vec_len [File] outs )
                : ~ i k 0
                ~ < k no {
                    ?? ( vec_get [File] outs k ) {
                        T f → {
                            ?? ( file_write_chunk f chunk ) { T _ → {} F _ → { = rc 1 } }
                        }
                        F _ → {}
                    }
                    = k + k 1
                }
            }
        }
        : i no ( vec_len [File] outs )
        : ~ i k 0
        ~ < k no {
            ?? ( vec_get [File] outs k ) {
                T f → {
                    ?? ( file_close f ) { T _ → {} F _ → { = rc 1 } }
                }
                F _ → {}
            }
            = k + k 1
        }
    }
    ^ rc
}
