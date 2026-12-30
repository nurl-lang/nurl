// nurlbox/textmisc.nu — the smaller text utilities.
//
// comm / paste / fold / expand / unexpand / shuf / dos2unix / unix2dos
// / factor / sum.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bufio.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/rng.nu`
$ `bx.nu`
$ `filter.nu`
$ `stdlib/core/slice.nu`

// ── comm ──────────────────────────────────────────────────────────

// One of the two inputs: its line, whether there is one, and the one before.
: CommSide {
    BufReader br
    String line
    String before
    b have
    s name
    b warned
}

@ __comm_side s path s name → ?CommSide {
    ?? ( bx_reader path ) {
        T br → { ^ @ ?CommSide { T @ CommSide { br ( string_new ) ( string_new ) F name F } } }
        F _ → { ^ @ ?CommSide { F # CommSide 0 } }
    }
}

// Go to the next line. comm's merge is only correct on sorted input, so it says
// so (once, and in its exit status) instead of quietly producing nonsense.
@ __comm_next inout CommSide c b first → v {
    ( string_clear . c before )
    ( string_append . c before . c line )
    = . c have ( bx_line . c br . c line )
    ? & & & . c have ! first ! . c warned < ( nurl_str_cmp ( string_data . c line ) ( string_data . c before ) ) 0 {
        ( bx_err ( nurl_str_cat . c name ` is not in sorted order` ) )
        = . c warned T
    } {}
}

@ ap_comm ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `123` `` )
    ? ! ( bx_ok o ) { ^ 1 } {}
    ? != ( bx_operand_count o ) 2 {
        ( bx_err `usage: comm [-123] FILE1 FILE2` )
        ^ 1
    } {}
    : b hide1 ( bx_has o `1` )
    : b hide2 ( bx_has o `2` )
    : b hide3 ( bx_has o `3` )
    : ?CommSide side1 ( __comm_side ( bx_operand o 0 ) `file 1` )
    : ?CommSide side2 ( __comm_side ( bx_operand o 1 ) `file 2` )
    : ~ CommSide x ?? side1 { T c → c F _ → { ^ 1 } }
    : ~ CommSide y ?? side2 { T c → c F _ → { ^ 1 } }
    ( __comm_next x T )
    ( __comm_next y T )
    : String out ( string_new )
    // Both inputs are assumed sorted; the merge is the whole algorithm, and it
    // is why comm is O(n) where `sort | uniq` over the pair is not.
    ~ | . x have . y have {
        : i cmp ? ! . x have 1 ? ! . y have -1 ( nurl_str_cmp ( string_data . x line ) ( string_data . y line ) )
        ? < cmp 0 {
            ? ! hide1 {
                ( string_append out . x line )
                ( string_push_char out 10 )
            } {}
        } {
            ? > cmp 0 {
                ? ! hide2 {
                    ? ! hide1 { ( string_push_char out 9 ) } {}
                    ( string_append out . y line )
                    ( string_push_char out 10 )
                } {}
            } {
                ? ! hide3 {
                    ? ! hide1 { ( string_push_char out 9 ) } {}
                    ? ! hide2 { ( string_push_char out 9 ) } {}
                    ( string_append out . x line )
                    ( string_push_char out 10 )
                } {}
            }
        }
        ? <= cmp 0 { ( __comm_next x F ) } {}
        ? >= cmp 0 { ( __comm_next y F ) } {}
        ( bx_spill out )
    }
    ( bx_write out )
    ^ ? | . x warned . y warned 1 0
}

// ── paste ─────────────────────────────────────────────────────────

@ __paste_delim s list i idx → i {
    : i n ( nurl_str_len list )
    ? == n 0 { ^ -1 } {}
    : i c ( nurl_str_get list ( __i_wrap idx n ) )
    ? == c 92 { ^ 9 } {}
    ^ c
}

@ __i_wrap i v i n → i { ^ - v * n / v n }

