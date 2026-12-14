// stdlib/fs/ext4fmt.nu — making an ext4 volume: what `mkfs.ext4` does,
// for the volumes a guest is handed blank (a fresh Unikraft Cloud volume
// is `uninitialized`; `disk=format` asks for one) and for building
// images on a host.
//
// THE LAYOUT is a plain one every ext4 reader takes: 1 KiB blocks under
// 64 MiB (so a small volume's journal is 1 MiB, not 4), 4 KiB above;
// groups of 8 × block-size blocks, each with its own bitmaps and inode
// table right after its superblock and descriptor copies (no flex_bg);
// 256-byte inodes, one per 4 KiB (1 KiB blocks) or 16 KiB of volume;
// sparse superblock backups; a journal sized as e2fsprogs sizes it;
// `/` and `/lost+found`. Features: has_journal, dir_index, filetype,
// extents, 64bit, sparse_super, large_file, huge_file, dir_nlink,
// extra_isize, metadata_csum — what `mkfs.ext4` enables, less the ones
// this driver does not write (flex_bg placement, resize_inode,
// ext_attr's block format, orphan_file).
//
// Groups past the first are left INODE_UNINIT, as mkfs leaves them: their
// inode tables are not zeroed (that is what `bg_itable_unused` says),
// which keeps formatting a large volume to the few blocks per group it
// must write. The journal IS zeroed, and starts at a random sequence
// number: a previous filesystem's journal blocks on a reused device must
// never pass for this one's.
//
// The result is checked by `e2fsck -fn` in tools/ext4_gate.sh.
$ `stdlib/core/vec.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/random.nu`
$ `stdlib/hal/blockdev.nu`
$ `stdlib/fs/fserr.nu`
$ `stdlib/fs/ext4core.nu`
$ `stdlib/fs/ext4alloc.nu`
$ `stdlib/fs/ext4jbd.nu`

@ e4fmt_min_bytes → i { ^ 2097152 }  // 2 MiB: room for the metadata and a little data

// e2fsprogs' ext2fs_default_journal_size, in blocks; 0 = no journal.
@ __e4f_journal_blocks i nblocks → i {
    ? < nblocks 2048 { ^ 0 } {}
    ? < nblocks 32768 { ^ 1024 } {}
    ? < nblocks 262144 { ^ 4096 } {}
    ? < nblocks 524288 { ^ 8192 } {}
    ? < nblocks 4194304 { ^ 16384 } {}
    ^ 32768
}

@ __e4f_round_up i x i m → i { ^ * / + x - m 1 m m }

// Per group: where its metadata goes. `meta` = superblock + GDT copy
// (0 in a group without a backup).
@ __e4f_meta * Ext4Vol v i g → i {
    ? ( e4_group_has_super v g ) { ^ + 1 . v gdt_nblk } {}
    ^ 0
}

@ __e4f_bb * Ext4Vol v i g → i { ^ + ( e4_group_first v g ) ( __e4f_meta v g ) }

@ __e4f_itb * Ext4Vol v → i { ^ / * . v ipg . v isz . v bs }

@ __e4f_data0 * Ext4Vol v i g → i { ^ + + ( __e4f_bb v g ) 2 ( __e4f_itb v ) }

@ __e4f_write * Ext4Vol v ( Vec u ) b i blk → b { ^ ( __e4_dev_write v b 0 blk 1 ) }

// Write `n` zero blocks from `blk`, 64 at a time.
@ __e4f_zero_run * Ext4Vol v i blk i n → b {
    : ( Vec u ) z ( vec_zeroed [u] * 64 . v bs )
    : ~ i k 0
    ~ < k n {
        : i c ? < - n k 64 - n k 64
        ? ! ( __e4_dev_write v z 0 + blk k c ) { ^ F } {}
        = k + k c
    }
    ^ T
}

