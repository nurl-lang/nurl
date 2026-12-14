// tools/ext4/e4ops.nu — apply an operation script to an ext4 image
// through stdlib/fs/ext4fs.nu. The same script is applied to a host
// directory by tools/ext4/ops_model.py; the ext4 gate compares the two
// trees, and e2fsck judges the image.
//
//   e4ops IMAGE SCRIPT [CRASH_AFTER_WRITES]
//
// Script lines (paths inside the volume):
//   mkdir P | rmdir P | unlink P | rename A B | trunc P LEN | sync
//   write P OFF LEN SEED    — LEN bytes of the SEED pattern at OFF
//                             (creating P); byte at file offset k is
//                             (SEED*131 + k*7 + k/512) & 255
// A failing operation prints `ERR <line> <errno>`; the run ends with
// `DONE <n>`. With CRASH_AFTER_WRITES the device stops writing after
// that many sector writes (a power cut) and the volume is NOT unmounted.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/fs/blkdev_file.nu`
$ `stdlib/fs/ext4fs.nu`

@ __num String s → i { ^ ?? ( string_to_int s ) { T x → x F → 0 } }

@ __pat i seed i k → u { ^ # u & + + * seed 131 * k 7 / k 512 255 }

@ do_write i vol s path i off i len i seed → i {
    : i h ( e4fs_open vol path | ( e4fs_o_wronly ) ( e4fs_o_creat ) )
    ? < h 0 { ^ h } {}
    : i sk ( e4fs_seek h off 0 )
    ? < sk 0 { : i _c ( e4fs_close h ) ^ sk } {}
    : ~ i done 0
    : ~ i step 4093
    ~ < done len {
        : i n ? < - len done step - len done step
        : ( Vec u ) b ( vec_with_cap [u] n )
        : ~ i k 0
        ~ < k n { ( vec_push [u] b ( __pat seed + + off done k ) ) = k + k 1 }
        : i w ( e4fs_write h b 0 n )
        ? < w 0 { : i _c2 ( e4fs_close h ) ^ w } {}
        ? != w n { : i _c3 ( e4fs_close h ) ^ - 0 5 } {}
        = done + done n
        // Vary the chunk so writes start and end everywhere in a block.
        = step ? > step 60000 1021 + * step 3 7
    }
    ^ ( e4fs_close h )
}

@ main → i {
    : s img ( nurl_argv 1 )
    : s script ( nurl_argv 2 )
    ? > ( nurl_argc ) 3 {
        : String cs ( string_from ( nurl_argv 3 ) )
        ( blkfile_cut_after ( __num cs ) )
    } {}
    : i dev ( blkfile_open img T )
    ? < dev 0 { ( nurl_print `cannot open image\n` ) ^ 1 } {}
    : i vol ( e4_mount dev T )
    ? < vol 0 { ( nurl_print `mount failed: ` ) ( nurl_print_int vol ) ( nurl_print ` ` ) ( nurl_print ( e4_mount_why ) ) ( nurl_print `\n` ) ^ 1 } {}
    ( e4_set_time vol 1765000000 )
    // An unreadable script is an error, not an empty one (an empty one is
    // how the crash gate asks for a replay alone).
    : ~ String text ( string_new )
    : ~ b got F
    ?? ( read_file script ) { T t → { = text t = got T } F → {} }
    ? ! got { ( nurl_print `cannot read the script\n` ) ^ 1 } {}
    : ( Vec String ) lines ( string_split text `\n` )
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [String] lines ) {
        : String line ( vec_at [String] lines k )
        : ( Vec String ) w ( string_split line ` ` )
        : i nw ( vec_len [String] w )
        ? > nw 0 {
            : s op ( string_data ( vec_at [String] w 0 ) )
            : ~ i rc 0
            : s a1 ? > nw 1 ( string_data ( vec_at [String] w 1 ) ) ``
            ? ( nurl_str_eq op `mkdir` ) { = rc ( e4fs_mkdir vol a1 ) } {}
            ? ( nurl_str_eq op `rmdir` ) { = rc ( e4fs_rmdir vol a1 ) } {}
            ? ( nurl_str_eq op `unlink` ) { = rc ( e4fs_unlink vol a1 ) } {}
            ? ( nurl_str_eq op `rename` ) { = rc ( e4fs_rename vol a1 ( string_data ( vec_at [String] w 2 ) ) ) } {}
            ? ( nurl_str_eq op `trunc` ) { = rc ( e4fs_truncate vol a1 ( __num ( vec_at [String] w 2 ) ) ) } {}
            ? ( nurl_str_eq op `sync` ) { = rc ( e4fs_sync vol ) } {}
            ? ( nurl_str_eq op `write` ) {
                = rc ( do_write vol a1 ( __num ( vec_at [String] w 2 ) ) ( __num ( vec_at [String] w 3 ) ) ( __num ( vec_at [String] w 4 ) ) )
            } {}
            ? < rc 0 {
                ( nurl_print `ERR ` ) ( nurl_print ( string_data line ) ) ( nurl_print ` ` ) ( nurl_print_int rc ) ( nurl_print `\n` )
            } {}
            = n + n 1
        } {}
        = k + k 1
    }
    ? > ( nurl_argc ) 3 {
        ( nurl_print `DONE ` ) ( nurl_print_int n ) ( nurl_print ` (crashed, not unmounted)\n` )
        ^ 0
    } {}
    ( nurl_print `WRITES ` ) ( nurl_print_int ( blkfile_write_count ) ) ( nurl_print `\n` )
    : i u ( e4_unmount vol )
    ? < u 0 { ( nurl_print `ERR unmount ` ) ( nurl_print_int u ) ( nurl_print `\n` ) } {}
    ( nurl_print `DONE ` ) ( nurl_print_int n ) ( nurl_print `\n` )
    ^ 0
}