@ ap_paste ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `d:s` `delimiters=d,serial=s` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : s delims ? ( bx_has o `d` ) ( bx_val o `d` ) `\t`
        : ( Vec String ) ins ( vec_new [String] )
        ( bx_inputs o ins )
        : i ni ( vec_len [String] ins )
        : String out ( string_new )
        ? ( bx_has o `s` ) {
            // -s puts each FILE on one line instead of merging columns.
            : ~ i k 0
            ~ < k ni {
                ?? ( bx_reader ( bx_at ins k ) ) {
                    T br → {
                        : String line ( string_new )
                        : ~ i j 0
                        ~ ( bx_line br line ) {
                            ? > j 0 { ( string_push_char out ( __paste_delim delims - j 1 ) ) } {}
                            ( string_append out line )
                            ( bx_spill out )
                            = j + j 1
                        }
                        ( string_push_char out 10 )
                    }
                    F _ → { = rc 1 }
                }
                = k + k 1
            }
        } {
            // Column form: one line taken from each file per output
            // line, until every file is drained.
            : ( Vec BufReader ) rs ( vec_new [BufReader] )
            : ( Vec i ) alive ( vec_new [i] )
            : ~ i k 0
            ~ < k ni {
                ?? ( bx_reader ( bx_at ins k ) ) {
                    T br → {
                        ( vec_push [BufReader] rs br )
                        ( vec_push [i] alive 1 )
                    }
                    F _ → {
                        ( vec_push [BufReader] rs ( bufreader_stdin ) )
                        ( vec_push [i] alive 0 )
                        = rc 1
                    }
                }
                = k + k 1
            }
            : String line ( string_new )
            : String row ( string_new )
            : ~ b more T
            ~ more {
                // The row is assembled aside and only committed once
                // some file actually yielded a line — otherwise the
                // round that discovers end-of-input emits a line of
                // bare delimiters.
                ( string_clear row )
                : ~ b any F
                : ~ i j 0
                ~ < j ni {
                    ? > j 0 { ( string_push_char row ( __paste_delim delims - j 1 ) ) } {}
                    : ~ i live 0
                    ?? ( vec_get [i] alive j ) { T x → { = live x } F _ → {} }
                    ? != live 0 {
                        ?? ( vec_get [BufReader] rs j ) {
                            T br → {
                                ? ( bx_line br line ) {
                                    ( string_append row line )
                                    = any T
                                } { : b _s ( vec_set [i] alive j 0 ) }
                            }
                            F _ → {}
                        }
                    } {}
                    = j + j 1
                }
                ? any {
                    ( string_append out row )
                    ( string_push_char out 10 )
                } { = more F }
                ( bx_spill out )
            }
            : ~ i q 0
            ~ < q ni {
                ?? ( vec_get [BufReader] rs q ) {
                    T br → { ( bufreader_close br ) }
                    F _ → {}
                }
                = q + q 1
            }
        }
        ( bx_write out )
    }
    ^ rc
}

// ── fold ──────────────────────────────────────────────────────────

@ ap_fold ( Vec String ) argv → i {
    // `fold -20` is the historical spelling.
    : ( Vec String ) av ( vec_new [String] )
    : i argn ( vec_len [String] argv )
    : ~ i ai 0
    ~ < ai argn {
        : s tok ( bx_at argv ai )
        : i tl ( nurl_str_len tok )
        ? & & > ai 0 > tl 1 & == ( nurl_str_get tok 0 ) 45 ( bx_is_digit ( nurl_str_get tok 1 ) ) {
            ( vec_push [String] av ( string_from `-w` ) )
            ( vec_push [String] av ( string_from ( nurl_str_slice tok 1 - tl 1 ) ) )
        } { ( vec_push [String] av ( string_from tok ) ) }
        = ai + ai 1
    }
    : BxOpts o ( bx_getopt av 1 `w:bs` `width=w,bytes=b,spaces=s` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i width ? ( bx_has o `w` ) ( nurl_str_to_int ( bx_val o `w` ) ) 80
        : b at_spaces ( bx_has o `s` )
        ? <= width 0 {
            ( bx_err `width must be positive` )
            = rc 1
        } {
            : ( Vec String ) ins ( vec_new [String] )
            ( bx_inputs o ins )
            : i ni ( vec_len [String] ins )
            : ~ b ok T
            : ~ Folder f @ Folder { width at_spaces ( bx_has o `b` ) ( string_new ) ( string_new ) 0 }
            : ~ i k 0
            ~ < k ni {
                : ~ BxSource src ( bx_source ( bx_at ins k ) )
                : ~ ( Vec u ) piece ( bx_next src BX_PIECE ok )
                ~ > ( vec_len [u] piece ) 0 {
                    ( __fold_piece f ( slice_from_vec [u] piece ) )
                    ( bx_spill . f out )
                    = piece ( bx_next src BX_PIECE ok )
                }
                // (Each input's first line begins at the first column.)
                ( string_append . f out . f line )
                ( string_clear . f line )
                = . f col 0
                = k + k 1
            }
            ( bx_write . f out )
            ? ! ok { = rc 1 } {}
        }
    }
    ^ rc
}

