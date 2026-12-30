// Test: an archive a member at a time (ext/tar.nu): what tar_head_bytes writes,
// tar_scan_block reads back, a name of any length, a link and a size of more
// than eight octal digits' worth among them; pax records say more of the next
// member and of no other; what is no header is an error.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/ext/tar.nu`

@ show TarHead h → v {
    ( nurl_print ( nurl_str_int . h typeflag ) )
    ( nurl_print ` ` )
    // (A long name by its length and its ends.)
    : i n ( string_len . h path )
    ? > n 60 {
        ( nurl_print ( string_data ( string_substr . h path 0 8 ) ) )
        ( nurl_print `… ` )
        ( nurl_print ( nurl_str_int n ) )
        ( nurl_print ` bytes …` )
        ( nurl_print ( string_data ( string_substr . h path - n 8 8 ) ) )
    } { ( nurl_print ( string_data . h path ) ) }
    ( nurl_print ` mode ` )
    ( nurl_print ( nurl_str_int . h mode ) )
    ( nurl_print ` size ` )
    ( nurl_print ( nurl_str_int . h size ) )
    ( nurl_print ` time ` )
    ( nurl_print ( nurl_str_int . h mtime ) )
    ( nurl_print ` of ` )
    ( nurl_print ( nurl_str_int . h uid ) )
    ( nurl_print `/` )
    ( nurl_print ( string_data . h user ) )
    ? > ( string_len . h link ) 0 {
        ( nurl_print ` to ` )
        ( nurl_print ? > ( string_len . h link ) 60 ( nurl_str_int ( string_len . h link ) ) ( string_data . h link ) )
    } {}
    ( nurl_print `\n` )
}

// Every header of `archive`; members' bytes are not there, but for a TarMore's.
@ walk s what ( Vec u ) archive → v {
    ( nurl_print what )
    ( nurl_print `:\n` )
    : ( Slice u ) all ( slice_from_vec [u] archive )
    : i n ( slice_len [u] all )
    : ~ TarScan t ( tar_scan )
    : ~ i at 0
    ~ <= + at 512 n {
        ?? ( tar_scan_block t ( slice_window [u] all at 512 ) ) {
            F e → { ( nurl_println ( tar_err_name e ) ) ^ }
            T block → {
                = at + at 512
                ?? block {
                    TarEnd → { ( nurl_println `the end` ) ^ }
                    TarMember h → { ( show h ) }
                    TarMore size → {
                        ?? ( tar_scan_more t ( slice_to_vec [u] ( slice_window [u] all at size ) ) ) {
                            T _ → {}
                            F e → { ( nurl_print `more: ` ) ( nurl_println ( tar_err_name e ) ) }
                        }
                        = at + + at size ( tar_padding size )
                    }
                }
            }
        }
    }
    ( nurl_println `no end` )
}

@ add ( Vec u ) archive TarHead h → v { ( bytes_extend_bytes archive ( tar_head_bytes h ) ) }

// A pax member with `records` for the one after it.
@ add_pax ( Vec u ) archive s records → v {
    : ~ TarHead h ( tar_head `pax` 120 )
    : i n ( nurl_str_len records )
    = . h size n
    ( add archive h )
    ( bytes_extend_str archive records )
    ( bytes_extend_bytes archive ( vec_zeroed [u] ( tar_padding n ) ) )
}

@ main → i {
    : ( Vec u ) a ( vec_new [u] )
    : ~ TarHead h ( tar_head `dir/file` 48 )
    = . h size 1234
    = . h mtime 1700000000
    = . h uid 1000
    = . h user ( string_from `somebody` )
    ( add a h )
    ( add a ( tar_head `dir/` 53 ) )
    : ~ TarHead l ( tar_head `a link` 50 )
    = . l link ( string_from `where it points` )
    ( add a l )
    // Names of 100 bytes and of one more, and a link's target as long.
    : ~ i n 100
    ~ <= n 101 {
        : String long ( string_from `begins` )
        ~ < ( string_len long ) - n 4 { ( string_push_char long 45 ) }
        ( string_push_str long `ends` )
        ( add a ( tar_head ( string_data long ) 48 ) )
        : ~ TarHead k ( tar_head ( string_data long ) 49 )
        = . k link long
        ( add a k )
        = n + n 1
    }
    // More than 8 GB, a time before 1970, an owner with a large number.
    : ~ TarHead big ( tar_head `big` 48 )
    = . big size 123456789012
    = . big uid 4000000000
    ( add a big )
    ( bytes_extend_bytes a ( vec_zeroed [u] TAR_END_BYTES ) )
    ( walk `written and read back` a )

    : ( Vec u ) p ( vec_new [u] )
    ( add_pax p `19 path=other/name\n11 size=77\n30 mtime=1600000000.123456789\n21 comment=no matter\n` )
    ( add p ( tar_head `short` 48 ) )
    ( add p ( tar_head `next` 48 ) )
    ( add_pax p `22 linkpath=elsewhere\n` )
    ( add p l )
    ( walk `pax records` p )

    // What is no record.
    : ( Vec u ) q ( vec_new [u] )
    ( add_pax q `99 path=x\n` )
    ( add_pax q `path=x\n` )
    ( add_pax q `10 path_x\n\n` )
    ( add_pax q `18 path=other/name\n` )
    ( add_pax q `99999999999999999999 path=x\n` )
    ( add_pax q `0 path=x\n` )
    ( add q ( tar_head `after them` 48 ) )
    ( walk `no records` q )

    // What is no header.
    : ( Vec u ) bad ( tar_head_bytes h )
    ( vec_put [u] bad 0 # u 88 )
    ( walk `a byte changed` bad )
    ( walk `no tar` ( vec_filled 512 65 ) )
    ( walk `cut` ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] a ) 0 600 ) ) )

    : ( Vec String ) names ( string_split ( string_from `a a/b ./a ../a a/../b a/.. /a` ) ` ` )
    = n 0
    ~ < n ( vec_len [String] names ) {
        : s name ( string_data ( vec_at [String] names n ) )
        ( nurl_print name )
        ( nurl_print ? ( tar_name_ok name ) ` stays inside, ` ` does not, ` )
        = n + n 1
    }
    ( nurl_print `\n` )
    ^ 0
}

@ vec_filled i n i with → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] n )
    : ~ i k 0
    ~ < k n { ( vec_push [u] v # u with ) = k + k 1 }
    ^ v
}
