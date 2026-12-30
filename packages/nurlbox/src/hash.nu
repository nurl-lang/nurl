// nurlbox/hash.nu — digests and encodings.
//
// md5sum / sha1sum / sha256sum / sha512sum / base64 / cksum / crc32.
//
// Every digest here is the shipped pure-NURL implementation from the
// stdlib — no OpenSSL, no libcrypto, nothing to link. The `-c` check
// mode reads the same format it writes, so `sha256sum * > SUMS` and
// `sha256sum -c SUMS` round-trip.

$ `stdlib/core/io.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bufio.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/hash_md5.nu`
$ `stdlib/std/hash_sha1.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/hash_sha512.nu`
$ `stdlib/std/deflate.nu`
$ `bx.nu`

: i HASH_MD5 0
: i HASH_SHA1 1
: i HASH_SHA256 2
: i HASH_SHA512 3

// The digest of all that `src` has, a piece of it in memory at a time.
@ __hash_of i kind inout BxSource src inout b ok → ( Vec u ) {
    : ~ ( Vec u ) piece ( bx_next src BX_PIECE ok )
    ? == kind HASH_MD5 {
        : ~ Md5 h ( md5_init )
        ~ > ( vec_len [u] piece ) 0 { ( md5_update h piece ) = piece ( bx_next src BX_PIECE ok ) }
        ^ ( md5_final h )
    } {}
    ? == kind HASH_SHA1 {
        : ~ Sha1 h ( sha1_init )
        ~ > ( vec_len [u] piece ) 0 { ( sha1_update h piece ) = piece ( bx_next src BX_PIECE ok ) }
        ^ ( sha1_final h )
    } {}
    ? == kind HASH_SHA256 {
        : Sha256 h ( sha256_init )
        ~ > ( vec_len [u] piece ) 0 { ( sha256_update h piece ) = piece ( bx_next src BX_PIECE ok ) }
        ^ ( sha256_final h )
    } {}
    : ~ Sha512 h ( sha512_init )
    ~ > ( vec_len [u] piece ) 0 { ( sha512_update h piece ) = piece ( bx_next src BX_PIECE ok ) }
    ^ ( sha512_final h )
}

@ __hex_of ( Vec u ) digest → String {
    : String out ( string_with_cap * 2 ( vec_len [u] digest ) )
    : i n ( vec_len [u] digest )
    : ~ i i 0
    ~ < i n {
        ?? ( vec_get [u] digest i ) {
            T b → {
                : i v & 255 # i b
                ( string_push_char out ( nurl_str_get `0123456789abcdef` >> v 4 ) )
                ( string_push_char out ( nurl_str_get `0123456789abcdef` & v 15 ) )
            }
            F _ → {}
        }
        = i + i 1
    }
    ^ out
}

