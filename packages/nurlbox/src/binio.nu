// nurlbox/binio.nu — the byte-level tools.
//
// od / hexdump / xxd / cmp / dd / split / strings.
//
// These are the applets people reach for when something is not text
// after all, so every one of them is byte-exact: no line-ending
// rewriting, no NUL truncation, and the input is read as it comes
// (bx_next, bx_row), so none has to fit in memory or to end.

$ `stdlib/core/io.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/bytes.nu`
$ `bx.nu`

: s BX_HEX_LOWER `0123456789abcdef`
: s BX_HEX_UPPER `0123456789ABCDEF`

@ bx_push_hex String out i value i digits b upper → v {
    : ~ i sh * - digits 1 4
    ~ >= sh 0 {
        ( string_push_char out ( nurl_str_get ? upper BX_HEX_UPPER BX_HEX_LOWER & 15 >> value sh ) )
        = sh - sh 4
    }
}

@ bx_push_octal String out i value i digits → v {
    : ~ i sh * - digits 1 3
    ~ >= sh 0 {
        ( string_push_char out + 48 & 7 >> value sh )
        = sh - sh 3
    }
}

@ bx_push_right String out s text i width → v {
    : ~ i k - width ( nurl_str_len text )
    ~ > k 0 { ( string_push_char out 32 ) = k - k 1 }
    ( string_push_str out text )
}

// ── od ────────────────────────────────────────────────────────────

// Column width for `-t <kind><size>`, matching coreutils so two dumps
// of different files line up under each other.
@ __od_width i kind i size → i {
    ? == kind 120 { ^ * size 2 } {}
    ? == kind 111 { ^ ? == size 1 3 ? == size 2 6 ? == size 4 11 22 } {}
    ? == kind 117 { ^ ? == size 1 3 ? == size 2 5 ? == size 4 10 20 } {}
    ? == kind 100 { ^ ? == size 1 4 ? == size 2 6 ? == size 4 11 20 } {}
    ^ 3
}

// How many bytes a number of the type `kind` has where `text` stands for its size:
// digits, C's letters for its types, or nothing. -1: there is no such type here.
@ __od_size i kind s text → i {
    ? == ( nurl_str_len text ) 0 { ^ ? == kind 99 1 ? | | == kind 100 == kind 111 | == kind 117 == kind 120 4 -1 } {}
    ? | > ( nurl_str_len text ) 1 ! | | == kind 100 == kind 111 | == kind 117 == kind 120 { ^ -1 } {}
    ^ ?? ( nurl_str_get text 0 ) { 49 → 1 50 → 2 52 → 4 56 → 8 67 → 1 83 → 2 73 → 4 76 → 8 _ → -1 }
}

// `size` bytes of the row `p` at `off`, little-endian, as an unsigned value;
// what the row does not have is 0.
@ __od_word ( Slice u ) p i off i size → i {
    : i n ( slice_len [u] p )
    : ~ i v 0
    : ~ i k - size 1
    ~ >= k 0 {
        : i b ? < + off k n # i ( slice_at [u] p + off k ) 0
        = v | << v 8 b
        = k - k 1
    }
    ^ v
}

// The signed reading of the same word, for `-t d`.
@ __od_signed i v i size → i {
    ? == size 8 { ^ v } {}
    : i bits * size 8
    : i sign << 1 - bits 1
    ? != 0 & v sign { ^ - v << 1 bits } {}
    ^ v
}

@ __od_char String out i c → v {
    ? == c 0 { ( bx_push_right out `\\0` 3 ) ^ } {}
    ? == c 7 { ( bx_push_right out `\\a` 3 ) ^ } {}
    ? == c 8 { ( bx_push_right out `\\b` 3 ) ^ } {}
    ? == c 9 { ( bx_push_right out `\\t` 3 ) ^ } {}
    ? == c 10 { ( bx_push_right out `\\n` 3 ) ^ } {}
    ? == c 11 { ( bx_push_right out `\\v` 3 ) ^ } {}
    ? == c 12 { ( bx_push_right out `\\f` 3 ) ^ } {}
    ? == c 13 { ( bx_push_right out `\\r` 3 ) ^ } {}
    ? & >= c 32 < c 127 {
        ( string_push_str out `  ` )
        ( string_push_char out c )
        ^
    } {}
    ( bx_push_octal out c 3 )
}

@ __od_addr String out i kind i off → v {
    ? == kind 110 { ^ } {}
    ? == kind 120 { ( bx_push_hex out off 6 F ) ^ } {}
    ? == kind 100 {
        : s d ( nurl_str_int off )
        : ~ i pad - 7 ( nurl_str_len d )
        ~ > pad 0 { ( string_push_char out 48 ) = pad - pad 1 }
        ( string_push_str out d )
        ^
    } {}
    ( bx_push_octal out off 7 )
}