: Folder {
    i width
    b at_spaces  // break after a blank where there is one
    b bytes  // a column is a byte, whatever it is
    String out
    String line  // what will be on the line being filled…
    i col  // …and the column it has come to
}

// The column after `c`: a tab goes on to the next multiple of eight, a CR back
// to the first, a backspace back one.
inline @ __fold_col b bytes i col i c → i {
    ? | bytes > c 13 { ^ + col 1 } {}
    ? == c 9 { ^ * 8 + / col 8 1 } {}
    ? == c 13 { ^ 0 } {}
    ? == c 8 { ^ ? > col 0 - col 1 0 } {}
    ^ + col 1
}

@ __fold_piece inout Folder f ( Slice u ) t → v {
    : i n ( slice_len [u] t )
    : i width . f width
    : b bytes . f bytes
    : ~ i col . f col
    // Where every byte takes one column, all that fit on the line are taken at
    // once: `end` is the next newline.
    : b plain | bytes == 0 + + ( slice_count_byte t 9 ) ( slice_count_byte t 13 ) ( slice_count_byte t 8 )
    : ~ i end -1
    // What is on the line being filled: `f.line`, and `t` from here to `k`.
    : ~ i from 0
    : ~ i k 0
    ~ < k n {
        ? plain {
            ? > k end { = end ( __next_newline t k ) } {}
            : i fit ? < - end k - width col - end k - width col
            ? > fit 0 {
                = k + k fit
                = col + col fit
                ? >= k n { break } {}
            } {}
        } {}
        : i c # i ( slice_at [u] t k )
        ? == c 10 {
            ( __fold_line f t from - k from )
            = from + k 1
            = col 0
        } {
            : ~ i next ( __fold_col bytes col c )
            ~ & > next width > + ( string_len . f line ) - k from 0 {
                ? . f at_spaces {
                    ( string_push_window . f line t from - k from )
                    = col ( __fold_break f )
                } {
                    ( __fold_line f t from - k from )
                    = col 0
                }
                = from k
                = next ( __fold_col bytes col c )
            }
            // (A tab wider than the line has one of its own.)
            = col next
        }
        = k + k 1
    }
    ( string_push_window . f line t from - n from )
    = . f col col
}

// The next newline of `t` from `from` on, or its end.
@ __next_newline ( Slice u ) t i from → i {
    : i at ( slice_find_bytes t from ( slice_of_str `\n` ) )
    ^ ? < at 0 ( slice_len [u] t ) at
}

// The line being filled is whole with these `n` bytes of `t`.
@ __fold_line inout Folder f ( Slice u ) t i from i n → v {
    ( string_append . f out . f line )
    ( string_clear . f line )
    ( string_push_window . f out t from n )
    ( string_push_char . f out 10 )
}

// End the line being filled, all of it in `f.line`, after its last blank, or
// where it is if it has none. The column that what is left of it comes to.
@ __fold_break inout Folder f → i {
    : i n ( string_len . f line )
    : ~ i cut n
    ~ & > cut 0 ! ( bx_is_blank ( string_get . f line - cut 1 ) ) { = cut - cut 1 }
    ? == cut 0 { = cut n } {}
    ( string_push_window . f out ( string_bytes . f line ) 0 cut )
    ( string_push_char . f out 10 )
    : String rest ( string_substr . f line cut - n cut )
    ( string_clear . f line )
    ( string_append . f line rest )
    : ~ i col 0
    : ~ i k 0
    ~ < k ( string_len rest ) {
        = col ( __fold_col . f bytes col ( string_get rest k ) )
        = k + k 1
    }
    ^ col
}