// The digest of one input, or None when it could not be read.
@ __hash_file i kind s path → ?String {
    : ~ b ok T
    : ~ BxSource src ( bx_source path )
    : ( Vec u ) digest ( __hash_of kind src ok )
    ? ! ok { ^ @ ?String { F # String 0 } } {}
    : String hex ( __hex_of digest )
    ^ @ ?String { T hex }
}

// `-c`: read `HEX  NAME` lines and re-hash each named file.
@ __hash_check i kind s listfile b quiet b status → i {
    ?? ( bx_reader listfile ) {
        F _ → { ^ 1 }
        T br → {
            : String line ( string_new )
            : ~ i rc 0
            : ~ i bad 0
            : ~ b more T
            ~ more {
                ? ( bufreader_read_line_into br line ) {
                    : i n ( string_len line )
                    ? > n 0 {
                        // `HEX  NAME` (two spaces) or `HEX *NAME` for the
                        // binary form; both are in the wild.
                        : ~ i sp 0
                        ~ & < sp n != ( string_get line sp ) 32 { = sp + sp 1 }
                        ? >= sp n {
                            ( bx_err_at listfile `improperly formatted checksum line` )
                            = rc 1
                        } {
                            : String want ( string_substr line 0 sp )
                            : ~ i nb sp
                            ~ & < nb n | == ( string_get line nb ) 32 == ( string_get line nb ) 42 { = nb + nb 1 }
                            : String name ( string_substr line nb - n nb )
                            ?? ( __hash_file kind ( string_data name ) ) {
                                T got → {
                                    : b okline ( string_eq got want )
                                    ? ! status {
                                        ? | ! quiet ! okline {
                                            ( nurl_print ( string_data name ) )
                                            ( nurl_print ? okline `: OK\n` `: FAILED\n` )
                                        } {}
                                    } {}
                                    ? ! okline { = bad + bad 1 = rc 1 } {}
                                }
                                F _ → {
                                    = rc 1
                                    = bad + bad 1
                                }
                            }
                        }
                    } {}
                } { = more F }
            }
            ? & > bad 0 ! status {
                ( _bx_eprint_name )
                ( nurl_eprint `: WARNING: ` )
                ( nurl_eprint ( nurl_str_int bad ) )
                ( nurl_eprint ` of the computed checksums did NOT match\n` )
            } {}
            ( bufreader_close br )
            ^ rc
        }
    }
}

@ bx_sum i kind ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `cbtsw` `check=c,binary=b,text=t,status=s,warn=w` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        ? ( bx_has o `c` ) {
            : ~ i i 0
            ~ < i ? > nops 0 nops 1 {
                : i one ( __hash_check kind ? > nops 0 ( bx_operand o i ) `-` F ( bx_has o `s` ) )
                ? != one 0 { = rc 1 } {}
                = i + i 1
            }
        } {
            : ~ i i 0
            ~ < i ? > nops 0 nops 1 {
                : s p ? > nops 0 ( bx_operand o i ) `-`
                ?? ( __hash_file kind p ) {
                    T hex → {
                        : String out ( string_new )
                        ( string_append out hex )
                        ( string_push_str out `  ` )
                        ( string_push_str out p )
                        ( string_push_char out 10 )
                        ( bx_write out )
                    }
                    F _ → { = rc 1 }
                }
                = i + i 1
            }
        }
    }
    ^ rc
}

@ ap_md5sum ( Vec String ) argv → i { ^ ( bx_sum HASH_MD5 argv ) }

@ ap_sha1sum ( Vec String ) argv → i { ^ ( bx_sum HASH_SHA1 argv ) }

@ ap_sha256sum ( Vec String ) argv → i { ^ ( bx_sum HASH_SHA256 argv ) }

@ ap_sha512sum ( Vec String ) argv → i { ^ ( bx_sum HASH_SHA512 argv ) }

// ── base64 ────────────────────────────────────────────────────────

@ ap_base64 ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `dw:` `decode=d,wrap=w` )
    ? ! ( bx_ok o ) { ^ 1 } {}
    : ~ BxSource src ( bx_source ? > ( bx_operand_count o ) 0 ( bx_operand o 0 ) `-` )
    ? ( bx_has o `d` ) { ^ ( __b64_decode src ) } {}
    ^ ( __b64_encode src ? ( bx_has o `w` ) ( nurl_str_to_int ( bx_val o `w` ) ) 76 )
}

// In lines of `width` characters (0: one line without an end).
@ __b64_encode inout BxSource src i width → i {
    : ~ b ok T
    : String out ( string_new )
    : ~ i col 0
    // What is left of a piece past its last three bytes goes before the next.
    : ( Vec u ) held ( vec_new [u] )
    : ~ b more T
    ~ more {
        : ( Vec u ) piece ( bx_next src BX_PIECE ok )
        = more > ( vec_len [u] piece ) 0
        ( bytes_extend_bytes held piece )
        : i n ( vec_len [u] held )
        : i take ? more * / n 3 3 n
        : String enc ( b64_encode_vec ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] held ) 0 take ) ) )
        ( bytes_drop_front held take )
        : ( Slice u ) text ( string_bytes enc )
        : i en ( slice_len [u] text )
        : ~ i k 0
        ~ & > width 0 >= - en k - width col {
            ( string_push_window out text k - width col )
            ( string_push_char out 10 )
            = k + k - width col
            = col 0
        }
        ( string_push_window out text k - en k )
        = col + col - en k
        ( bx_spill out )
    }
    ? & > width 0 > col 0 { ( string_push_char out 10 ) } {}
    ( bx_write out )
    ^ ? ok 0 1
}