// An unsigned number of 8 bytes from 2^63 on, which is no `i`.
@ __od_huge String out i w i width → v {
    : u64 all # u64 w
    ( bx_push_right out ( nurl_str_cat ( nurl_str_int # i / all # u64 10 ) ( nurl_str_int # i % all # u64 10 ) ) width )
}

// The row `p`, which begins at `off` of the input.
@ __od_line String out ( Slice u ) p i off i kind i size i addr_kind → v {
    ( __od_addr out addr_kind off )
    : i take ( slice_len [u] p )
    : ~ i k 0
    ~ < k take {
        ( string_push_char out 32 )
        ? == kind 99 {
            ( __od_char out # i ( slice_at [u] p k ) )
            = k + k 1
        } {
            : i w ( __od_word p k size )
            : i width ( __od_width kind size )
            ? == kind 120 {
                : ~ i pad - width * size 2
                ~ > pad 0 { ( string_push_char out 32 ) = pad - pad 1 }
                ( bx_push_hex out w * size 2 F )
            } {
                ? == kind 111 {
                    ( bx_push_octal out w width )
                } {
                    ? & == kind 117 < w 0 { ( __od_huge out w width ) } { ( bx_push_right out ( nurl_str_int ? == kind 100 ( __od_signed w size ) w ) width ) }
                }
            }
            = k + k size
        }
    }
    ( string_push_char out 10 )
}

// The number that option `name` has, `none` where it was not given; one that is
// none makes `known` F, and is said.
@ __offset_of BxOpts o s name i none inout b known → i {
    ? ! ( bx_has o name ) { ^ none } {}
    : i v ( bx_offset ( bx_val o name ) )
    ? < v 0 { ( bx_err_at ( bx_val o name ) `invalid number` ) = known F } {}
    ^ v
}

@ ap_od ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `A:t:N:j:vbcdosxh` `address-radix=A,format=t,read-bytes=N,skip-bytes=j,output-duplicates=v` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : ~ i kind 111
        : ~ i size 2
        : ~ i addr_kind 111
        ? ( bx_has o `A` ) {
            = addr_kind ( nurl_str_get ( bx_val o `A` ) 0 )
            ? | != ( nurl_str_len ( bx_val o `A` ) ) 1 ! | | == addr_kind 100 == addr_kind 111 | == addr_kind 120 == addr_kind 110 {
                ( bx_err_at ( bx_val o `A` ) `invalid radix of the addresses: it is one of d, o, x and n` )
                ^ 1
            } {}
        } {}
        // The single-letter shorthands, in the order coreutils lists.
        ? ( bx_has o `b` ) { = kind 111 = size 1 } {}
        ? ( bx_has o `c` ) { = kind 99 = size 1 } {}
        ? ( bx_has o `d` ) { = kind 117 = size 2 } {}
        ? ( bx_has o `o` ) { = kind 111 = size 2 } {}
        ? ( bx_has o `x` ) { = kind 120 = size 2 } {}
        ? ( bx_has o `s` ) { = kind 100 = size 2 } {}
        ? ( bx_has o `h` ) { = kind 120 = size 2 } {}
        ? ( bx_has o `t` ) {
            : s spec ( bx_val o `t` )
            : ( Vec String ) all ( vec_new [String] )
            ( bx_vals o `t` all )
            = kind ( nurl_str_get spec 0 )
            = size ( __od_size kind ( nurl_str_slice spec 1 - ( nurl_str_len spec ) 1 ) )
            ? | < size 0 > ( vec_len [String] all ) 1 {
                ( bx_err_at spec ? < size 0 `no type that is known here: one of c, d, o, u and x, and 1, 2, 4 or 8 bytes` `one type at a time` )
                ^ 1
            } {}
        } {}
        : ~ b known T
        : i skip ( __offset_of o `j` 0 known )
        : i limit ( __offset_of o `N` -1 known )
        ? ! known { ^ 1 } {}
        : b verbose ( bx_has o `v` )
        : ( Vec String ) ins ( vec_new [String] )
        ( bx_inputs o ins )
        : ~ BxSource src ( bx_sources ins )
        : ~ b ok T
        : String out ( string_new )
        : String line ( string_new )
        : ~ BxElide same ( __elide_new verbose )
        ( bx_open src ok )
        : ~ i off ( bx_skip src skip ok )
        ? < off skip {
            ( bx_err `cannot skip past the end of the input` )
            ^ 1
        } {}
        : ~ BxRows rows ( bx_rows src 16 limit )
        : ~ i take ( bx_row rows ok )
        ~ > take 0 {
            ( string_clear line )
            ( __od_line line ( slice_window [u] ( slice_from_vec [u] . rows buf ) . rows at take ) off kind size addr_kind )
            ( __elide_row same out line == take 16 )
            ( bx_spill out )
            = off + off take
            = take ( bx_row rows ok )
        }
        ? != addr_kind 110 {
            ( __od_addr out addr_kind off )
            ( string_push_char out 10 )
        } {}
        ( bx_write out )
        ? ! ok { = rc 1 } {}
    }
    ^ rc
}

// A run of full rows with the same data is shown once, and as `*`.
: BxElide {
    String before  // the row before, as written
    b first
    b eliding
    b verbose  // -v: every row is shown
}

@ __elide_new b verbose → BxElide { ^ @ BxElide { ( string_new ) T F verbose } }

@ __elide_row inout BxElide e String out String line b full → v {
    ? & & & full ! . e verbose ! . e first ( __od_same line . e before ) {
        ? ! . e eliding { ( string_push_str out `*\n` ) } {}
        = . e eliding T
    } {
        ( string_append out line )
        = . e eliding F
    }
    = . e first F
    ( string_clear . e before )
    ( string_append . e before line )
}

// Two rendered lines are "the same" when their DATA columns match; the
// address differs by definition, so it is skipped.
@ __od_same String a String b → b {
    : i na ( string_len a )
    : i nb ( string_len b )
    ? != na nb { ^ F } {}
    : ~ i i 0
    ~ & < i na != ( string_get a i ) 32 { = i + i 1 }
    : ~ i k i
    ~ < k na {
        ? != ( string_get a k ) ( string_get b k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// ── hexdump ───────────────────────────────────────────────────────

@ ap_hexdump ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `Cn:vs:x` `` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : b canonical ( bx_has o `C` )
        : ~ b known T
        : i skip ( __offset_of o `s` 0 known )
        : i limit ( __offset_of o `n` -1 known )
        ? ! known { ^ 1 } {}
        : b verbose ( bx_has o `v` )
        : ( Vec String ) ins ( vec_new [String] )
        ( bx_inputs o ins )
        : ~ BxSource src ( bx_sources ins )
        : ~ b ok T
        : String out ( string_new )
        : String line ( string_new )
        : ~ BxElide same ( __elide_new verbose )
        ( bx_open src ok )
        : ~ i off ( bx_skip src skip ok )
        : ~ BxRows rows ( bx_rows src 16 limit )
        : ~ i take ( bx_row rows ok )
        ~ > take 0 {
            ( string_clear line )
            ( __hexdump_line line ( slice_window [u] ( slice_from_vec [u] . rows buf ) . rows at take ) off canonical )
            ( __elide_row same out line == take 16 )
            ( bx_spill out )
            = off + off take
            = take ( bx_row rows ok )
        }
        // (Of nothing, nothing is shown.)
        ? & > off 0 != limit 0 {
            ( bx_push_hex out off ? canonical 8 7 F )
            ( string_push_char out 10 )
        } {}
        ( bx_write out )
        ? ! ok { = rc 1 } {}
    }
    ^ rc
}

// The row `p`, which begins at `off` of the input.
@ __hexdump_line String line ( Slice u ) p i off b canonical → v {
    : i take ( slice_len [u] p )
    ( bx_push_hex line off ? canonical 8 7 F )
    : ~ i k 0
    ? canonical {
        ( string_push_str line `  ` )
        ~ < k 16 {
            ? == k 8 { ( string_push_char line 32 ) } {}
            ? < k take {
                ( bx_push_hex line # i ( slice_at [u] p k ) 2 F )
                ( string_push_char line 32 )
            } { ( string_push_str line `   ` ) }
            = k + k 1
        }
        // One more space than the byte columns leave: the
        // ASCII gutter is two spaces from the last pair.
        ( string_push_str line ` |` )
        ( __ascii_column line p )
        ( string_push_char line 124 )
    } {
        // The historical default: 8 little-endian 16-bit words, padded out
        // so a short last line still occupies the full width.
        ~ < k 16 {
            ? < k take {
                ( string_push_char line 32 )
                ( bx_push_hex line ( __od_word p k 2 ) 4 F )
            } { ( string_push_str line `     ` ) }
            = k + k 2
        }
    }
    ( string_push_char line 10 )
}

// The bytes of a row as text, a dot for what cannot be shown.
@ __ascii_column String line ( Slice u ) p → v {
    : ~ i k 0
    ~ < k ( slice_len [u] p ) {
        : i c # i ( slice_at [u] p k )
        ( string_push_char line ? & >= c 32 < c 127 c 46 )
        = k + k 1
    }
}

// ── xxd ───────────────────────────────────────────────────────────

@ __xxd_nibble i c → i {
    ? ( bx_is_hex c ) { ^ ( bx_hex_val c ) } {}
    ^ -1
}

@ ap_xxd ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `pruc:g:l:s:` `plain=p,revert=r,upper=u,cols=c,groupsize=g,len=l,seek=s` )
    ? ! ( bx_ok o ) { ^ 1 } {}
    : b plain ( bx_has o `p` )
    : b upper ( bx_has o `u` )
    : ~ i cols ? ( bx_has o `c` ) ( nurl_str_to_int ( bx_val o `c` ) ) 0
    ? <= cols 0 { = cols ? plain 30 16 } {}
    : ~ i group ? ( bx_has o `g` ) ( nurl_str_to_int ( bx_val o `g` ) ) 2
    ? <= group 0 { = group cols } {}
    : ~ b known T
    : i skip ( __offset_of o `s` 0 known )
    : i limit ( __offset_of o `l` -1 known )
    ? ! known { ^ 1 } {}
    : s p ? > ( bx_operand_count o ) 0 ( bx_operand o 0 ) `-`
    ? ( bx_has o `r` ) { ^ ? plain ( __xxd_back_plain p ) ( __xxd_back p ) } {}
    : ~ BxSource src ( bx_source p )
    : ~ b ok T
    : String out ( string_new )
    ( bx_open src ok )
    : ~ i off ( bx_skip src skip ok )
    : ~ BxRows rows ( bx_rows src cols limit )
    : ~ i take ( bx_row rows ok )
    // The hex columns of a full row: the text begins two spaces past them.
    : i across / - * + * 2 group 1 cols 1 group
    ~ > take 0 {
        : ( Slice u ) row ( slice_window [u] ( slice_from_vec [u] . rows buf ) . rows at take )
        ? ! plain {
            ( bx_push_hex out off 8 F )
            ( string_push_str out `: ` )
        } {}
        : ~ i used 0
        : ~ i k 0
        ~ < k take {
            ? & & ! plain > k 0 == 0 % k group {
                ( string_push_char out 32 )
                = used + used 1
            } {}
            ( bx_push_hex out # i ( slice_at [u] row k ) 2 upper )
            = used + used 2
            = k + k 1
        }
        ? ! plain {
            ~ < used + across 2 { ( string_push_char out 32 ) = used + used 1 }
            ( __ascii_column out row )
        } {}
        ( string_push_char out 10 )
        ( bx_spill out )
        = off + off take
        = take ( bx_row rows ok )
    }
    ( bx_write out )
    ^ ? ok 0 1
}

// -r -p: the bytes of hex digits, two each, with blanks and ends of lines wherever
// they are. Another character parts the digits before it from those after it, and
// where three have gone by without a digit that waits for its second one, the rest
// of the line is none of the dump. (As xxd counts: a byte done is one of the three.)
@ __xxd_back_plain s path → i {
    : ~ BxSource src ( bx_source path )
    : ~ b ok T
    : String out ( string_new )
    : ~ b begun F  // whether there was a digit, on this line where one was left
    : ~ i last -1  // the character before: a digit, or -1
    : ~ i before 0  // the one before that
    : ~ b text F  // whether this is the rest of a line that is none of the dump
    : ~ b more T
    ~ more {
        : ( Vec u ) piece ( bx_next src BX_PIECE ok )
        : ( Slice u ) t ( slice_from_vec [u] piece )
        : i n ( slice_len [u] t )
        = more > n 0
        : ~ i k 0
        ~ < k n {
            : i c ( slice_byte t k )
            = k + k 1
            ? text { ? == c 10 { = text F = begun F } {} } {
                ? ! | | == c 32 == c 9 | == c 10 == c 13 {
                    : i v ( __xxd_nibble c )
                    = begun | begun >= v 0
                    ? & >= last 0 >= v 0 {
                        ( string_push_char out | << last 4 v )
                        = before last
                        = last -1
                    } {
                        = text && begun & & < v 0 < last 0 < before 0
                        = before last
                        = last v
                    }
                } {}
            }
        }
        ( bx_spill out )
    }
    ( bx_write out )
    ^ ? ok 0 1
}

// -r: the bytes a dump shows. A line is an address, hex digits with a blank
// between them here and there, and from two blanks or anything else on, text.
// What lies between one address and the next is zeros.
@ __xxd_back s path → i {
    ?? ( bx_reader path ) {
        F _ → { ^ 1 }
        T br → {
            : String line ( string_new )
            : String out ( string_new )
            : ~ i at 0  // how many bytes there are
            ~ ( bx_line br line ) {
                : ( Slice u ) t ( string_bytes line )
                : ~ i n ( slice_len [u] t )
                ? & > n 0 == 13 ( slice_byte t - n 1 ) { = n - n 1 } {}
                : ~ i k 0
                ~ & < k n ( bx_is_blank ( slice_byte t k ) ) { = k + k 1 }
                ? < k n {
                    : i digits k
                    : ~ i address 0
                    ~ & < k n ( bx_is_hex ( slice_byte t k ) ) {
                        = address + * address 16 ( bx_hex_val ( slice_byte t k ) )
                        = k + k 1
                    }
                    ? | == k digits & < k n ! | == ( slice_byte t k ) 58 ( bx_is_blank ( slice_byte t k ) ) {
                        ( bx_write out )
                        ( bx_err_at ( string_data line ) `not a line of a dump` )
                        ^ 1
                    } {}
                    // (An address alone goes nowhere.)
                    ? >= + k 1 n { continue } {}
                    ? < address at {
                        ( bx_write out )
                        ( bx_err_at ( string_data line ) `cannot go back to this address` )
                        ^ 1
                    } {}
                    ~ < at address {
                        ( string_push_char out 0 )
                        = at + at 1
                        ( bx_spill out )
                    }
                    ? & < k n == ( slice_byte t k ) 58 { = k + k 1 } {}
                    ~ & < k n ( bx_is_blank ( slice_byte t k ) ) { = k + k 1 }
                } {}
                : ~ i high -1
                : ~ i blanks 0
                ~ < k n {
                    : i c ( slice_byte t k )
                    : i v ( __xxd_nibble c )
                    = k + k 1
                    ? ( bx_is_blank c ) {
                        = blanks + blanks 1
                        ? == blanks 2 { = k n } {}
                    } {
                        = blanks 0
                        ? < v 0 { = k n } {
                            ? < high 0 { = high v } {
                                ( string_push_char out | << high 4 v )
                                = at + at 1
                                = high -1
                            }
                        }
                    }
                }
                ( bx_spill out )
            }
            ( bx_write out )
            ^ ? ( bufreader_error br ) 1 0
        }
    }
}

// ── cmp ───────────────────────────────────────────────────────────

// `cmp -l` right-ALIGNS its octal bytes rather than zero-padding them:
// ` 40` and `012` are the same byte, and the first is what every cmp
// has printed.
@ __cmp_octal String out i v → v { ( bx_push_right out ( string_data ( bx_radix_text v 3 ) ) 3 ) }

// `v` in base 2^`bits`, as many digits as it takes.
@ bx_radix_text i v i bits → String {
    : ~ i digits 1
    ~ != 0 >> v * digits bits { = digits + digits 1 }
    : String out ( string_new )
    ~ > digits 0 {
        = digits - digits 1
        ( string_push_char out ( nurl_str_get BX_HEX_LOWER & - << 1 bits 1 >> v * digits bits ) )
    }
    ^ out
}

@ ap_cmp ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `sln:` `silent=s,verbose=l,bytes=n` )
    ? ! ( bx_ok o ) { ^ 2 } {}
    : i nops ( bx_operand_count o )
    ? == nops 0 {
        ( bx_err `missing operand` )
        ^ 2
    } {}
    : s p1 ( bx_operand o 0 )
    : s p2 ? > nops 1 ( bx_operand o 1 ) `-`
    : b quiet ( bx_has o `s` )
    : b listall & ( bx_has o `l` ) ! quiet
    : ~ BxSource s1 ( bx_source p1 )
    : ~ BxSource s2 ( bx_source p2 )
    : ~ ( Vec u ) a ( vec_new [u] )
    : ~ ( Vec u ) b ( vec_new [u] )
    : ~ i ia 0
    : ~ i ib 0
    : ~ b known T
    : ~ i left ( __offset_of o `n` -1 known )
    ? ! known { ^ 2 } {}
    : ~ i pos 0
    : ~ i line 1
    : ~ b differ F
    : ~ b ok T
    : String out ( string_new )
    ( bx_open s1 ok )
    ( bx_open s2 ok )
    ~ & ok != left 0 {
        ? >= ia ( vec_len [u] a ) { = a ( bx_next s1 BX_PIECE ok ) = ia 0 } {}
        ? >= ib ( vec_len [u] b ) { = b ( bx_next s2 BX_PIECE ok ) = ib 0 } {}
        ? ! ok { break } {}
        : i na - ( vec_len [u] a ) ia
        : i nb - ( vec_len [u] b ) ib
        ? | == na 0 == nb 0 {
            ? != na nb {
                = differ T
                ? ! quiet { ( bx_write out ) ( string_clear out ) ( flush ) ( bx_err ( nurl_str_cat `EOF on ` ? == na 0 p1 p2 ) ) } {}
            } {}
            break
        } {}
        : ~ i n ? < na nb na nb
        ? & > left 0 < left n { = n left } {}
        : ( Slice u ) wa ( slice_window [u] ( slice_from_vec [u] a ) ia n )
        : ( Slice u ) wb ( slice_window [u] ( slice_from_vec [u] b ) ib n )
        ? ( slice_bytes_eq wa wb ) { = line + line ( slice_count_byte wa 10 ) } {
            : ~ i k 0
            ~ < k n {
                : i ca # i ( slice_at [u] wa k )
                : i cb # i ( slice_at [u] wb k )
                ? != ca cb {
                    = differ T
                    ? & ! listall ! quiet {
                        ( string_push_str out p1 )
                        ( string_push_char out 32 )
                        ( string_push_str out p2 )
                        ( string_push_str out ` differ: char ` )
                        ( string_push_int out + + pos k 1 )
                        ( string_push_str out `, line ` )
                        ( string_push_int out line )
                        ( string_push_char out 10 )
                    } {}
                    ? ! listall { break } {}
                    ( string_push_int out + + pos k 1 )
                    ( string_push_char out 32 )
                    ( __cmp_octal out ca )
                    ( string_push_char out 32 )
                    ( __cmp_octal out cb )
                    ( string_push_char out 10 )
                    ( bx_spill out )
                } {}
                ? == ca 10 { = line + line 1 } {}
                = k + k 1
            }
            ? ! listall { break } {}
        }
        = ia + ia n
        = ib + ib n
        = pos + pos n
        ? > left 0 { = left - left n } {}
    }
    ( bx_write out )
    ? ! ok { ^ 2 } {}
    ^ ? differ 1 0
}

// ── strings ───────────────────────────────────────────────────────

@ ap_strings ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `n:at:of` `bytes=n,all=a,radix=t,print-file-name=f` )
    ? ! ( bx_ok o ) { ^ 1 } {}
    : ~ i minlen ? ( bx_has o `n` ) ( nurl_str_to_int ( bx_val o `n` ) ) 4
    ? < minlen 1 { = minlen 1 } {}
    : b named ( bx_has o `f` )
    : i radix ? ( bx_has o `t` ) ( nurl_str_get ( bx_val o `t` ) 0 ) ? ( bx_has o `o` ) 111 0
    : ( Vec String ) ins ( vec_new [String] )
    ( bx_inputs o ins )
    : ~ i rc 0
    : ~ i i 0
    ~ < i ( vec_len [String] ins ) {
        : s p ( bx_at ins i )
        : ~ BxSource src ( bx_source p )
        : ~ b ok T
        : String out ( string_new )
        // The run of text so far, until it is long enough to be shown; from
        // then on its characters go out as they come.
        : String run ( string_new )
        : ~ b shown F
        : ~ i pos 0
        : ~ ( Vec u ) piece ( bx_next src BX_PIECE ok )
        ~ > ( vec_len [u] piece ) 0 {
            : ( Slice u ) t ( slice_from_vec [u] piece )
            : i n ( slice_len [u] t )
            : ~ i k 0
            ~ < k n {
                : i c # i ( slice_at [u] t k )
                // A tab belongs to the run: `strings` on a config
                // file that lost its extension should still show the
                // indented lines whole.
                ? | == c 9 & >= c 32 < c 127 {
                    ? shown { ( string_push_char out c ) } {
                        ( string_push_char run c )
                        ? >= ( string_len run ) minlen {
                            ? named {
                                ( string_push_str out ? ( bx_is_stdin p ) `{standard input}` p )
                                ( string_push_str out `: ` )
                            } {}
                            : i start - + + pos k 1 ( string_len run )
                            ? != radix 0 {
                                : String at ? == radix 120 ( bx_radix_text start 4 ) ? == radix 100 ( string_from ( nurl_str_int start ) ) ( bx_radix_text start 3 )
                                ( bx_push_right out ( string_data at ) 7 )
                                ( string_push_char out 32 )
                            } {}
                            ( string_append out run )
                            = shown T
                        } {}
                    }
                } {
                    ? shown { ( string_push_char out 10 ) } {}
                    = shown F
                    ( string_clear run )
                }
                = k + k 1
            }
            ( bx_spill out )
            = pos + pos n
            = piece ( bx_next src BX_PIECE ok )
        }
        ? shown { ( string_push_char out 10 ) } {}
        ( bx_write out )
        ? ! ok { = rc 1 } {}
        = i + i 1
    }
    ^ rc
}