// ── expand / unexpand ─────────────────────────────────────────────

// A tab-stop list: a single number means "every N columns", a list
// means "at these columns, then every 8".
@ __tab_next s spec i col → i {
    : ( Slice u ) spec_v ( slice_of_str spec )
    : i n ( nurl_str_len spec )
    ? == n 0 { ^ + col - 8 ( __i_wrap col 8 ) } {}
    : ~ i i 0
    : ~ i last 0
    : ~ i count 0
    ~ < i n {
        : ~ i v 0
        : ~ b any F
        ~ & < i n ( bx_is_digit ( slice_byte spec_v i ) ) {
            = v + * v 10 - ( slice_byte spec_v i ) 48
            = any T
            = i + i 1
        }
        ? any {
            = count + count 1
            ? > v col { ^ v } {}
            = last v
        } {}
        ~ & < i n ! ( bx_is_digit ( slice_byte spec_v i ) ) { = i + i 1 }
    }
    // Past the last stop: a single stop repeats, a list falls back to
    // one column at a time, which is what coreutils does.
    ? == count 1 { ^ + col - last ( __i_wrap col last ) } {}
    ^ + col 1
}

// Where expand and unexpand are in a line. The inputs are one text: a line that
// a file ends within goes on in the next.
: Tabber {
    s tabs
    b all  // the whole line, or only the blanks it begins with
    i col
    b on  // blanks still count
    i held  // unexpand: blanks not written yet…
    b lone  // …the first of them one alone before a tab stop
    b before  // the byte before was a blank, or there is none
}

@ __tabber s tabs b all → Tabber { ^ @ Tabber { tabs all 0 T 0 F T } }

@ __tab_newline inout Tabber t → v {
    = . t col 0
    = . t on T
    = . t before T
}

@ ap_expand ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `t:i` `tabs=t,initial=i` )
    ? ! ( bx_ok o ) { ^ 1 } {}
    : ~ Tabber t ( __tabber ? ( bx_has o `t` ) ( bx_val o `t` ) `8` ! ( bx_has o `i` ) )
    ^ ( __tab_filter o t T )
}

@ ap_unexpand ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `t:a` `tabs=t,all=a` )
    ? ! ( bx_ok o ) { ^ 1 } {}
    : ~ Tabber t ( __tabber ? ( bx_has o `t` ) ( bx_val o `t` ) `8` | ( bx_has o `a` ) ( bx_has o `t` ) )
    ^ ( __tab_filter o t F )
}

@ __tab_filter BxOpts o inout Tabber t b expand → i {
    : ( Vec String ) ins ( vec_new [String] )
    ( bx_inputs o ins )
    : ~ BxSource src ( bx_sources ins )
    : ~ b ok T
    : String out ( string_new )
    // (To expand every tab of a line, a space is a byte like others.)
    : b spaces ! & expand . t all
    : ~ ( Vec u ) piece ( bx_next src BX_PIECE ok )
    ~ > ( vec_len [u] piece ) 0 {
        : ( Slice u ) p ( slice_from_vec [u] piece )
        : i n ( slice_len [u] p )
        : ~ i k 0
        ~ < k n {
            // Bytes that are no blank, and no newline or backspace, only move
            // the column: as many as there are go out together.
            : i to ( __tab_run p k . t on spaces )
            ? > to k {
                ( __unexpand_held t out F )
                ( string_push_window out p k - to k )
                = . t col + . t col - to k
                = . t before F
                = . t on & . t on . t all
                = k to
            } {
                : i c # i ( slice_at [u] p k )
                ? expand { ( __expand_byte t out c ) } { ( __unexpand_byte t out c ) }
                = k + k 1
            }
        }
        ( bx_spill out )
        = piece ( bx_next src BX_PIECE ok )
    }
    ( __unexpand_held t out F )
    ( bx_write out )
    ^ ? ok 0 1
}