// Format block device `dev` as ext4, the whole of it. 0, or -errno. The
// volume is NOT mounted afterwards.
@ e4_format i dev s label → i {
    : i secs ( blk_sector_count dev )
    : i total * secs 512
    ? < total ( e4fmt_min_bytes ) { ^ ( fs_enospc ) } {}
    : ( Shared Ext4Vol ) vbox ( shared_zero [Ext4Vol] )
    : *Ext4Vol v ( shared_ptr [Ext4Vol] vbox )
    = . v dev dev
    = . v rw T
    = . v bs ? < total 67108864 1024 4096
    = . v bs_log ? == . v bs 1024 10 12
    = . v spb / . v bs 512
    = . v first_data ? == . v bs 1024 1 0
    = . v isz 256
    = . v desc_size 64
    = . v bpg * 8 . v bs
    = . v fro ( e4_ro_sparse_super )  // e4_group_has_super reads it
    : ~ i nblocks / total . v bs
    ? > nblocks 4294967295 { = nblocks 4294967295 } {}
    = . v nblocks nblocks
    : ~ i ngroups / + - nblocks . v first_data - . v bpg 1 . v bpg
    = . v ngroups ngroups
    = . v gdt_nblk / + * ngroups 64 - . v bs 1 . v bs
    // Inodes: one per ratio bytes, a whole number of table blocks and of
    // bitmap bytes per group.
    : i ratio ? == . v bs 1024 4096 16384
    : i per_blk / . v bs . v isz
    : ~ i ipg / + / * nblocks . v bs ratio - ngroups 1 ngroups
    = ipg ( __e4f_round_up ? < ipg 16 16 ipg ( __e4f_round_up per_blk 8 ) )
    ? > ipg * . v bs 8 { = ipg * . v bs 8 } {}
    = . v ipg ipg
    // A last group too small for its own metadata is dropped.
    : i last_n - - nblocks . v first_data * - ngroups 1 . v bpg
    : i last_need + + + ( __e4f_meta v - ngroups 1 ) 2 ( __e4f_itb v ) 16
    ? < last_n last_need {
        ? == ngroups 1 { ^ ( fs_enospc ) } {}
        = nblocks - nblocks last_n
        = ngroups - ngroups 1
        = . v nblocks nblocks
        = . v ngroups ngroups
        = . v gdt_nblk / + * ngroups 64 - . v bs 1 . v bs
    } {}
    = . v ninodes * ipg ngroups
    = . v gdt_blk + . v first_data 1
    = . v first_ino 11
    = . v csum T
    = . v finc | | ( e4_inc_filetype ) ( e4_inc_extents ) ( e4_inc_64bit )
    = . v fro | | | | | | ( e4_ro_sparse_super ) ( e4_ro_large_file ) ( e4_ro_huge_file ) ( e4_ro_dir_nlink ) ( e4_ro_extra_isize ) ( e4_ro_metadata_csum ) 0
    : i jblocks ( __e4f_journal_blocks nblocks )
    = . v fcompat | ( e4_compat_dir_index ) ? > jblocks 0 ( e4_compat_has_journal ) 0
    : ( Vec u ) uuid ( rand_bytes 16 )
    : ( Vec u ) hseed ( rand_bytes 16 )
    : ( Vec u ) jseqb ( rand_bytes 4 )
    = . v seed ( __e4_crc_range 4294967295 uuid 0 16 )
    = . v gdt ( vec_zeroed [u] * . v gdt_nblk . v bs )
    = . v gdt_dirty ( vec_zeroed [i] . v gdt_nblk )
    = . v sb_off ? == . v bs 1024 0 1024
    = . v sb_blkno ? == . v bs 1024 1 0
    = . v sbblk ( vec_zeroed [u] . v bs )
    = . v scratch ( vec_zeroed [u] . v bs )
    = . v scratch2 ( vec_zeroed [u] . v bs )
    = . v jmap ( vec_new [i] )
    = . v hseed ( vec_new [i] )
    ( __e4_cache_init v )
    : i itb ( __e4f_itb v )
    : i now & ( __e4f_now ) 4294967295

    // ── where things go in group 0's data area ──
    : i d0 ( __e4f_data0 v 0 )
    : i root_blk d0
    : i lf_n / 16384 . v bs
    : i lf_blk + d0 1
    : ~ i jstart + lf_blk lf_n
    : i g0_end + ( e4_group_first v 0 ) ( e4_group_nblocks v 0 )
    // The journal in runs, one per group's data area, at most four
    // (the inode's own extent root).
    : ( Vec i ) jruns ( vec_new [i] )  // (start, len) pairs
    : ~ i jleft jblocks
    : ~ i g 0
    : ~ i at jstart
    ~ & > jleft 0 < g ngroups {
        : i gend + ( e4_group_first v g ) ( e4_group_nblocks v g )
        : i room - gend at
        ? > room 0 {
            : i take ? < room jleft ? < room 32768 room 32768 ? < jleft 32768 jleft 32768
            ( vec_push [i] jruns at )
            ( vec_push [i] jruns take )
            = jleft - jleft take
        } {}
        = g + g 1
        ? < g ngroups { = at ( __e4f_data0 v g ) } {}
    }
    ? | > jleft 0 > ( vec_len [i] jruns ) 8 { ^ ( fs_enospc ) } {}
    ? < g0_end + jstart 1 { ^ ( fs_enospc ) } {}

    // ── bitmaps and counters, group by group ──
    : ( Vec u ) bm ( vec_zeroed [u] . v bs )
    : ~ i free_total 0
    = g 0
    ~ < g ngroups {
        : i gfirst ( e4_group_first v g )
        : i gn ( e4_group_nblocks v g )
        ( __e4_zero bm 0 . v bs )
        : i used0 + + ( __e4f_meta v g ) 2 itb
        : ~ i k 0
        ~ < k used0 { ( __e4f_setbit bm k ) = k + k 1 }
        // Group 0 also holds `/`, `/lost+found` and the journal's start.
        ? == g 0 {
            = k - root_blk gfirst
            ~ < k - jstart gfirst { ( __e4f_setbit bm k ) = k + k 1 }
        } {}
        : i nr / ( vec_len [i] jruns ) 2
        : ~ i r 0
        ~ < r nr {
            : i rs ( __e4_vi jruns * r 2 )
            : i rl ( __e4_vi jruns + * r 2 1 )
            ? && >= rs gfirst < rs + gfirst gn {
                = k - rs gfirst
                ~ < k - + rs rl gfirst { ( __e4f_setbit bm k ) = k + k 1 }
            } {}
            = r + r 1
        }
        = k gn
        ~ < k * . v bs 8 { ( __e4f_setbit bm k ) = k + k 1 }
        : ~ i free 0
        = k 0
        ~ < k gn { ? ! ( __e4f_bit bm k ) { = free + free 1 } {} = k + k 1 }
        = free_total + free_total free
        : i bbb ( __e4f_bb v g )
        ? ! ( __e4f_write v bm bbb ) { ^ ( fs_eio ) } {}
        ( __e4_gd_setlohi v g 0 32 4 bbb )
        ( __e4_gd_setlohi v g 4 36 4 + bbb 1 )
        ( __e4_gd_setlohi v g 8 40 4 + bbb 2 )
        ( __e4_gd_set_free_blocks v g free )
        ( __e4_gd_set_bb_csum v g ( __e4_bitmap_csum v bm / . v bpg 8 ) )
        // Inode bitmap: group 0 has the reserved inodes and lost+found.
        ( __e4_zero bm 0 . v bs )
        : i iused ? == g 0 11 0
        = k 0
        ~ < k iused { ( __e4f_setbit bm k ) = k + k 1 }
        = k ipg
        ~ < k * . v bs 8 { ( __e4f_setbit bm k ) = k + k 1 }
        ? ! ( __e4f_write v bm + bbb 1 ) { ^ ( fs_eio ) } {}
        ( __e4_gd_set_ib_csum v g ( __e4_bitmap_csum v bm / ipg 8 ) )
        ( __e4_gd_set_free_inodes v g - ipg iused )
        ( __e4_gd_set_used_dirs v g ? == g 0 2 0 )
        ( __e4_gd_set_itable_unused v g - ipg iused )
        ( __e4_gd_set_flags v g ? == g 0 ( e4_bg_inode_zeroed ) ( e4_bg_inode_uninit ) )
        = g + g 1
    }
    // Group 0's inode table is zeroed whole: the reserved inodes live in
    // it and e2fsck reads every inode up to bg_itable_unused.
    ? ! ( __e4f_zero_run v + ( __e4f_bb v 0 ) 2 itb ) { ^ ( fs_eio ) } {}

    // ── the superblock ──
    : i so . v sb_off
    : ( Vec u ) sb . v sbblk
    ( __e4_put32 sb so . v ninodes )
    ( __e4_put32 sb + so 4 & nblocks 4294967295 )
    ( __e4_put32 sb + so 336 >> nblocks 32 )
    ( __e4_put32 sb + so 12 & free_total 4294967295 )
    ( __e4_put32 sb + so 344 >> free_total 32 )
    ( __e4_put32 sb + so 16 - . v ninodes 11 )
    ( __e4_put32 sb + so 20 . v first_data )
    ( __e4_put32 sb + so 24 - . v bs_log 10 )
    ( __e4_put32 sb + so 28 - . v bs_log 10 )
    ( __e4_put32 sb + so 32 . v bpg )
    ( __e4_put32 sb + so 36 . v bpg )
    ( __e4_put32 sb + so 40 ipg )
    ( __e4_put32 sb + so 44 0 )  // mtime
    ( __e4_put32 sb + so 48 now )  // wtime
    ( __e4_put16 sb + so 52 0 )
    ( __e4_put16 sb + so 54 65535 )  // max mount count: never forced
    ( __e4_put16 sb + so 56 61267 )
    ( __e4_put16 sb + so 58 1 )  // clean
    ( __e4_put16 sb + so 60 1 )  // errors: continue
    ( __e4_put32 sb + so 64 now )  // lastcheck
    ( __e4_put32 sb + so 76 1 )  // dynamic revision
    ( __e4_put32 sb + so 84 11 )
    ( __e4_put16 sb + so 88 . v isz )
    ( __e4_put32 sb + so 92 . v fcompat )
    ( __e4_put32 sb + so 96 . v finc )
    ( __e4_put32 sb + so 100 . v fro )
    ( __e4_copy sb + so 104 uuid 0 16 )
    : ( Slice u ) lv ( slice_of_str label )
    : i ll ? < ( slice_len [u] lv ) 16 ( slice_len [u] lv ) 16
    : ~ i k 0
    ~ < k ll { ( __e4_put8 sb + + so 120 k # i ( slice_at [u] lv k ) ) = k + k 1 }
    ( __e4_put32 sb + so 224 ? > jblocks 0 8 0 )
    ( __e4_copy sb + so 236 hseed 0 16 )
    ( __e4_put8 sb + so 252 1 )  // half_md4
    ( __e4_put8 sb + so 253 ? > jblocks 0 1 0 )  // journal backup: in s_jnl_blocks
    ( __e4_put16 sb + so 254 64 )
    ( __e4_put32 sb + so 264 now )  // mkfs time
    ( __e4_put16 sb + so 348 32 )  // min extra isize
    ( __e4_put16 sb + so 350 32 )  // want extra isize
    ( __e4_put32 sb + so 352 2 )  // unsigned directory hash
    ( __e4_put8 sb + so 373 1 )  // crc32c
    = . v want_extra 32
    = . v now now
    = . v hashv 1
    : ~ i q 0
    ~ < q 4 { ( vec_push [i] . v hseed ( __e4_u32 hseed * q 4 ) ) = q + q 1 }

    // ── the root directory, lost+found and the journal inode ──
    : i rc1 ( __e4f_dirs v root_blk lf_blk lf_n now )
    ? < rc1 0 { ^ rc1 } {}
    ? > jblocks 0 {
        : i rc2 ( __e4f_journal v jruns jblocks uuid ( __e4_u32 jseqb 0 ) now )
        ? < rc2 0 { ^ rc2 } {}
    } {}
    // The inode tables were written through the cache: put them out.
    : ~ i c 0
    ~ < c ( e4_cache_slots ) {
        ? != ( __e4_vi . v cdirty c ) 0 {
            ? ! ( __e4_dev_write v . v cbuf ( e4_slot_off v c ) ( __e4_vi . v cblk c ) 1 ) { ^ ( fs_eio ) } {}
        } {}
        = c + c 1
    }

    // ── descriptors and superblock, primary and backups ──
    = g 0
    ~ < g ngroups { ( __e4_gd_seal v g ) = g + g 1 }
    = g 0
    ~ < g ngroups {
        ? ( e4_group_has_super v g ) {
            : i gb ( e4_group_first v g )
            ( __e4_put16 sb + so 90 g )  // s_block_group_nr
            ( __e4_sb_seal v )
            ? == g 0 {
                ? ! ( __e4_dev_write v sb 0 . v sb_blkno 1 ) { ^ ( fs_eio ) } {}
            } {
                // A backup's block holds just the superblock, at offset 0
                // (at 1 KiB blocks the primary's block does too).
                ( __e4_zero . v scratch 0 . v bs )
                ( __e4_copy . v scratch 0 sb so 1024 )
                ? ! ( __e4_dev_write v . v scratch 0 gb 1 ) { ^ ( fs_eio ) } {}
            }
            ? ! ( __e4_dev_write v . v gdt 0 + gb 1 . v gdt_nblk ) { ^ ( fs_eio ) } {}
        } {}
        = g + g 1
    }
    ( __e4_put16 sb + so 90 0 )
    ? ! ( __e4_flush v ) { ^ ( fs_eio ) } {}
    ^ 0
}

: ~ i g_e4f_now 0

// The clock to stamp a new volume with (seconds since 1970; 0 = not
// known, which ext4 records as is).
@ e4_format_set_time i t → v { = g_e4f_now t }

@ __e4f_now → i { ^ g_e4f_now }

@ __e4f_setbit ( Vec u ) b i k → v {
    ( __e4_put8 b >> k 3 | ( __e4_u8 b >> k 3 ) << 1 & k 7 )
}

@ __e4f_bit ( Vec u ) b i k → b { ^ != 0 & ( __e4_u8 b >> k 3 ) << 1 & k 7 }

// `/` (inode 2) and `/lost+found` (inode 11), each a directory written
// whole: their blocks, their inodes.
@ __e4f_dirs * Ext4Vol v i root_blk i lf_blk i lf_n i now → i {
    : ( Vec u ) b ( vec_zeroed [u] . v bs )
    : i limit - . v bs 12
    // `/`: `.`, `..`, `lost+found`.
    : Ext4Ino root ( e4_inode_fresh v 2 16877 )  // 040755
    : i rseed ( e4_iseed v 2 ( e4_igen root ) )
    ( __e4f_dent b 0 2 12 `.` 2 )
    ( __e4f_dent b 12 2 12 `..` 2 )
    ( __e4f_dent b 24 11 - limit 24 `lost+found` 2 )
    ( __e4f_dtail v b rseed )
    ? ! ( __e4f_write v b root_blk ) { ^ ( fs_eio ) } {}
    ( e4_iput16 root 26 3 )
    : i r1 ( e4_ext_insert v root 0 root_blk 1 F )
    ? < r1 0 { ^ r1 } {}
    ( e4_iset_size root . v bs )
    ( e4_iset_blocks v root . v spb )
    ? ! ( e4_inode_put v root ) { ^ ( fs_eio ) } {}
    // `/lost+found`: `.`, `..`, then empty blocks for e2fsck to link into.
    : Ext4Ino lf ( e4_inode_fresh v 11 16832 )  // 040700
    : i lseed ( e4_iseed v 11 ( e4_igen lf ) )
    ( __e4_zero b 0 . v bs )
    ( __e4f_dent b 0 11 12 `.` 2 )
    ( __e4f_dent b 12 2 - limit 12 `..` 2 )
    ( __e4f_dtail v b lseed )
    ? ! ( __e4f_write v b lf_blk ) { ^ ( fs_eio ) } {}
    : ~ i k 1
    ~ < k lf_n {
        ( __e4_zero b 0 . v bs )
        ( __e4_put16 b 4 limit )
        ( __e4f_dtail v b lseed )
        ? ! ( __e4f_write v b + lf_blk k ) { ^ ( fs_eio ) } {}
        = k + k 1
    }
    ( e4_iput16 lf 26 2 )
    : i r2 ( e4_ext_insert v lf 0 lf_blk lf_n F )
    ? < r2 0 { ^ r2 } {}
    ( e4_iset_size lf * lf_n . v bs )
    ( e4_iset_blocks v lf * lf_n . v spb )
    ? ! ( e4_inode_put v lf ) { ^ ( fs_eio ) } {}
    ^ 0
}

@ __e4f_dent ( Vec u ) b i off i ino i rl s name i ft → v {
    : ( Slice u ) nv ( slice_of_str name )
    : i nl ( slice_len [u] nv )
    ( __e4_put32 b off ino )
    ( __e4_put16 b + off 4 rl )
    ( __e4_put8 b + off 6 nl )
    ( __e4_put8 b + off 7 ft )
    : ~ i k 0
    ~ < k nl { ( __e4_put8 b + + off 8 k # i ( slice_at [u] nv k ) ) = k + k 1 }
}

@ __e4f_dtail * Ext4Vol v ( Vec u ) b i iseed → v {
    : i t - . v bs 12
    ( __e4_put32 b t 0 )
    ( __e4_put16 b + t 4 12 )
    ( __e4_put8 b + t 6 0 )
    ( __e4_put8 b + t 7 222 )
    ( __e4_put32 b + t 8 ( __e4_crc_range iseed b 0 t ) )
}

// The journal: inode 8 over `jruns`, every block zeroed, then its
// superblock (jbd2 v2, no optional features: this driver writes the
// plainest log every reader replays).
@ __e4f_journal * Ext4Vol v ( Vec i ) jruns i jblocks ( Vec u ) uuid i seq i now → i {
    : Ext4Ino j ( e4_inode_fresh v 8 33152 )  // 0100600
    : i nr / ( vec_len [i] jruns ) 2
    : ~ i lb 0
    : ~ i r 0
    ~ < r nr {
        : i rs ( __e4_vi jruns * r 2 )
        : i rl ( __e4_vi jruns + * r 2 1 )
        ? ! ( __e4f_zero_run v rs rl ) { ^ ( fs_eio ) } {}
        : i rc ( e4_ext_insert v j lb rs rl F )
        ? < rc 0 { ^ rc } {}
        = lb + lb rl
        = r + r 1
    }
    ( e4_iset_size j * jblocks . v bs )
    ( e4_iset_blocks v j * jblocks . v spb )
    ? ! ( e4_inode_put v j ) { ^ ( fs_eio ) } {}
    // The superblock keeps a copy of the journal inode's block map.
    : ~ i k 0
    ~ < k 15 { ( __e4_put32 . v sbblk + + . v sb_off 268 * k 4 ( e4_i32 j + 40 * k 4 ) ) = k + k 1 }
    ( __e4_put32 . v sbblk + . v sb_off 328 0 )
    ( __e4_put32 . v sbblk + . v sb_off 332 ( e4_i32 j 4 ) )
    // The journal superblock.
    : ( Vec u ) b ( vec_zeroed [u] . v bs )
    ( __e4_putbe32 b 0 ( jbd_magic ) )
    ( __e4_putbe32 b 4 ( jbd_sb_v2 ) )
    ( __e4_putbe32 b 12 . v bs )
    ( __e4_putbe32 b 16 jblocks )
    ( __e4_putbe32 b 20 1 )
    ( __e4_putbe32 b 24 ? == seq 0 1 seq )
    ( __e4_putbe32 b 28 0 )
    ( __e4_copy b 48 uuid 0 16 )
    ( __e4_putbe32 b 64 1 )  // one user: this filesystem
    ( __e4_copy b 256 uuid 0 16 )
    ? ! ( __e4f_write v b ( __e4_vi jruns 0 ) ) { ^ ( fs_eio ) } {}
    ^ 0
}