// ── split ─────────────────────────────────────────────────────────

// The files split writes, one after the other: PREFIXaa, PREFIXab, … or
// PREFIX00, … with -d. Each is made when the first byte for it comes.
: SplitOut {
    String input  // no piece may be the file they are read from
    String prefix
    i width
    b grows  // no width was asked for: the names get longer as they must
    b numeric
    i index  // which file is next
    b open
    File f
    b ok
}

// The next file's name, or F when there is none left: starting over would
// write over the first ones. Where the width may grow, no name begins with the
// last letter but those of the next width, so that all of them sort in the
// order they were written: xyz, xzaaa.
@ __split_name inout SplitOut w → ?String {
    : i base ? . w numeric 10 26
    : i first ? . w numeric 48 97
    : ( Vec i ) digits ( vec_new [i] )
    : ~ i v . w index
    : ~ i k 0
    ~ < k . w width {
        ( vec_push [i] digits % v base )
        = v / v base
        = k + k 1
    }
    ? & . w grows == ( vec_at [i] digits - k 1 ) - base 1 {
        ( string_push_char . w prefix + first - base 1 )
        = . w width + . w width 1
        = . w index 0
        ^ ( __split_name w )
    } {}
    ? != v 0 { ^ @ ?String { F # String 0 } } {}
    : String name ( string_clone . w prefix )
    ~ > k 0 {
        = k - k 1
        ( string_push_char name + first ( vec_at [i] digits k ) )
    }
    ^ @ ?String { T name }
}

// `bytes` go on the end of the file being written.
@ __split_put inout SplitOut w ( Vec u ) bytes → v {
    ? | ! . w ok == ( vec_len [u] bytes ) 0 { ^ } {}
    ? ! . w open {
        ?? ( __split_name w ) {
            F _ → { ( bx_err `output file suffixes exhausted` ) = . w ok F ^ }
            T name → {
                = . w index + . w index 1
                ? ( bx_same_file ( string_data . w input ) ( string_data name ) ) {
                    ( bx_err_at ( string_data name ) `would be written over the input` )
                    = . w ok F
                    ^
                } {}
                ?? ( file_create ( string_data name ) ) {
                    T f → { = . w f f = . w open T }
                    F e → { ( bx_err_at ( string_data name ) ( bx_ioerr e ) ) = . w ok F ^ }
                }
            }
        }
    } {}
    ?? ( file_write_chunk . w f bytes ) {
        T _ → {}
        F e → { ( bx_err ( bx_ioerr e ) ) = . w ok F }
    }
}

// The file being written is whole.
@ __split_cut inout SplitOut w → v {
    ? ! . w open { ^ } {}
    = . w open F
    ?? ( file_close . w f ) {
        T _ → {}
        F e → { ( bx_err ( bx_ioerr e ) ) = . w ok F }
    }
}

@ ap_split ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `b:l:a:d` `bytes=b,lines=l,suffix-length=a,numeric-suffixes=d` )
    ? ! ( bx_ok o ) { ^ 1 } {}
    : i width ? ( bx_has o `a` ) ( nurl_str_to_int ( bx_val o `a` ) ) 2
    ? <= width 0 {
        ( bx_err_at ( bx_val o `a` ) `invalid suffix length` )
        ^ 1
    } {}
    : b by_bytes ( bx_has o `b` )
    : i each ? by_bytes ( bx_count ( bx_val o `b` ) ) ? ( bx_has o `l` ) ( bx_count ( bx_val o `l` ) ) 1000
    ? <= each 0 {
        ( bx_err_at ? by_bytes ( bx_val o `b` ) ( bx_val o `l` ) ? by_bytes `invalid number of bytes` `invalid number of lines` )
        ^ 1
    } {}
    : s input ? > ( bx_operand_count o ) 0 ( bx_operand o 0 ) `-`
    : s prefix ? > ( bx_operand_count o ) 1 ( bx_operand o 1 ) `x`
    : ~ SplitOut w @ SplitOut { ( string_from input ) ( string_from prefix ) width ! ( bx_has o `a` ) ( bx_has o `d` ) 0 F ( file_none ) T }
    : ~ BxSource src ( bx_source input )
    : ~ b ok T
    : ~ i left each  // bytes or lines the file being written still takes
    : ~ b more T
    ~ & more . w ok {
        : ( Vec u ) piece ( bx_next src ? & by_bytes < left BX_PIECE left BX_PIECE ok )
        : i n ( vec_len [u] piece )
        = more > n 0
        ? by_bytes {
            ( __split_put w piece )
            = left - left n
            ? == left 0 { ( __split_cut w ) = left each } {}
        } {
            : ( Slice u ) t ( slice_from_vec [u] piece )
            : ~ i from 0
            : ~ i k 0
            ~ < k n {
                ? == # i ( slice_at [u] t k ) 10 {
                    = left - left 1
                    ? == left 0 {
                        ( __split_put w ( slice_to_vec [u] ( slice_window [u] t from - + k 1 from ) ) )
                        ( __split_cut w )
                        = left each
                        = from + k 1
                    } {}
                } {}
                = k + k 1
            }
            ( __split_put w ( slice_to_vec [u] ( slice_window [u] t from - n from ) ) )
        }
    }
    ( __split_cut w )
    ^ ? & ok . w ok 0 1
}

