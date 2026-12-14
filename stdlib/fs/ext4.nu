// stdlib/fs/ext4.nu — mounting an ext4 volume: reading and checking its
// superblock and group descriptors, loading (and replaying) its journal,
// and the table of mounted volumes the file API (`ext4fs.nu`) works on.
//
// SEVERAL VOLUMES. Each mount is its own `Ext4Vol`, named by a small
// number (its slot in the table), so a guest with `bd0` at `/www` and
// `bd1` at `/data` holds both at once. The block device under each is
// named by number too (stdlib/hal/blockdev.nu).
//
// A MOUNT IS ALL OR NOTHING. Every field is derived from the superblock
// and checked before anything else is read through it; a volume that
// fails a check is refused with the reason, never half-mounted.
$ `stdlib/core/vec.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/hal/blockdev.nu`
$ `stdlib/fs/fserr.nu`
$ `stdlib/fs/ext4core.nu`
$ `stdlib/fs/ext4jbd.nu`
$ `stdlib/fs/ext4alloc.nu`

@ e4_max_vols → i { ^ 8 }

// Slot k holds a volume's Shared word (0 = free); the table owns them.
: ~ ( Vec i ) g_e4_vols 0
: ~ b g_e4_made F

@ __e4_tab_init → v {
    ? g_e4_made { ^ } {}
    = g_e4_made T
    = g_e4_vols ( vec_zeroed [i] ( e4_max_vols ) )
}

@ e4_vol_live i id → b {
    ? | < id 0 >= id ( e4_max_vols ) { ^ F } {}
    ( __e4_tab_init )
    ^ != ( _e4_vi g_e4_vols id ) 0
}

// The volume in slot `id`; only valid while it is mounted (callers check
// e4_vol_live first).
@ e4_vol i id → *Ext4Vol { ^ ( rcbox_ptr [Ext4Vol] ( _e4_vi g_e4_vols id ) ) }

// Why the last mount failed, as a sentence for the console: a refused
// mount must say what it refused.
: ~ String g_e4_why 0
: ~ b g_e4_why_made F

@ e4_mount_why → s {
    ? ! g_e4_why_made { ^ `` } {}
    ^ ( string_data g_e4_why )
}

@ __e4_why s msg → v {
    ? ! g_e4_why_made { = g_e4_why ( string_new ) = g_e4_why_made T } {}
    ( string_clear g_e4_why )
    ( string_push_str g_e4_why msg )
}

@ __e4_fail s msg i err → i {
    ( __e4_why msg )
    ^ err
}