// Where the bytes of `p` from `from` on end that need no look of their own: at a
// newline and, while blanks count, at a tab, a backspace and (`spaces`) a space.
@ __tab_run ( Slice u ) p i from b on b spaces → i {
    : i n ( slice_len [u] p )
    : ~ i k from
    ~ < k n {
        : i c # i ( slice_at [u] p k )
        ? & <= c 32 | == c 10 & on | | == c 9 == c 8 & spaces == c 32 { ^ k } {}
        = k + k 1
    }
    ^ n
}

// The column after a byte that is no blank.
@ __tab_col i col i c → i { ^ ? == c 8 ? > col 0 - col 1 0 + col 1 }

@ __expand_byte inout Tabber t String out i c → v {
    ? & == c 9 . t on {
        : i stop ( __tab_next . t tabs . t col )
        ~ < . t col stop {
            ( string_push_char out 32 )
            = . t col + . t col 1
        }
        ^
    } {}
    ( string_push_char out c )
    ? == c 10 { ( __tab_newline t ) ^ } {}
    = . t col ( __tab_col . t col c )
    = . t on & . t on | . t all ( bx_is_blank c )
}

// Blanks that reach a tab stop become a tab, at the line's beginning or, with
// `all`, everywhere; but one blank alone before a stop stays what it is, unless
// more blanks follow it.
@ __unexpand_byte inout Tabber t String out i c → v {
    ? ! . t on {
        ( string_push_char out c )
        ? == c 10 { ( __tab_newline t ) } {}
        ^
    } {}
    : ~ i now c
    : b blank ( bx_is_blank c )
    ? blank {
        : i stop ( __tab_next . t tabs . t col )
        ? == c 9 { = . t col stop } {
            = . t col + . t col 1
            : b there == . t col stop
            ? ! & . t before there {
                ? there { = . t lone T } {}
                = . t held + . t held 1
                = . t before T
                ^
            } {}
            = now 9
        }
        = . t held ? . t lone 1 0
    } { = . t col ( __tab_col . t col c ) }
    ( __unexpand_held t out blank )
    ( string_push_char out now )
    ? == c 10 { ( __tab_newline t ) ^ } {}
    = . t before blank
    = . t on | . t all blank
}

// Write the blanks that no tab took: the one alone before a stop as a tab where
// blanks stand behind it.
@ __unexpand_held inout Tabber t String out b blank_next → v {
    : b tab & . t lone | > . t held 1 blank_next
    : ~ i k 0
    ~ < k . t held {
        ( string_push_char out ? & tab == k 0 9 32 )
        = k + k 1
    }
    = . t held 0
    = . t lone F
}

// ── shuf ──────────────────────────────────────────────────────────

@ ap_shuf ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `n:ei:zr` `head-count=n,echo=e,input-range=i,zero-terminated=z,repeat=r` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : ( Vec String ) items ( vec_new [String] )
        ? ( bx_has o `e` ) {
            : i n ( bx_operand_count o )
            : ~ i k 0
            ~ < k n {
                ( vec_push [String] items ( string_from ( bx_operand o k ) ) )
                = k + k 1
            }
        } {
            ? ( bx_has o `i` ) {
                : s spec ( bx_val o `i` )
                : i dash ( nurl_str_find spec `-` )
                ? < dash 0 {
                    ( bx_err_at spec `invalid input range` )
                    = rc 1
                } {
                    : i lo ( nurl_str_to_int ( nurl_str_slice spec 0 dash ) )
                    : i hi ( nurl_str_to_int ( nurl_str_slice spec + dash 1 - ( nurl_str_len spec ) + dash 1 ) )
                    : ~ i v lo
                    ~ <= v hi {
                        ( vec_push [String] items ( string_from ( nurl_str_int v ) ) )
                        = v + v 1
                    }
                }
            } {
                : s p ? > ( bx_operand_count o ) 0 ( bx_operand o 0 ) `-`
                ? ( bx_read_lines p items ) {} { = rc 1 }
            }
        }
        ? == rc 0 {
            : i n ( vec_len [String] items )
            // The clock is the seed: two runs in the same millisecond
            // would otherwise shuffle identically, which `shuf` exists
            // not to do.
            : Rng g ( rng_seed ^^ ( now_ms ) * ( monotonic_ns ) 2654435761 )
            // Fisher-Yates, back to front.
            : ~ i i - n 1
            ~ > i 0 {
                : i j ( rng_below g + i 1 )
                : b _s ( vec_swap [String] items i j )
                = i - i 1
            }
            : i take ? ( bx_has o `n` ) ( nurl_str_to_int ( bx_val o `n` ) ) n
            : String out ( string_new )
            : ~ i k 0
            ~ & < k n < k take {
                ( string_push_str out ( bx_at items k ) )
                ( string_push_char out ? ( bx_has o `z` ) 0 10 )
                = k + k 1
            }
            ( bx_write out )
        } {}
    }
    ^ rc
}