// ── dd ────────────────────────────────────────────────────────────

// dd spells its options `name=value`. What the names and the words of
// `conv=`, `iflag=` and `oflag=` were given; one it does not know is refused:
// a copy that quietly leaves out what was asked for is a wrong copy.
: DdArgs {
    String in
    String out
    i bs  // 0: not given; else the two others are as this one, in whatever order
    i ibs
    i obs
    i count  // blocks, or bytes with `count_bytes`; -1: all
    i skip  // …and with `skip_bytes`
    i seek  // …and with `seek_bytes`
    b count_bytes
    b skip_bytes
    b seek_bytes
    b append
    b notrunc
    b sync
    b fsync
    b quiet
    b ok
}

@ __dd_refuse inout DdArgs a s name s value → v {
    ( bx_err ( nurl_str_cat4 `invalid argument '` value `' to ` name ) )
    = . a ok F
}

// A count as bx_count reads it, not less than `least`.
@ __dd_number inout DdArgs a s name s value i least → i {
    : i v ( bx_count value )
    ? < v least { ( __dd_refuse a name value ) ^ least } {}
    ^ v
}

@ __dd_words inout DdArgs a s name s value → v {
    : ( Vec String ) words ( string_split ( string_from value ) `,` )
    : ~ i k 0
    ~ < k ( vec_len [String] words ) {
        : s w ( bx_at words k )
        : ~ b known T
        ? ( bx_streq name `conv` ) {
            ? ( bx_streq w `notrunc` ) { = . a notrunc T } {
                ? ( bx_streq w `sync` ) { = . a sync T } {
                    ? ( bx_streq w `fsync` ) { = . a fsync T } {
                        // (An input that cannot be read ends the copy.)
                        = known ( bx_streq w `noerror` )
                    }
                }
            }
        } {
            ? ( bx_streq name `iflag` ) {
                ? ( bx_streq w `count_bytes` ) { = . a count_bytes T } {
                    ? ( bx_streq w `skip_bytes` ) { = . a skip_bytes T } {
                        // (Blocks are always read full.)
                        = known ( bx_streq w `fullblock` )
                    }
                }
            } {
                ? ( bx_streq w `seek_bytes` ) { = . a seek_bytes T } {
                    ? ( bx_streq w `append` ) { = . a append T } { = known F }
                }
            }
        }
        ? ! known { ( __dd_refuse a name w ) } {}
        = k + k 1
    }
}