@ __b64_decode inout BxSource src → i {
    : ~ b ok T
    // The characters not decoded yet, white space left out (a wrapped encoding
    // must decode): fewer than four of them between two pieces.
    : String held ( string_new )
    : ~ b padded F  // a `=` ends the text
    : ~ b more T
    ~ more {
        : ( Vec u ) piece ( bx_next src BX_PIECE ok )
        : i n ( vec_len [u] piece )
        = more > n 0
        : ( Slice u ) t ( slice_from_vec [u] piece )
        : ~ i k 0
        ~ < k n {
            : i c # i ( slice_at [u] t k )
            ? ! | == c 10 | == c 13 | == c 32 == c 9 { ( string_push_char held c ) } {}
            = k + k 1
        }
        : i have ( string_len held )
        : i take ? more * / have 4 4 have
        ? > take 0 {
            : String now ( string_substr held 0 take )
            : b last ( string_contains now `=` )
            : b good ?? ( b64_decode_vec ( string_data now ) ) {
                T raw → ? padded F { ( bx_write_bytes raw ) T }
                F _ → F
            }
            ? ! good {
                ( flush )
                ( bx_err `invalid input` )
                ^ 1
            } {}
            = padded | padded last
            : String rest ( string_substr held take - have take )
            ( string_clear held )
            ( string_append held rest )
        } {}
    }
    ^ ? ok 0 1
}

// ── cksum / crc32 ─────────────────────────────────────────────────

// POSIX cksum is NOT crc32: a different polynomial order, the length
// folded in at the end, and no final inversion of the same shape. It is
// its own algorithm and gets its own table.
@ __cksum_table → ( Vec i ) {
    : ( Vec i ) t ( vec_new [i] )
    : ~ i n 0
    ~ < n 256 {
        : ~ i c << n 24
        : ~ i k 0
        ~ < k 8 {
            = c ? != 0 & c 2147483648 & ^^ << c 1 79764919 4294967295 & << c 1 4294967295
            = k + k 1
        }
        ( vec_push [i] t & c 4294967295 )
        = n + n 1
    }
    ^ t
}

inline @ __cksum_step ( Slice i ) tbl i crc i byte → i {
    ^ & ^^ << crc 8 ( slice_at [i] tbl & 255 ^^ >> crc 24 byte ) 4294967295
}

@ __cksum_more ( Slice i ) tbl i before ( Slice u ) p → i {
    : ( Slice i ) t ( slice_window [i] tbl 0 256 )
    : i n ( slice_len [u] p )
    : ~ i crc before
    : ~ i i 0
    ~ < i n {
        = crc ( __cksum_step t crc # i ( slice_at [u] p i ) )
        = i + i 1
    }
    ^ crc
}

// The length of the input is appended, low byte first, then the whole thing is
// complemented: that trailing step is what makes cksum cksum.
@ __cksum_end ( Slice i ) tbl i before i n → i {
    : ~ i crc before
    : ~ i len n
    ~ != len 0 {
        = crc ( __cksum_step tbl crc & len 255 )
        = len >> len 8
    }
    ^ & ~ crc 4294967295
}

@ ap_cksum ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `` `` )
    : ( Vec i ) words ( __cksum_table )
    : ( Slice i ) tbl ( slice_from_vec [i] words )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        : ~ i i 0
        ~ < i ? > nops 0 nops 1 {
            : s p ? > nops 0 ( bx_operand o i ) `-`
            : ~ b ok T
            : ~ BxSource src ( bx_source p )
            : ~ i crc 0
            : ~ i n 0
            : ~ b more T
            ~ more {
                : ( Vec u ) piece ( bx_next src BX_PIECE ok )
                = more > ( vec_len [u] piece ) 0
                = n + n ( vec_len [u] piece )
                = crc ( __cksum_more tbl crc ( slice_from_vec [u] piece ) )
            }
            ? ok {
                : String out ( string_new )
                ( string_push_int out ( __cksum_end tbl crc n ) )
                ( string_push_char out 32 )
                ( string_push_int out n )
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

@ ap_crc32 ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `` `` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        : ~ i i 0
        ~ < i ? > nops 0 nops 1 {
            : s p ? > nops 0 ( bx_operand o i ) `-`
            : ~ b ok T
            : ~ BxSource src ( bx_source p )
            : ~ i v 0
            : ~ b more T
            ~ more {
                : ( Vec u ) piece ( bx_next src BX_PIECE ok )
                = more > ( vec_len [u] piece ) 0
                = v ( crc32_update v piece )
            }
            ? ok {
                : String out ( string_new )
                // busybox prints crc32 as eight lowercase hex digits;
                // cksum prints its own checksum in decimal. Two tools,
                // two conventions, both long-standing.
                : ~ i sh 28
                ~ >= sh 0 {
                    ( string_push_char out ( nurl_str_get `0123456789abcdef` & 15 >> v sh ) )
                    = sh - sh 4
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
