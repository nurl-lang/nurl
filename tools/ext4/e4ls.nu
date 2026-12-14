$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/deflate.nu`
$ `stdlib/fs/blkdev_file.nu`
$ `stdlib/fs/ext4fs.nu`

@ walk i vol s dir ( Vec i ) seen → v {
    : i h ( e4fs_open vol dir ( e4fs_o_directory ) )
    ? < h 0 { ( nurl_print `ERR opendir ` ) ( nurl_print dir ) ( nurl_print ` ` ) ( nurl_print_int h ) ( nurl_print `\n` ) ^ } {}
    : String nm ( string_new )
    : ( Vec String ) names ( vec_new [String] )
    ~ T {
        : i t ( e4fs_readdir h nm T )
        ? < t 0 { ( nurl_print `ERR readdir ` ) ( nurl_print_int t ) ( nurl_print `\n` ) } {}
        ? <= t 0 { : i _c ( e4fs_close h ) ( walk_names vol dir names seen ) ^ } {}
        ( vec_push [String] names ( string_from ( string_data nm ) ) )
    }
}

@ walk_names i vol s dir ( Vec String ) names ( Vec i ) seen → v {
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        : String p ( string_from dir )
        ? != ( nurl_str_len dir ) 1 { ( string_push_str p `/` ) } {}
        ( string_push_str p ( string_data ( vec_at [String] names k ) ) )
        ( entry vol ( string_data p ) seen )
        = k + k 1
    }
}

@ entry i vol s p ( Vec i ) seen → v {
    : E4Stat st ( e4fs_stat vol p F )
    ? < . st err 0 { ( nurl_print `ERR stat ` ) ( nurl_print p ) ( nurl_print ` ` ) ( nurl_print_int . st err ) ( nurl_print `\n` ) ^ } {}
    : i fmt & . st mode 61440
    ? == fmt 16384 {
        ( nurl_print `d ` ) ( nurl_print p ) ( nurl_print `\n` )
        // A directory reached again by another name is a cycle a corrupt
        // volume can make: say so and do not descend twice.
        : ~ i q 0
        ~ < q ( vec_len [i] seen ) {
            ? == ( vec_at [i] seen q ) . st ino { ( nurl_print `ERR directory cycle at ` ) ( nurl_print p ) ( nurl_print `\n` ) ^ } {}
            = q + q 1
        }
        ( vec_push [i] seen . st ino )
        ( walk vol p seen )
        : ?i _p ( vec_pop [i] seen )
        ^
    } {}
    ? == fmt 40960 {
        : ( Vec u ) t ( vec_new [u] )
        : i n ( e4fs_readlink vol p t )
        ( nurl_print `l ` ) ( nurl_print p ) ( nurl_print ` -> ` )
        : String ts ( string_from_vec t )
        ( nurl_print ( string_data ts ) ) ( nurl_print `\n` )
        ^
    } {}
    : i h ( e4fs_open vol p 0 )
    ? < h 0 { ( nurl_print `ERR open ` ) ( nurl_print p ) ( nurl_print ` ` ) ( nurl_print_int h ) ( nurl_print `\n` ) ^ } {}
    : ( Vec u ) buf ( vec_new [u] )
    : ~ i crc 0
    : ~ i total 0
    ~ T {
        ( vec_clear [u] buf )
        : ~ i got ( e4fs_read h buf 65536 )
        ? < got 0 { ( nurl_print `ERR read ` ) ( nurl_print_int got ) ( nurl_print `\n` ) = got 0 } {}
        // A crafted size can describe exabytes of hole; the trees this
        // lists hold nothing near 64 MiB.
        ? >= total 67108864 { = got 0 } {}
        ? == got 0 { : i _c ( e4fs_close h ) ( nurl_print `f ` ) ( nurl_print p ) ( nurl_print ` ` ) ( nurl_print_int total ) ( nurl_print ` ` ) ( nurl_print_int crc ) ( nurl_print `\n` ) ^ } {}
        = crc ( crc32_update crc buf )
        = total + total got
    }
}

@ main → i {
    : s img ( nurl_argv 1 )
    : i dev ( blkfile_open img F )
    ? < dev 0 { ( nurl_print `cannot open image\n` ) ^ 1 } {}
    : i vol ( e4_mount dev F )
    ? < vol 0 { ( nurl_print `mount failed: ` ) ( nurl_print_int vol ) ( nurl_print ` ` ) ( nurl_print ( e4_mount_why ) ) ( nurl_print `\n` ) ^ 1 } {}
    : ( Vec i ) seen ( vec_new [i] )
    ( vec_push [i] seen 2 )
    ( walk vol `/` seen )
    ^ 0
}