@ __dd_arg inout DdArgs a s tok s name s value → v {
    ? ( bx_streq name `if` ) { = . a in ( string_from value ) ^ } {}
    ? ( bx_streq name `of` ) { = . a out ( string_from value ) ^ } {}
    ? ( bx_streq name `bs` ) { = . a bs ( __dd_number a name value 1 ) ^ } {}
    ? ( bx_streq name `ibs` ) { = . a ibs ( __dd_number a name value 1 ) ^ } {}
    ? ( bx_streq name `obs` ) { = . a obs ( __dd_number a name value 1 ) ^ } {}
    ? ( bx_streq name `count` ) { = . a count ( __dd_number a name value 0 ) ^ } {}
    ? ( bx_streq name `skip` ) { = . a skip ( __dd_number a name value 0 ) ^ } {}
    ? ( bx_streq name `seek` ) { = . a seek ( __dd_number a name value 0 ) ^ } {}
    ? | | ( bx_streq name `conv` ) ( bx_streq name `iflag` ) ( bx_streq name `oflag` ) { ( __dd_words a name value ) ^ } {}
    ? ( bx_streq name `status` ) { = . a quiet ( bx_streq value `none` ) ^ } {}
    ( bx_err_at tok `unrecognized operand` )
    = . a ok F
}