// Read the superblock block and derive the volume's geometry into `v`.
// 0, or a negative errno with the reason recorded.
@ __e4_read_super * Ext4Vol v → i {
    : i secs ( blk_sector_count . v dev )
    ? < secs 4 { ^ ( __e4_fail `ext4: no device, or one too small for a superblock` ( fs_enodev ) ) } {}
    // The superblock is bytes 1024..2047 whatever the block size: read
    // sectors 2 and 3 first to learn it.
    : ( Vec u ) raw ( vec_zeroed [u] 1024 )
    ? ! ( blk_read . v dev raw 0 2 2 ) { ^ ( __e4_fail `ext4: the superblock would not read` ( fs_eio ) ) } {}
    ? != ( _e4_u16 raw 56 ) 61267 { ^ ( __e4_fail `ext4: no ext2/3/4 superblock (magic 0xEF53 missing)` ( fs_einval ) ) } {}
    : i logbs ( _e4_u32 raw 24 )
    ? > logbs 6 { ^ ( __e4_fail `ext4: block size out of range` ( fs_ecorrupt ) ) } {}
    // 64 KiB blocks spell a whole-block directory record's length as 0 or
    // 65535 (it does not fit 16 bits); this driver does not decode that.
    ? == logbs 6 { ^ ( __e4_fail `ext4: 64 KiB blocks are not supported (32 KiB is the largest)` ( fs_eopnotsupp ) ) } {}
    : i bs << 1024 logbs
    = . v bs bs
    = . v bs_log + 10 logbs
    = . v spb / bs 512
    = . v sb_off ? == bs 1024 0 1024
    = . v sb_blkno ? == bs 1024 1 0
    = . v sbblk ( vec_zeroed [u] bs )
    ? ! ( blk_read . v dev . v sbblk 0 * . v sb_blkno . v spb . v spb ) { ^ ( __e4_fail `ext4: the superblock block would not read` ( fs_eio ) ) } {}

    : i rev ( _e4_sb32 v 76 )
    = . v fcompat ? >= rev 1 ( _e4_sb32 v 92 ) 0
    = . v finc ? >= rev 1 ( _e4_sb32 v 96 ) 0
    = . v fro ? >= rev 1 ( _e4_sb32 v 100 ) 0
    = . v isz ? >= rev 1 ( _e4_sb16 v 88 ) 128
    = . v first_ino ? >= rev 1 ( _e4_sb32 v 84 ) 11
    : i unknown_inc & . v finc ^^ ( _e4_inc_known ) 4294967295
    ? != unknown_inc 0 { ^ ( __e4_fail `ext4: the volume uses an incompatible feature this driver does not implement (inline_data, encrypt, casefold, meta_bg, mmp, journal_dev, …)` ( fs_eopnotsupp ) ) } {}

    : i lo ( _e4_sb32 v 4 )
    : i hi ? != 0 & . v finc ( e4_inc_64bit ) ( _e4_sb32 v 336 ) 0
    = . v nblocks | lo << hi 32
    = . v first_data ( _e4_sb32 v 20 )
    = . v bpg ( _e4_sb32 v 32 )
    = . v ipg ( _e4_sb32 v 40 )
    = . v ninodes ( _e4_sb32 v 0 )
    ? != . v first_data ? == bs 1024 1 0 { ^ ( __e4_fail `ext4: first data block does not match the block size` ( fs_ecorrupt ) ) } {}
    ? | < . v isz 128 | > . v isz bs ! ( _e4_pow2 . v isz ) { ^ ( __e4_fail `ext4: inode size out of range` ( fs_ecorrupt ) ) } {}
    ? | == . v bpg 0 > . v bpg * 8 bs { ^ ( __e4_fail `ext4: blocks per group out of range` ( fs_ecorrupt ) ) } {}
    ? != ( _e4_sb32 v 36 ) . v bpg { ^ ( __e4_fail `ext4: bigalloc (clusters bigger than blocks) is not supported` ( fs_eopnotsupp ) ) } {}
    ? | == . v ipg 0 > . v ipg * 8 bs { ^ ( __e4_fail `ext4: inodes per group out of range` ( fs_ecorrupt ) ) } {}
    ? | <= . v nblocks . v first_data > * . v nblocks . v spb secs { ^ ( __e4_fail `ext4: the volume is bigger than its device` ( fs_einval ) ) } {}
    = . v ngroups / + - . v nblocks . v first_data - . v bpg 1 . v bpg
    ? != . v ninodes * . v ngroups . v ipg { ^ ( __e4_fail `ext4: inode count does not match the group count` ( fs_ecorrupt ) ) } {}
    ? | < . v first_ino 11 > . v first_ino . v ninodes { ^ ( __e4_fail `ext4: first inode out of range` ( fs_ecorrupt ) ) } {}
    = . v desc_size ? != 0 & . v finc ( e4_inc_64bit ) ( _e4_sb16 v 254 ) 32
    ? | < . v desc_size 32 | > . v desc_size 1024 ! ( _e4_pow2 . v desc_size ) { ^ ( __e4_fail `ext4: group descriptor size out of range` ( fs_ecorrupt ) ) } {}
    ? && != 0 & . v finc ( e4_inc_64bit ) < . v desc_size 64 { ^ ( __e4_fail `ext4: 64bit needs 64-byte descriptors` ( fs_ecorrupt ) ) } {}
    = . v gdt_blk + . v first_data 1
    = . v gdt_nblk / + * . v ngroups . v desc_size - bs 1 bs
    = . v rgdt ? != 0 & . v fcompat 16 ( _e4_sb16 v 206 ) 0
    = . v log_flex ( _e4_u8 . v sbblk + . v sb_off 372 )

    = . v csum != 0 & . v fro ( e4_ro_metadata_csum )
    = . v gdtcsum && ! . v csum != 0 & . v fro ( e4_ro_gdt_csum )
    ? . v csum {
        ? != ( _e4_u8 . v sbblk + . v sb_off 373 ) 1 { ^ ( __e4_fail `ext4: unknown checksum type` ( fs_ecorrupt ) ) } {}
        ? != ( _e4_sb32 v 1020 ) ( _e4_sb_csum_calc . v sbblk . v sb_off ) { ^ ( __e4_fail `ext4: superblock checksum does not match` ( fs_ecorrupt ) ) } {}
        = . v seed ? != 0 & . v finc ( e4_inc_csum_seed ) ( _e4_sb32 v 624 ) ( _e4_crc_range 4294967295 . v sbblk + . v sb_off 104 16 )
    } {}
    = . v hashv ( _e4_u8 . v sbblk + . v sb_off 252 )
    = . v hseed ( vec_new [i] )
    : ~ i k 0
    ~ < k 4 { ( vec_push [i] . v hseed ( _e4_sb32 v + 236 * k 4 ) ) = k + k 1 }
    = . v want_extra ? != 0 & . v fro ( e4_ro_extra_isize ) ( _e4_sb16 v 350 ) 0
    ? > . v isz 128 {
        ? | > . v want_extra - . v isz 128 != 0 & . v want_extra 3 { = . v want_extra 0 } {}
        ? < . v want_extra 32 { = . v want_extra ? >= - . v isz 128 32 32 - . v isz 128 } {}
    } { = . v want_extra 0 }
    ^ 0
}

