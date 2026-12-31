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
    ( nurl_print `:` )
    ( nurl_print ( nurl_str_int . h gid ) )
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
@ add_pax ( Vec u ) archive s records → v { ( add_records archive 120 records ) }

// GNU's member with a name, or a link's target, for the one after it.
@ add_long ( Vec u ) archive i kind s name → v { ( add_records archive kind name ) }

@ add_records ( Vec u ) archive i kind s records → v {
    : ~ TarHead h ( tar_head `pax` kind )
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
    // More than 8 GB, times before 1970, an owner with a large number, one whose
    // name fills its field and one whose name does not fit.
    : ~ TarHead big ( tar_head `big` 48 )
    = . big size 123456789012
    = . big uid 4000000000
    = . big mtime -2
    ( add a big )
    = . big mtime -123456789012
    = . big user ( string_from `an-owner-with-a-name-of-31-byte` )
    ( add a big )
    = . big user ( string_from `an-owner-with-a-name-of-32-bytes` )
    ( add a big )
    ( add a ( tar_head `nobody's` 48 ) )
    ( bytes_extend_bytes a ( vec_zeroed [u] TAR_END_BYTES ) )
    ( walk `written and read back` a )

    : ( Vec u ) p ( vec_new [u] )
    ( add_pax p `19 path=other/name\n11 size=77\n30 mtime=1600000000.123456789\n21 comment=no matter\n` )
    ( add p ( tar_head `short` 48 ) )
    ( add p ( tar_head `next` 48 ) )
    ( add_pax p `22 linkpath=elsewhere\n` )
    ( add p l )
    ( add_pax p `12 mtime=-2\n14 mtime=-3.5\n17 uname=someone\n10 uid=77\n` )
    ( add p ( tar_head `before 1970` 48 ) )
    ( add_pax p `14 mtime=-4.0\n` )
    ( add p ( tar_head `before 1970, too` 48 ) )
    ( walk `pax records` p )

    // GNU's long name counts less than a record, in either order.
    : ( Vec u ) both ( vec_new [u] )
    ( add_pax both `17 path=pax-name\n18 linkpath=there\n` )
    ( add_long both 76 `gnu-name` )
    ( add_long both 75 `gnu-link` )
    ( add both l )
    ( add_long both 76 `gnu-name` )
    ( add_pax both `17 path=pax-name\n` )
    ( add both l )
    ( add_long both 76 `gnu-name` )
    ( add both l )
    ( walk `both` both )

    // The largest owner that the header holds, and one more.
    : ( Vec u ) owners ( vec_new [u] )
    : ~ TarHead of ( tar_head `owner` 48 )
    = . of uid TAR_OWNER_MOST
    = . of gid + TAR_OWNER_MOST 1
    ( add owners of )
    = . of uid 9223372036854775807
    = . of gid 0
    ( add owners of )
    ( walk `owners` owners )

    // What is said of all holds until it is said anew, or taken back; what is
    // said of one member goes before it.
    : ( Vec u ) all ( vec_new [u] )
    ( add_records all 103 `20 mtime=1600000000\n13 uname=all\n` )
    ( add all ( tar_head `one` 48 ) )
    ( add_pax all `20 mtime=1500000000\n` )
    ( add all ( tar_head `two` 48 ) )
    ( add all ( tar_head `three` 48 ) )
    ( add_records all 103 `9 mtime=\n` )
    ( add all ( tar_head `four` 48 ) )
    ( walk `for all` all )

    // An empty value: that there is no target and no name of an owner, over what
    // the header has and what is said of all.
    : ( Vec u ) none ( vec_new [u] )
    ( add_pax none `13 linkpath=\n9 uname=\n8 path=\n9 mtime=\n` )
    : ~ TarHead owned l
    = . owned user ( string_from `somebody` )
    ( add none owned )
    ( add none owned )
    ( add_records none 103 `13 uname=all\n16 linkpath=all\n` )
    ( add_pax none `9 uname=\n13 linkpath=\n` )
    ( add none owned )
    ( add none owned )
    ( add_records none 103 `9 uname=\n13 linkpath=\n` )
    ( add none owned )
    ( walk `said to be none` none )

    // The first and the last time there is, and the first and the last that is none.
    : ( Vec u ) ends ( vec_new [u] )
    ( add_pax ends `29 mtime=9223372036854775807\n` )
    ( add ends ( tar_head `last` 48 ) )
    ( add_pax ends `30 mtime=-9223372036854775808\n` )
    ( add ends ( tar_head `first` 48 ) )
    ( add_pax ends `32 mtime=-9223372036854775807.5\n` )
    ( add ends ( tar_head `first, too` 48 ) )
    ( add_pax ends `29 mtime=9223372036854775808\n` )
    ( add_pax ends `30 mtime=-9223372036854775809\n` )
    ( add_pax ends `32 mtime=-9223372036854775808.5\n` )
    // …and of sizes: with its padding a size is a number still.
    ( add_pax ends `28 size=9223372036854775296\n` )
    ( add ends ( tar_head `large` 48 ) )
    ( add_pax ends `28 size=9223372036854775297\n` )
    ( add ends ( tar_head `after them` 48 ) )
    ( walk `ends` ends )

    // A file with holes, GNU's way and pax's; a "contiguous" file is a file.
    : ( Vec u ) holes ( vec_new [u] )
    ( add holes ( tar_head `gnu's` 83 ) )
    ( add_pax holes `22 GNU.sparse.major=1\n` )
    ( add holes ( tar_head `pax's` 48 ) )
    ( add holes ( tar_head `contiguous` 55 ) )
    ( add_records holes 103 `22 GNU.sparse.major=1\n` )
    ( add holes ( tar_head `all of them` 48 ) )
    : ~ TarScan scan ( tar_scan )
    : ~ i at 0
    ~ < at ( vec_len [u] holes ) {
        ?? ( tar_scan_block scan ( slice_window [u] ( slice_from_vec [u] holes ) at 512 ) ) {
            F _ → { ( nurl_println `no header` ) }
            T kind → {
                ?? kind {
                    TarEnd → {}
                    TarMember h → {
                        ( nurl_print ( string_data . h path ) )
                        ( nurl_print ? . h sparse ` has holes, ` ` has none, ` )
                        ( nurl_println ( nurl_str_int . h typeflag ) )
                    }
                    TarMore size → {
                        ?? ( tar_scan_more scan ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] holes ) + at 512 size ) ) ) { T _ → {} F _ → { ( nurl_println `no records` ) } }
                        = at + + at size ( tar_padding size )
                    }
                }
            }
        }
        = at + at 512
    }
    : ( Vec u ) block ( vec_zeroed [u] 512 )
    ( vec_put [u] block 482 # u 1 )
    ( nurl_println ? & ( tar_sparse_more ( slice_from_vec [u] block ) T ) ! ( tar_sparse_more ( slice_from_vec [u] block ) F ) `its map goes on` `no more of its map` )
    : ~ TarHead over ( tar_head `too large` 48 )
    = . over size 9223372036854775297
    ( walk `too large` ( tar_head_bytes over ) )

    // What is no record.
    : ( Vec u ) q ( vec_new [u] )
    ( add_pax q `99 path=x\n` )
    ( add_pax q `path=x\n` )
    ( add_pax q `10 path_x\n\n` )
    ( add_pax q `18 path=other/name\n` )
    ( add_pax q `99999999999999999999 path=x\n` )
    ( add_pax q `0 path=x\n` )
    // …and no number: where the next header is depends on the size.
    ( add_pax q `13 size=nope\n` )
    ( add_pax q `12 size=12x\n` )
    ( add_pax q `11 size=-1\n` )
    ( add_pax q `29 size=99999999999999999999\n` )
    ( add_pax q `12 mtime=1-\n` )
    ( add_pax q `11 mtime=-\n` )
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