@ __dd_args ( Vec String ) argv → DdArgs {
    : ~ DdArgs a @ DdArgs { ( string_new ) ( string_new ) 0 512 512 -1 0 0 F F F F F F F F T }
    : ~ i i 1
    ~ < i ( vec_len [String] argv ) {
        : s tok ( bx_at argv i )
        : i eq ( nurl_str_find tok `=` )
        : s name ( nurl_str_slice tok 0 ? < eq 0 0 eq )
        : s value ( nurl_str_slice tok + eq 1 - ( nurl_str_len tok ) + eq 1 )
        ( __dd_arg a tok name value )
        = i + i 1
    }
    ? > . a bs 0 {
        = . a ibs . a bs
        = . a obs . a bs
    } {}
    ? & > . a seek 0 | . a append == ( string_len . a out ) 0 {
        ( bx_err ? . a append `oflag=append writes at the end: it cannot seek` `cannot seek in standard output` )
        = . a ok F
    } {}
    ^ a
}

// Where a copy goes: standard output, a file written from its beginning (or,
// for `oflag=append` with `conv=notrunc`, on from its end), or, for `seek=` and
// `conv=notrunc`, a file written in place. (A pipe or a terminal has no places: it
// is written on.)
: | DdOut {
    DdStdout
    DdFile File
    DdPlace PFile
}