// Read the descriptor table and check every descriptor: its checksum, and
// that its bitmaps and inode table lie inside the volume.
@ __e4_read_gdt * Ext4Vol v → i {
    = . v gdt ( vec_zeroed [u] * . v gdt_nblk . v bs )
    ? ! ( e4_run_ok v . v gdt_blk . v gdt_nblk ) { ^ ( __e4_fail `ext4: descriptor table outside the volume` ( fs_ecorrupt ) ) } {}
    ? ! ( _e4_dev_read v . v gdt 0 . v gdt_blk . v gdt_nblk ) { ^ ( __e4_fail `ext4: descriptor table would not read` ( fs_eio ) ) } {}
    = . v gdt_dirty ( vec_zeroed [i] . v gdt_nblk )
    : i itb / * . v ipg . v isz . v bs
    : ~ i g 0
    ~ < g . v ngroups {
        ? ! ( _e4_gd_csum_ok v g ) { ^ ( __e4_fail `ext4: a group descriptor checksum does not match` ( fs_ecorrupt ) ) } {}
        ? ! ( e4_blk_ok v ( e4_gd_block_bitmap v g ) ) { ^ ( __e4_fail `ext4: a block bitmap is outside the volume` ( fs_ecorrupt ) ) } {}
        ? ! ( e4_blk_ok v ( e4_gd_inode_bitmap v g ) ) { ^ ( __e4_fail `ext4: an inode bitmap is outside the volume` ( fs_ecorrupt ) ) } {}
        ? ! ( e4_run_ok v ( e4_gd_inode_table v g ) itb ) { ^ ( __e4_fail `ext4: an inode table is outside the volume` ( fs_ecorrupt ) ) } {}
        ? > ( e4_gd_free_inodes v g ) . v ipg { ^ ( __e4_fail `ext4: a group claims more free inodes than it has` ( fs_ecorrupt ) ) } {}
        ? > ( e4_gd_free_blocks v g ) . v bpg { ^ ( __e4_fail `ext4: a group claims more free blocks than it has` ( fs_ecorrupt ) ) } {}
        = g + g 1
    }
    ^ 0
}

@ __e4_vol_setup * Ext4Vol v → i {
    : i r ( __e4_read_super v )
    ? < r 0 { ^ r } {}
    : i r2 ( __e4_read_gdt v )
    ? < r2 0 { ^ r2 } {}
    ( _e4_cache_init v )
    ( __e4_dcache_init v )
    ^ 0
}