// ── dos2unix / unix2dos ───────────────────────────────────────────

// `piece` with its line endings changed, onto `out`. `held`: the piece before
// ended with a CR, which is a line ending's if a LF comes next, and data else.
@ __crlf_piece String out ( Slice u ) piece b to_dos inout b held → v {
    : i n ( slice_len [u] piece )
    : ~ i k 0
    ~ < k n {
        : i c # i ( slice_at [u] piece k )
        ? & held != c 10 { ( string_push_char out 13 ) } {}
        = held == c 13
        ? == c 10 {
            ? to_dos { ( string_push_char out 13 ) } {}
            ( string_push_char out 10 )
        } { ? ! held { ( string_push_char out c ) } {} }
        = k + k 1
    }
}

// Standard input to standard output, as it comes.
@ __crlf_filter b to_dos → i {
    : ~ BxSource src ( bx_source `-` )
    : ~ b ok T
    : ~ b held F
    : String out ( string_new )
    : ~ b more T
    ~ more {
        : ( Vec u ) piece ( bx_next src BX_PIECE ok )
        = more > ( vec_len [u] piece ) 0
        ( __crlf_piece out ( slice_from_vec [u] piece ) to_dos held )
        ( bx_spill out )
    }
    ? held { ( string_push_char out 13 ) } {}
    ( bx_write out )
    ^ ? ok 0 1
}

// A file in its place: all of it is read before any of it is written.
@ __crlf_file s path b to_dos → i {
    : ~ b ok T
    : ( Vec u ) data ( bx_slurp path ok )
    ? ! ok { ^ 1 } {}
    : String out ( string_with_cap ( vec_len [u] data ) )
    : ~ b held F
    ( __crlf_piece out ( slice_from_vec [u] data ) to_dos held )
    ? held { ( string_push_char out 13 ) } {}
    ?? ( write_file_bytes path ( slice_to_vec [u] ( string_bytes out ) ) ) {
        T _ → { ^ 0 }
        F e → {
            ( bx_err_at path ( bx_ioerr e ) )
            ^ 1
        }
    }
}

@ ap_dos2unix ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `ud` `` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        // -u forces unix endings, -d forces dos ones, whichever name
        // the binary was invoked under.
        : ~ b to_dos ( bx_streq ( string_data ( bx_name ) ) `unix2dos` )
        ? ( bx_has o `u` ) { = to_dos F } {}
        ? ( bx_has o `d` ) { = to_dos T } {}
        : i nops ( bx_operand_count o )
        ? == nops 0 {
            = rc ( __crlf_filter to_dos )
        } {
            : ~ i i 0
            ~ < i nops {
                : i one ( __crlf_file ( bx_operand o i ) to_dos )
                ? != one 0 { = rc 1 } {}
                = i + i 1
            }
        }
    }
    ^ rc
}

// ── factor ────────────────────────────────────────────────────────