@ __dd_open DdArgs a i seek → !DdOut IoErr {
    ? == ( string_len . a out ) 0 { ^ @ !DdOut IoErr { T @ DdOut { DdStdout } } } {}
    ? & . a append . a notrunc { ^ @ !DdOut IoErr { T @ DdOut { DdFile \ ( file_append ( string_data . a out ) ) } } } {}
    : b flows ?? ( fs_stat ( string_data . a out ) ) { T st → ! | ( stat_is_file st ) == ( stat_kind st ) FS_KIND_BLOCKDEV F _ → F }
    ? & == seek 0 | ! . a notrunc flows { ^ @ !DdOut IoErr { T @ DdOut { DdFile \ ( file_create ( string_data . a out ) ) } } } {}
    : PFile p \ ( pfile_open ( string_data . a out ) PFILE_WRITE )
    // What lies before the place it goes to stays; without `notrunc`, what lay
    // behind goes. (A device has no length to set.)
    ? ! . a notrunc {
        ?? ( pfile_set_len p seek ) {
            T _ → {}
            F e → { ? ( stat_is_file \ ( pfile_stat p ) ) { ^ @ !DdOut IoErr { F e } } {} }
        }
    } {}
    ^ @ !DdOut IoErr { T @ DdOut { DdPlace p } }
}