// Mount the volume on block device `dev`. Returns its id (>= 0) or a
// negative errno; `e4_mount_why` then says why. `writable` false is
// honoured all the way down. A volume whose journal holds committed
// transactions is replayed first — which writes, so it needs a writable
// device even for a read-only mount (Linux does the same; refusing to
// replay would mean reading a filesystem known to be stale).
// Is block device `dev` already mounted here?
@ e4_dev_mounted i dev → b {
    ( __e4_tab_init )
    : ~ i k 0
    ~ < k ( e4_max_vols ) {
        ? && != ( _e4_vi g_e4_vols k ) 0 == . ( e4_vol k ) dev dev { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ e4_mount i dev b writable → i {
    ( __e4_tab_init )
    // Two mounts of one device would be two writers that know nothing of
    // each other: two caches, two sets of counters, one journal.
    ? ( e4_dev_mounted dev ) { ^ ( __e4_fail `ext4: the device is mounted already` ( fs_ebusy ) ) } {}
    : ~ i id 0
    ~ & < id ( e4_max_vols ) != ( _e4_vi g_e4_vols id ) 0 { = id + id 1 }
    ? >= id ( e4_max_vols ) { ^ ( __e4_fail `ext4: too many volumes mounted` ( fs_emfile ) ) } {}

    : ( Shared Ext4Vol ) vbox ( shared_zero [Ext4Vol] )
    : *Ext4Vol v ( shared_ptr [Ext4Vol] vbox )
    = . v dev dev
    = . v rw T  // the replay may write; narrowed below
    = . v scratch ( vec_new [u] )
    = . v scratch2 ( vec_new [u] )
    = . v jmap ( vec_new [i] )
    : i r ( __e4_vol_setup v )
    ? < r 0 { ^ r } {}
    = . v scratch ( vec_zeroed [u] . v bs )
    = . v scratch2 ( vec_zeroed [u] . v bs )

    : i jr ( e4_jbd_load v )
    ? < jr 0 {
        ? == jr ( fs_eopnotsupp ) { ^ ( __e4_fail `ext4: the journal uses a feature this driver does not implement (external journal device, unknown jbd2 feature)` jr ) } {}
        ^ ( __e4_fail `ext4: the journal is damaged` jr )
    } {}
    : i jd ( e4_jbd_dirty v )
    ? < jd 0 { ^ ( __e4_fail `ext4: the journal superblock would not read` jd ) } {}
    ? > jd 0 {
        ? != 0 & . v fcompat ( e4_compat_fast_commit ) { ^ ( __e4_fail `ext4: the journal needs a fast-commit replay, which this driver does not implement` ( fs_eopnotsupp ) ) } {}
        : i rr ( e4_jbd_replay v )
        ? < rr 0 { ^ ( __e4_fail `ext4: the journal replay failed` rr ) } {}
        // What was replayed may include the superblock and descriptors:
        // read the volume again from the medium.
        : i r2 ( __e4_vol_setup v )
        ? < r2 0 { ^ r2 } {}
        : i jr2 ( e4_jbd_load v )
        ? < jr2 0 { ^ ( __e4_fail `ext4: the journal is damaged` jr2 ) } {}
    } {}

    : b ro_feats != 0 & . v fro ^^ ( _e4_ro_known ) 4294967295
    = . v rw && writable ! ro_feats
    ? && writable ro_feats { ^ ( __e4_fail `ext4: the volume has a read-only-compatible feature this driver cannot keep up to date (quota, project, verity, orphan_file, …); mount it read-only` ( fs_erofs ) ) } {}
    ? && writable == 0 & . v finc ( e4_inc_extents ) { ^ ( __e4_fail `ext4: the volume has no extents feature (ext2/ext3); this driver writes extent-mapped files only — mount it read-only` ( fs_erofs ) ) } {}
    ? . v rw {
        // Like Linux: a journalled volume mounted for writing says so in
        // its superblock until it is unmounted cleanly; with the journal
        // empty after every commit, a crash leaves nothing to replay but
        // the flag tells every reader to look.
        ? . v jrnl {
            = . v finc | . v finc ( e4_inc_recover )
            ( _e4_sbput32 v 96 . v finc )
        } {}
        // Inodes a crashed writer left on the orphan list are finished
        // off: unlinked ones freed, truncated ones cut to their size.
        : i orc ( e4_orphans v )
        ? < orc 0 { ^ ( __e4_fail `ext4: the orphan list is damaged` orc ) } {}
        : i mc ( _e4_sb16 v 52 )
        ( _e4_sbput16 v 52 & + mc 1 65535 )
        : i rc ( e4_commit v )
        ? < rc 0 { ^ ( __e4_fail `ext4: could not write the superblock` rc ) } {}
    } {}
    = . v bgoal 0
    = . v igoal 0
    = . v vid id
    : b _s ( vec_set [i] g_e4_vols id ( shared_into_word [Ext4Vol] vbox ) )
    ( __e4_why `` )
    ^ id
}

// Put everything on the medium.
@ e4_sync i id → i {
    ? ! ( e4_vol_live id ) { ^ ( fs_ebadf ) } {}
    ^ ( e4_commit ( e4_vol id ) )
}

// Unmount: commit, clear the recovery flag (the volume is clean), and
// give the slot back.
@ e4_unmount i id → i {
    ? ! ( e4_vol_live id ) { ^ ( fs_ebadf ) } {}
    : *Ext4Vol v ( e4_vol id )
    : ~ i rc ( e4_commit v )
    ? && . v rw . v jrnl {
        ? == rc 0 {
            = . v finc & . v finc ^^ ( e4_inc_recover ) 4294967295
            ( _e4_sbput32 v 96 . v finc )
            = rc ( e4_commit v )
        } {}
    } {}
    : ( Shared Ext4Vol ) h ( shared_from_word [Ext4Vol] ( _e4_vi g_e4_vols id ) )
    : b _s ( vec_set [i] g_e4_vols id 0 )
    ( Shared_drop [Ext4Vol] h )
    ^ rc
}

// Drop volume `id` from the table WITHOUT writing anything: what the
// medium sees is what a power cut at this moment would leave. For crash
// tests (the device is gone, or about to be reopened as a new one).
@ e4_abandon i id → v {
    ? ! ( e4_vol_live id ) { ^ } {}
    : ( Shared Ext4Vol ) h ( shared_from_word [Ext4Vol] ( _e4_vi g_e4_vols id ) )
    : b _s ( vec_set [i] g_e4_vols id 0 )
    ( Shared_drop [Ext4Vol] h )
}

@ e4_set_time i id i epoch → v {
    ? ! ( e4_vol_live id ) { ^ } {}
    = . ( e4_vol id ) now epoch
}

@ e4_writable i id → b {
    ? ! ( e4_vol_live id ) { ^ F } {}
    ^ . ( e4_vol id ) rw
}

// Process the orphan list (s_last_orphan, linked through i_dtime): an
// inode with no links is freed whole; one with links is truncated to its
// size (it was mid-truncate when the writer stopped).
@ e4_orphans * Ext4Vol v → i {
    : ~ i ino ( _e4_sb32 v 232 )
    : ~ i steps 0
    ~ != ino 0 {
        = steps + steps 1
        ? > steps . v ninodes { ^ ( fs_ecorrupt ) } {}
        : Ext4Get g ( e4_inode_get v ino )
        ? < . g err 0 { ^ . g err } {}
        : Ext4Ino n . g n
        : i next ( e4_i32 n 20 )
        : b dir ( e4_iis_dir n )
        ? == ( e4_ilinks n ) 0 {
            : b fast_link && ( e4_iis_lnk n ) && < ( e4_isize n ) 60 == 0 & ( e4_iflags n ) ( e4_fl_extents )
            ? ! fast_link {
                : i rc ( e4_ext_truncate v n 0 T )
                ? < rc 0 { ^ rc } {}
            } {}
            : i xr ( e4_xattr_release v n )
            ? < xr 0 { ^ xr } {}
            ( e4_iset_size n 0 )
            ( e4_iput32 n 20 ( e4_dtime v ) )
            ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
            : i fr ( e4_ifree v ino dir )
            ? < fr 0 { ^ fr } {}
        } {
            : i keep >> + ( e4_isize n ) - . v bs 1 . v bs_log
            ? ! dir {
                : i rc2 ( e4_ext_truncate v n keep T )
                ? < rc2 0 { ^ rc2 } {}
                : i zt ( e4_zero_tail v n ( e4_isize n ) )
                ? < zt 0 { ^ zt } {}
            } {}
            ( e4_iput32 n 20 0 )
            ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
        }
        // The list now starts at the next one: a crash from here on
        // leaves the rest still listed.
        ( _e4_sbput32 v 232 next )
        : i c ( e4_commit v )
        ? < c 0 { ^ c } {}
        = ino next
    }
    ^ 0
}