@ __factor_one String out i n → v {
    ( string_push_int out n )
    ( string_push_char out 58 )
    : ~ i v n
    ? < v 2 {
        ( string_push_char out 10 )
        ^
    } {}
    ~ == 0 - v * 2 / v 2 {
        ( string_push_str out ` 2` )
        = v / v 2
    }
    : ~ i d 3
    // Trial division to sqrt(v): d*d > v is the stop, written as a
    // multiply so it never needs a square root.
    ~ <= * d d v {
        ~ == 0 - v * d / v d {
            ( string_push_char out 32 )
            ( string_push_int out d )
            = v / v d
        }
        = d + d 2
    }
    ? > v 1 {
        ( string_push_char out 32 )
        ( string_push_int out v )
    } {}
    ( string_push_char out 10 )
}

@ ap_factor ( Vec String ) argv → i {
    : i n ( vec_len [String] argv )
    : String out ( string_new )
    : ~ i rc 0
    ? <= n 1 {
        // No operands: numbers come from stdin, one per line.
        ?? ( bx_reader `-` ) {
            F _ → { = rc 1 }
            T br → {
                : String line ( string_new )
                : ~ b more T
                ~ more {
                    ? ( bx_line br line ) {
                        ? > ( string_len line ) 0 {
                            ( __factor_one out ( nurl_str_to_int ( string_data line ) ) )
                        } {}
                    } { = more F }
                }
                ( bufreader_close br )
            }
        }
    } {
        : ~ i i 1
        ~ < i n {
            ( __factor_one out ( nurl_str_to_int ( bx_at argv i ) ) )
            = i + i 1
        }
    }
    ( bx_write out )
    ^ rc
}

// ── sum ───────────────────────────────────────────────────────────

// Two historical checksums, neither of them a hash: the BSD one is a
// 16-bit rotate-and-add, the System V one a byte sum folded twice.
@ __sum_bsd i before ( Slice u ) p → i {
    : i n ( slice_len [u] p )
    : ~ i s before
    : ~ i i 0
    ~ < i n {
        = s | >> s 1 << & s 1 15
        = s & + s # i ( slice_at [u] p i ) 65535
        = i + i 1
    }
    ^ s
}

@ __sum_sysv i before ( Slice u ) p → i {
    : i n ( slice_len [u] p )
    : ~ i s before
    : ~ i i 0
    ~ < i n {
        = s + s # i ( slice_at [u] p i )
        = i + i 1
    }
    ^ s
}

@ ap_sum ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `rs` `` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : b sysv ( bx_has o `s` )
        : i nops ( bx_operand_count o )
        : ~ i i 0
        ~ < i ? > nops 0 nops 1 {
            : s p ? > nops 0 ( bx_operand o i ) `-`
            : ~ b ok T
            : ~ BxSource src ( bx_source p )
            : ~ i n 0
            : ~ i sum 0
            : ~ b more T
            ~ more {
                : ( Vec u ) piece ( bx_next src BX_PIECE ok )
                = more > ( vec_len [u] piece ) 0
                = n + n ( vec_len [u] piece )
                = sum ? sysv ( __sum_sysv sum ( slice_from_vec [u] piece ) ) ( __sum_bsd sum ( slice_from_vec [u] piece ) )
            }
            ? ok {
                : String out ( string_new )
                ? sysv {
                    : i folded + & sum 65535 >> & sum 4294967295 16
                    ( string_push_int out + & folded 65535 >> folded 16 )
                    ( string_push_char out 32 )
                    ( string_push_int out / + n 511 512 )
                } {
                    : s d ( nurl_str_int sum )
                    : ~ i pad - 5 ( nurl_str_len d )
                    ~ > pad 0 { ( string_push_char out 48 ) = pad - pad 1 }
                    ( string_push_str out d )
                    ( string_push_char out 32 )
                    : s blocks ( nurl_str_int / + n 1023 1024 )
                    : ~ i pad2 - 5 ( nurl_str_len blocks )
                    ~ > pad2 0 { ( string_push_char out 32 ) = pad2 - pad2 1 }
                    ( string_push_str out blocks )
                }
                ? > nops 0 {
                    ( string_push_char out 32 )
                    ( string_push_str out p )
                } {}
                ( string_push_char out 10 )
                ( bx_write out )
            } { = rc 1 }
            = i + i 1
        }
    }
    ^ rc
}