@ __dd_write DdOut out ( Vec u ) piece i at → !v IoErr {
    ?? out {
        DdStdout → {
            ( bx_write_bytes piece )
            ^ @ !v IoErr { T 0 }
        }
        DdFile f → { ^ ( file_write_chunk f piece ) }
        DdPlace p → { ^ ( pfile_write_at p ( slice_from_vec [u] piece ) at ) }
    }
}

@ __dd_finish DdOut out b sync → !v IoErr {
    ?? out {
        DdStdout → { ^ @ !v IoErr { T 0 } }
        DdFile f → {
            ? sync { \ ( file_sync f ) } {}
            ^ ( file_close f )
        }
        DdPlace p → {
            ? sync { \ ( pfile_sync p ) } {}
            ^ @ !v IoErr { T 0 }
        }
    }
}

// `N+M records in`: whole blocks, and one that was not.
@ __dd_records i bytes i block s what → v {
    ( nurl_eprint ( nurl_str_int / bytes block ) )
    ( nurl_eprint ? == 0 % bytes block `+0 records ` `+1 records ` )
    ( nurl_eprint what )
}

@ ap_dd ( Vec String ) argv → i {
    : DdArgs a ( __dd_args argv )
    ? ! . a ok { ^ 1 } {}
    : ~ BxSource src ( bx_source ( string_data . a in ) )
    : ~ b ok T
    // The input is there before the output is emptied, and is not the output.
    ( bx_open src ok )
    ? ! ok { ^ 1 } {}
    ? && ! . a notrunc && > ( string_len . a out ) 0 ( bx_same_file ( string_data . a in ) ( string_data . a out ) ) {
        ( bx_err_at ( string_data . a out ) `is the input: emptied, it has nothing to copy (conv=notrunc writes in place)` )
        ^ 1
    } {}
    // (Counted in bytes they are numbers still: that is asked before the output is
    // emptied. INT_MOST records of one byte are.)
    ? | | && ! . a count_bytes > . a count / INT_MOST . a ibs && ! . a skip_bytes > . a skip / INT_MOST . a ibs && ! . a seek_bytes > . a seek / INT_MOST . a obs {
        ( bx_err `more bytes than a number holds` )
        ^ 1
    } {}
    : i _s ( bx_skip src ? . a skip_bytes . a skip * . a skip . a ibs ok )
    ? ! ok { ^ 1 } {}
    : ~ i left ? | . a count_bytes < . a count 0 . a count * . a count . a ibs
    : ~ i at ? . a seek_bytes . a seek * . a seek . a obs
    : DdOut out ?? ( __dd_open a at ) {
        T x → x
        F e → {
            ( bx_err_at ( string_data . a out ) ( bx_ioerr e ) )
            ^ 1
        }
    }
    : ~ i came 0
    : ~ i went 0
    : ~ b more T
    ~ & more ok {
        : ( Vec u ) piece ( bx_next src ? & >= left 0 < left BX_PIECE left BX_PIECE ok )
        : i n ( vec_len [u] piece )
        = came + came n
        ? > left 0 { = left - left n } {}
        ? == n 0 {
            = more F
            // conv=sync: the last block is as long as the others.
            ? & . a sync != 0 % came . a ibs { ( vec_extend [u] piece ( vec_zeroed [u] - . a ibs % came . a ibs ) ) } {}
        } {}
        ?? ( __dd_write out piece + at went ) {
            T _ → { = went + went ( vec_len [u] piece ) }
            F e → {
                ( bx_err_at ( string_data . a out ) ( bx_ioerr e ) )
                = ok F
            }
        }
    }
    ?? ( __dd_finish out . a fsync ) {
        T _ → {}
        F e → {
            ( bx_err_at ( string_data . a out ) ( bx_ioerr e ) )
            = ok F
        }
    }
    ? ! . a quiet {
        ( flush )
        ( __dd_records came . a ibs `in\n` )
        ( __dd_records went . a obs `out\n` )
    } {}
    ^ ? ok 0 1
}
