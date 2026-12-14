// stdlib/fs/ext4core.nu — ext4, the format: the volume, its superblock
// and group descriptors, the metadata block cache, inodes, the extent
// tree as a map from file blocks to volume blocks, and the checksums
// that guard all of them. Writing (allocation, extent insertion) is
// `ext4alloc.nu`, directories are `ext4dir.nu`, the journal is
// `ext4jbd.nu`, mounting is `ext4.nu` and the file API is `ext4fs.nu`.
//
// WHY EXT4. Unikraft Cloud hands a guest its volumes as virtio-blk
// devices holding ext4 (`vfs.fstab="bd0:/www:ext4:…"`), and every Linux
// host reads and checks ext4 with tools it already has: `mkfs.ext4`
// builds the images the tests read, `e2fsck -fn` judges what this code
// writes and `debugfs` reads it back. Those are the oracles; a filesystem
// that only its own reader can check hides its bugs until somebody's
// data is in them.
//
// HOSTILE BYTES. A volume is input. Every number read off the device is
// checked before it addresses anything: a block number against the
// volume, an inode number against the inode count, an extent header's
// counts against the room it lives in, a tree's depth against the
// format's limit and against its parent's. A structure that fails is a
// refusal (`fs_ecorrupt`), never a read past a buffer or a loop that does
// not end. The word readers below (slice_u32_le and friends) panic on an
// offset outside their buffer; every offset handed to them is computed
// from numbers already checked, so a panic there is a bug in this file,
// not something a crafted image can reach.
//
// FEATURES. Linux's contract, exactly: an `incompat` feature this code
// does not implement refuses the mount; an unknown `ro_compat` feature
// allows a read-only mount only. See `__e4_supported` for the lists.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/crc32c.nu`
$ `stdlib/hal/blockdev.nu`
$ `stdlib/fs/fserr.nu`

// ── feature bits (Linux fs/ext4/ext4.h) ─────────────────────────────

@ e4_compat_has_journal → i { ^ 4 }

@ e4_compat_dir_index → i { ^ 32 }

@ e4_compat_fast_commit → i { ^ 1024 }

@ e4_compat_orphan_file → i { ^ 4096 }

@ e4_inc_filetype → i { ^ 2 }

@ e4_inc_recover → i { ^ 4 }

@ e4_inc_journal_dev → i { ^ 8 }

@ e4_inc_meta_bg → i { ^ 16 }

@ e4_inc_extents → i { ^ 64 }

@ e4_inc_64bit → i { ^ 128 }

@ e4_inc_mmp → i { ^ 256 }

@ e4_inc_flex_bg → i { ^ 512 }

@ e4_inc_csum_seed → i { ^ 8192 }

@ e4_inc_largedir → i { ^ 16384 }

@ e4_ro_sparse_super → i { ^ 1 }

@ e4_ro_large_file → i { ^ 2 }

@ e4_ro_huge_file → i { ^ 8 }

@ e4_ro_gdt_csum → i { ^ 16 }

@ e4_ro_dir_nlink → i { ^ 32 }

@ e4_ro_extra_isize → i { ^ 64 }

@ e4_ro_metadata_csum → i { ^ 1024 }

@ e4_ro_orphan_present → i { ^ 65536 }

// incompat features a mount accepts: filetype, recover (the journal is
// replayed), extents, 64bit, flex_bg, csum_seed, largedir. Refused:
// compression, journal_dev (an external journal), meta_bg, mmp (another
// host may have it mounted), ea_inode, dirdata, inline_data, encrypt,
// casefold — each changes how bytes are found or named, and reading
// them as if it did not would answer with the wrong file.
@ _e4_inc_known → i { ^ | | | | | | 2 4 64 128 512 8192 16384 }

// ro_compat features a read-WRITE mount accepts: sparse_super,
// large_file, huge_file, gdt_csum, dir_nlink, extra_isize,
// metadata_csum. Anything else (quota, project, bigalloc, verity,
// orphan_present, shared_blocks, …) is readable but not writable here:
// writing without keeping it up to date would corrupt it.
@ _e4_ro_known → i { ^ | | | | | | 1 2 8 16 32 64 1024 }

// ── inode flags and modes ───────────────────────────────────────────

@ e4_fl_index → i { ^ 4096 }

@ e4_fl_huge_file → i { ^ 262144 }

@ e4_fl_extents → i { ^ 524288 }

@ e4_fl_ea_inode → i { ^ 2097152 }

@ e4_fl_inline_data → i { ^ 268435456 }

@ e4_fl_encrypt → i { ^ 2048 }

@ e4_fl_casefold → i { ^ 1073741824 }

@ e4_fl_verity → i { ^ 1048576 }

@ e4_s_ifmt → i { ^ 61440 }

@ e4_s_ifreg → i { ^ 32768 }

@ e4_s_ifdir → i { ^ 16384 }

@ e4_s_iflnk → i { ^ 40960 }

@ e4_root_ino → i { ^ 2 }

// The deepest extent tree the format allows (EXT4_MAX_EXTENT_DEPTH).
@ e4_max_depth → i { ^ 5 }

@ e4_ext_magic → i { ^ 62218 }  // 0xF30A

// How many blocks the metadata cache holds. 32 is 128 KiB at 4 KiB
// blocks: room for every block one operation dirties (see ext4alloc.nu)
// twice over, small enough for the 4 MiB guest the README pins.
// The metadata cache starts with this many slots, and grows only when an
// open transaction holds every one of them (e4_cache_grow).
@ e4_cache_base → i { ^ 32 }

@ e4_cache_slots * Ext4Vol v → i { ^ ( vec_len [i] . v cblk ) }

// ── the volume ──────────────────────────────────────────────────────

: Ext4Vol {
    i dev
    i vid  // this volume's id in the mount table (ext4.nu)
    b rw
    i bs  // block size in bytes
    i bs_log  // log2(bs)
    i spb  // 512-byte sectors per block
    i nblocks
    i first_data  // s_first_data_block
    i bpg  // blocks per group
    i ipg  // inodes per group
    i isz  // inode size
    i ninodes
    i ngroups
    i desc_size
    i gdt_blk  // first block of the group descriptor table
    i gdt_nblk
    i rgdt  // reserved GDT blocks (resize_inode)
    i fcompat
    i finc
    i fro
    b csum  // metadata_csum
    b gdtcsum  // gdt_csum (uninit_bg), crc16 over the descriptors
    i seed  // the metadata checksum seed
    i hashv  // directory hash version, unsigned adjustment included
    ( Vec i ) hseed  // s_hash_seed, four words
    i first_ino
    i want_extra  // s_want_extra_isize
    i log_flex
    // ── the superblock and the descriptor table, kept whole ──
    ( Vec u ) sbblk  // the block holding the superblock
    i sb_blkno
    i sb_off  // where the superblock starts inside `sbblk`
    b sb_dirty
    ( Vec u ) gdt  // gdt_nblk blocks
    ( Vec i ) gdt_dirty  // per GDT block, 1 = changed since the last commit
    // ── the metadata cache ──
    ( Vec u ) cbuf
    ( Vec i ) cblk  // -1 = empty
    ( Vec i ) cdirty
    ( Vec i ) cage
    ( Vec i ) cver  // what the slot's checksum was verified as (see e4_slot_checked), 0 = not
    ( Vec i ) cimask  // an inode-table block: which of its inodes have a verified checksum
    // ── recent path lookups (ext4fs.nu, e4_lookup) ──
    ( Vec u ) miss  // the last component a lookup did not find (ext4fs.nu)
    ( Vec String ) pc_key
    ( Vec i ) pc_val  // per entry: ino, parent, follow
    i pc_next
    // ── the data cache (file contents; see e4_data_slot) ──
    ( Vec u ) dbuf
    ( Vec i ) dblk  // -1 = empty
    ( Vec i ) dage
    i dclock
    i clock
    i clast  // the slot the last e4_cache_get answered
    i ndirty
    // ── the journal (ext4jbd.nu) ──
    b jrnl
    i jino
    ( Vec i ) jmap  // (logical, physical, length) triples
    i jlen  // usable journal blocks (s_maxlen minus fast-commit area)
    i jfirst
    i jseq  // the next transaction id
    i jinc
    i jtag  // bytes per descriptor tag
    i jseed
    b jcsum  // v2 or v3 checksums
    b jcsum3
    b j64
    // ── scratch and hints ──
    ( Vec u ) scratch  // one block, for partial-block data and the journal
    ( Vec u ) scratch2
    i bgoal  // where the next block search starts
    i igoal  // the group the next inode search starts in
    i now  // seconds since 1970, 0 = not told
    b dead  // an I/O error made the in-memory state untrustworthy
}

// ── words in a buffer ───────────────────────────────────────────────

@ _e4_u8 ( Vec u ) b i off → i { ^ # i ( vec_at [u] b off ) }

@ _e4_u16 ( Vec u ) b i off → i { ^ ( slice_u16_le ( slice_from_vec [u] b ) off ) }

@ _e4_u32 ( Vec u ) b i off → i { ^ ( slice_u32_le ( slice_from_vec [u] b ) off ) }

@ __e4_u64 ( Vec u ) b i off → i { ^ ( slice_u64_le ( slice_from_vec [u] b ) off ) }

@ _e4_put8 ( Vec u ) b i off i x → v { : b _s ( vec_set [u] b off # u & x 255 ) }

@ _e4_put16 ( Vec u ) b i off i x → v { ( slice_put_u16_le ( slice_from_vec [u] b ) off x ) }

@ _e4_put32 ( Vec u ) b i off i x → v { ( slice_put_u32_le ( slice_from_vec [u] b ) off x ) }

// Big-endian, for jbd2, whose structures are all big-endian.
@ _e4_be32 ( Vec u ) b i off → i {
    ^ | | << ( _e4_u8 b off ) 24 << ( _e4_u8 b + off 1 ) 16 | << ( _e4_u8 b + off 2 ) 8 ( _e4_u8 b + off 3 )
}

@ _e4_putbe32 ( Vec u ) b i off i x → v {
    ( _e4_put8 b off >> x 24 )
    ( _e4_put8 b + off 1 >> x 16 )
    ( _e4_put8 b + off 2 >> x 8 )
    ( _e4_put8 b + off 3 x )
}

@ _e4_zero ( Vec u ) b i off i n → v {
    : ( Slice u ) w ( slice_window [u] ( slice_from_vec [u] b ) off n )
    : ~ i k 0
    ~ < k n { ( slice_put [u] w k # u 0 ) = k + k 1 }
}

// `n` bytes from `src` at `soff` to `dst` at `doff`.
@ _e4_copy ( Vec u ) dst i doff ( Vec u ) src i soff i n → v {
    ? <= n 0 { ^ } {}
    : i _n ( slice_copy [u] ( slice_window [u] ( slice_from_vec [u] dst ) doff n ) ( slice_window [u] ( slice_from_vec [u] src ) soff n ) )
}

@ _e4_vi ( Vec i ) v i k → i { ^ ?? ( vec_get [i] v k ) { T x → x F → 0 } }

@ _e4_pow2 i n → b { ? <= n 0 { ^ F } {} ^ == & n - n 1 0 }

// ── checksums ───────────────────────────────────────────────────────

@ _e4_crc_range i crc ( Vec u ) b i off i n → i {
    ? <= n 0 { ^ crc } {}
    ^ ( crc32c_raw crc ( slice_window [u] ( slice_from_vec [u] b ) off n ) )
}

@ _e4_crc_le32 i crc i x → i { ^ ( crc32c_raw_u32 crc x ) }

@ _e4_crc_le64 i crc i x → i {
    ^ ( crc32c_raw_u32 ( crc32c_raw_u32 crc & x 4294967295 ) & >> x 32 4294967295 )
}

// CRC-16 (ANSI, reflected 0xA001), the gdt_csum checksum: Linux's
// crc16(crc, p, len), no inversion. Group descriptors are the only user
// and there are few of them, so the bitwise loop is enough.
@ __e4_crc16 i crc0 ( Vec u ) b i off i n → i {
    : ~ i crc & crc0 65535
    : ~ i k 0
    ~ < k n {
        = crc ^^ crc ( _e4_u8 b + off k )
        : ~ i j 0
        ~ < j 8 {
            = crc ? != 0 & crc 1 ^^ >> crc 1 40961 >> crc 1
            = j + j 1
        }
        = k + k 1
    }
    ^ crc
}

// ── the superblock ──────────────────────────────────────────────────

@ _e4_sb32 * Ext4Vol v i off → i { ^ ( _e4_u32 . v sbblk + . v sb_off off ) }

@ _e4_sb16 * Ext4Vol v i off → i { ^ ( _e4_u16 . v sbblk + . v sb_off off ) }

@ _e4_sbput32 * Ext4Vol v i off i x → v {
    ( _e4_put32 . v sbblk + . v sb_off off x )
    = . v sb_dirty T
}

@ _e4_sbput16 * Ext4Vol v i off i x → v {
    ( _e4_put16 . v sbblk + . v sb_off off x )
    = . v sb_dirty T
}

@ _e4_sb_csum_calc ( Vec u ) blk i off → i {
    ^ ( _e4_crc_range 4294967295 blk off 1020 )
}

// Recompute the superblock checksum in place (metadata_csum only).
@ _e4_sb_seal * Ext4Vol v → v {
    ? ! . v csum { ^ } {}
    ( _e4_put32 . v sbblk + . v sb_off 1020 ( _e4_sb_csum_calc . v sbblk . v sb_off ) )
}

@ e4_free_blocks * Ext4Vol v → i {
    : i lo ( _e4_sb32 v 12 )
    : i hi ? != 0 & . v finc ( e4_inc_64bit ) ( _e4_sb32 v 344 ) 0
    ^ | lo << hi 32
}

@ _e4_set_free_blocks * Ext4Vol v i n → v {
    ( _e4_sbput32 v 12 & n 4294967295 )
    ? != 0 & . v finc ( e4_inc_64bit ) { ( _e4_sbput32 v 344 & >> n 32 4294967295 ) } {}
}

@ e4_free_inodes * Ext4Vol v → i { ^ ( _e4_sb32 v 16 ) }

@ _e4_set_free_inodes * Ext4Vol v i n → v { ( _e4_sbput32 v 16 n ) }

// ── group descriptors ───────────────────────────────────────────────

@ _e4_gd_off * Ext4Vol v i g → i { ^ * g . v desc_size }

@ __e4_gd_lohi * Ext4Vol v i g i lo_off i hi_off i width → i {
    : i base ( _e4_gd_off v g )
    : i lo ? == width 4 ( _e4_u32 . v gdt + base lo_off ) ( _e4_u16 . v gdt + base lo_off )
    ? < . v desc_size 64 { ^ lo } {}
    : i hi ? == width 4 ( _e4_u32 . v gdt + base hi_off ) ( _e4_u16 . v gdt + base hi_off )
    ^ | lo << hi * width 8
}

@ _e4_gd_setlohi * Ext4Vol v i g i lo_off i hi_off i width i x → v {
    : i base ( _e4_gd_off v g )
    ? == width 4 {
        ( _e4_put32 . v gdt + base lo_off & x 4294967295 )
        ? >= . v desc_size 64 { ( _e4_put32 . v gdt + base hi_off & >> x 32 4294967295 ) } {}
    } {
        ( _e4_put16 . v gdt + base lo_off & x 65535 )
        ? >= . v desc_size 64 { ( _e4_put16 . v gdt + base hi_off & >> x 16 65535 ) } {}
    }
    : i gblk / base . v bs
    : b _d ( vec_set [i] . v gdt_dirty gblk 1 )
}

@ e4_gd_block_bitmap * Ext4Vol v i g → i { ^ ( __e4_gd_lohi v g 0 32 4 ) }

@ e4_gd_inode_bitmap * Ext4Vol v i g → i { ^ ( __e4_gd_lohi v g 4 36 4 ) }

@ e4_gd_inode_table * Ext4Vol v i g → i { ^ ( __e4_gd_lohi v g 8 40 4 ) }

@ e4_gd_free_blocks * Ext4Vol v i g → i { ^ ( __e4_gd_lohi v g 12 44 2 ) }

@ e4_gd_free_inodes * Ext4Vol v i g → i { ^ ( __e4_gd_lohi v g 14 46 2 ) }

@ e4_gd_used_dirs * Ext4Vol v i g → i { ^ ( __e4_gd_lohi v g 16 48 2 ) }

@ e4_gd_itable_unused * Ext4Vol v i g → i { ^ ( __e4_gd_lohi v g 28 50 2 ) }

@ e4_gd_flags * Ext4Vol v i g → i { ^ ( _e4_u16 . v gdt + ( _e4_gd_off v g ) 18 ) }

@ _e4_gd_set_free_blocks * Ext4Vol v i g i n → v { ( _e4_gd_setlohi v g 12 44 2 n ) }

@ _e4_gd_set_free_inodes * Ext4Vol v i g i n → v { ( _e4_gd_setlohi v g 14 46 2 n ) }

@ _e4_gd_set_used_dirs * Ext4Vol v i g i n → v { ( _e4_gd_setlohi v g 16 48 2 n ) }

@ _e4_gd_set_itable_unused * Ext4Vol v i g i n → v { ( _e4_gd_setlohi v g 28 50 2 n ) }

@ _e4_gd_set_flags * Ext4Vol v i g i f → v {
    : i base ( _e4_gd_off v g )
    ( _e4_put16 . v gdt + base 18 f )
    : b _d ( vec_set [i] . v gdt_dirty / base . v bs 1 )
}

@ e4_bg_inode_uninit → i { ^ 1 }

@ e4_bg_block_uninit → i { ^ 2 }

@ e4_bg_inode_zeroed → i { ^ 4 }

// The descriptor checksum, as Linux's ext4_group_desc_csum computes it:
// crc32c (low 16 bits) for metadata_csum, crc16 for gdt_csum, nothing
// otherwise.
@ __e4_gd_csum_calc * Ext4Vol v i g → i {
    : i base ( _e4_gd_off v g )
    : i ds . v desc_size
    ? . v csum {
        : ~ i c ( _e4_crc_le32 . v seed g )
        = c ( _e4_crc_range c . v gdt base 30 )
        : ( Vec u ) z ( vec_zeroed [u] 2 )
        = c ( _e4_crc_range c z 0 2 )
        ? > ds 32 { = c ( _e4_crc_range c . v gdt + base 32 - ds 32 ) } {}
        ^ & c 65535
    } {}
    ? . v gdtcsum {
        : ~ i c ( __e4_crc16 65535 . v sbblk + . v sb_off 104 16 )
        : ( Vec u ) gw ( vec_zeroed [u] 4 )
        ( _e4_put32 gw 0 g )
        = c ( __e4_crc16 c gw 0 4 )
        = c ( __e4_crc16 c . v gdt base 30 )
        ? > ds 32 { = c ( __e4_crc16 c . v gdt + base 32 - ds 32 ) } {}
        ^ c
    } {}
    ^ 0
}

@ _e4_gd_csum_ok * Ext4Vol v i g → b {
    ? ! | . v csum . v gdtcsum { ^ T } {}
    ^ == ( _e4_u16 . v gdt + ( _e4_gd_off v g ) 30 ) ( __e4_gd_csum_calc v g )
}

@ _e4_gd_seal * Ext4Vol v i g → v {
    ? ! | . v csum . v gdtcsum { ^ } {}
    ( _e4_put16 . v gdt + ( _e4_gd_off v g ) 30 ( __e4_gd_csum_calc v g ) )
}

// Bitmap checksums live in the descriptor (metadata_csum only): the low
// 16 bits always, the high 16 when the descriptor is big enough.
@ _e4_bitmap_csum * Ext4Vol v ( Vec u ) blk i nbytes → i {
    ^ ( _e4_crc_range . v seed blk 0 nbytes )
}

@ _e4_gd_set_bb_csum * Ext4Vol v i g i c → v {
    ? ! . v csum { ^ } {}
    : i base ( _e4_gd_off v g )
    ( _e4_put16 . v gdt + base 24 & c 65535 )
    ? >= . v desc_size 64 { ( _e4_put16 . v gdt + base 56 & >> c 16 65535 ) } {}
    : b _d ( vec_set [i] . v gdt_dirty / base . v bs 1 )
}

@ _e4_gd_set_ib_csum * Ext4Vol v i g i c → v {
    ? ! . v csum { ^ } {}
    : i base ( _e4_gd_off v g )
    ( _e4_put16 . v gdt + base 26 & c 65535 )
    ? >= . v desc_size 64 { ( _e4_put16 . v gdt + base 58 & >> c 16 65535 ) } {}
    : b _d ( vec_set [i] . v gdt_dirty / base . v bs 1 )
}

@ __e4_gd_bb_csum_ok * Ext4Vol v i g ( Vec u ) blk → b {
    ? ! . v csum { ^ T } {}
    : i base ( _e4_gd_off v g )
    : i c ( _e4_bitmap_csum v blk / . v bpg 8 )
    ? != ( _e4_u16 . v gdt + base 24 ) & c 65535 { ^ F } {}
    ? >= . v desc_size 64 { ^ == ( _e4_u16 . v gdt + base 56 ) & >> c 16 65535 } {}
    ^ T
}

@ __e4_gd_ib_csum_ok * Ext4Vol v i g ( Vec u ) blk → b {
    ? ! . v csum { ^ T } {}
    : i base ( _e4_gd_off v g )
    : i c ( _e4_bitmap_csum v blk / . v ipg 8 )
    ? != ( _e4_u16 . v gdt + base 26 ) & c 65535 { ^ F } {}
    ? >= . v desc_size 64 { ^ == ( _e4_u16 . v gdt + base 58 ) & >> c 16 65535 } {}
    ^ T
}

// Is block `b` one the volume has? Block 0 is never a data or metadata
// pointer (it holds the boot sector and, at 1 KiB blocks, nothing else);
// a pointer to it is a corrupt one.
@ e4_blk_ok * Ext4Vol v i b → b { ^ && > b 0 < b . v nblocks }

@ e4_run_ok * Ext4Vol v i b i n → b {
    ? ! ( e4_blk_ok v b ) { ^ F } {}
    ? <= n 0 { ^ F } {}
    ^ <= n - . v nblocks b
}

// The group a block belongs to.
@ e4_blk_group * Ext4Vol v i b → i { ^ / - b . v first_data . v bpg }

@ e4_group_first * Ext4Vol v i g → i { ^ + . v first_data * g . v bpg }

// How many blocks group `g` has: the last group is usually short.
@ e4_group_nblocks * Ext4Vol v i g → i {
    : i first ( e4_group_first v g )
    : i left - . v nblocks first
    ^ ? < left . v bpg left . v bpg
}

// Does group `g` carry a superblock backup (and so a GDT copy)?
// sparse_super: groups 0, 1 and powers of 3, 5 and 7.
@ __e4_ispow i n i b → b {
    : ~ i x b
    ~ < x n { = x * x b }
    ^ == x n
}

@ e4_group_has_super * Ext4Vol v i g → b {
    ? == g 0 { ^ T } {}
    // sparse_super2 (compat 0x200): backups only in the (at most two)
    // groups s_backup_bgs names.
    ? != 0 & . v fcompat 512 {
        ^ & != g 0 | == g ( _e4_sb32 v 588 ) == g ( _e4_sb32 v 592 )
    } {}
    ? == 0 & . v fro ( e4_ro_sparse_super ) { ^ T } {}
    ? == g 1 { ^ T } {}
    ^ | | ( __e4_ispow g 3 ) ( __e4_ispow g 5 ) ( __e4_ispow g 7 )
}

// ── the block cache ─────────────────────────────────────────────────
//
// Write-back, LRU by a monotone clock, like FAT's sector cache, but a
// DIRTY block is never evicted: it belongs to the transaction that is
// open, and only a commit (ext4jbd.nu) may put it on the medium — first
// in the journal, then in place. Data blocks never come through here;
// they go to the device directly (ordered mode).

@ _e4_cache_init * Ext4Vol v → v {
    : i n ( e4_cache_base )
    = . v cbuf ( vec_zeroed [u] * n . v bs )
    = . v cblk ( vec_new [i] )
    = . v cdirty ( vec_new [i] )
    = . v cage ( vec_new [i] )
    = . v cver ( vec_new [i] )
    = . v cimask ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        ( vec_push [i] . v cblk - 0 1 )
        ( vec_push [i] . v cdirty 0 )
        ( vec_push [i] . v cage 0 )
        ( vec_push [i] . v cver 0 )
        ( vec_push [i] . v cimask 0 )
        = k + k 1
    }
    = . v clock 0
    = . v ndirty 0
}

// Every slot belongs to the open transaction. Callers commit long before
// (at e4_dirty_high), but one operation may legitimately touch more
// metadata than the base cache holds — a cut or a conversion that frees
// blocks in many groups dirties a bitmap and a descriptor block per
// group. The cache then takes one more slot, as long as the transaction
// still fits the journal (a descriptor block per few dozen blocks, so
// half of it is a safe bound). Past that, carrying on would answer reads
// with stale bytes: the volume stops taking writes (−1), and the medium
// still holds the last commit, which is consistent.
@ e4_cache_grow * Ext4Vol v → i {
    : i n ( e4_cache_slots v )
    : i room ? > . v jlen 0 / - . v jlen . v jfirst 2 1024
    ? >= + . v ndirty 1 room { = . v dead T ^ - 0 1 } {}
    : i b . v bs
    : ~ i k 0
    ~ < k b { ( vec_push [u] . v cbuf # u 0 ) = k + k 1 }
    ( vec_push [i] . v cblk - 0 1 )
    ( vec_push [i] . v cdirty 0 )
    ( vec_push [i] . v cage 0 )
    ( vec_push [i] . v cver 0 )
    ( vec_push [i] . v cimask 0 )
    ^ n
}

@ _e4_dev_read * Ext4Vol v ( Vec u ) buf i off i blk i nblk → b {
    ? ! ( e4_run_ok v blk nblk ) {
        // Block 0 is legitimate only for the superblock's own block.
        ? | != blk 0 != nblk 1 { ^ F } {}
    } {}
    ^ ( blk_read . v dev buf off * blk . v spb * nblk . v spb )
}

@ _e4_dev_write * Ext4Vol v ( Vec u ) buf i off i blk i nblk → b {
    ? ! . v rw { ^ F } {}
    ? ! ( e4_run_ok v blk nblk ) {
        ? | != blk 0 != nblk 1 { ^ F } {}
    } {}
    ^ ( blk_write . v dev buf off * blk . v spb * nblk . v spb )
}

@ _e4_flush * Ext4Vol v → b { ^ ( blk_flush . v dev ) }

// The slot holding block `b`, loading it if it is not there; -1 when the
// device refused or every slot is held by the open transaction.
@ e4_cache_get * Ext4Vol v i blk → i {
    ? ! ( e4_blk_ok v blk ) { ^ - 0 1 } {}
    : i n ( e4_cache_slots v )
    = . v clock + . v clock 1
    // The block asked for last is the likeliest to be asked for again.
    : i last . v clast
    ? == ( _e4_vi . v cblk last ) blk {
        : b _l ( vec_set [i] . v cage last . v clock )
        ^ last
    } {}
    : ~ i k 0
    ~ < k n {
        ? == ( _e4_vi . v cblk k ) blk {
            : b _a ( vec_set [i] . v cage k . v clock )
            = . v clast k
            ^ k
        } {}
        = k + k 1
    }
    : ~ i victim - 0 1
    : ~ i best 0
    = k 0
    ~ < k n {
        ? == ( _e4_vi . v cdirty k ) 0 {
            : i a ( _e4_vi . v cage k )
            ? | < victim 0 < a best { = best a = victim k } {}
        } {}
        = k + k 1
    }
    ? < victim 0 { = victim ( e4_cache_grow v ) } {}
    ? < victim 0 { ^ - 0 1 } {}
    ? ! ( _e4_dev_read v . v cbuf * victim . v bs blk 1 ) {
        : b _e ( vec_set [i] . v cblk victim - 0 1 )
        : b _g ( vec_set [i] . v cage victim 0 )
        ^ - 0 1
    } {}
    : b _l ( vec_set [i] . v cblk victim blk )
    : b _g2 ( vec_set [i] . v cage victim . v clock )
    = . v clast victim
    : b _cv ( vec_set [i] . v cver victim 0 )
    : b _cm ( vec_set [i] . v cimask victim 0 )
    ^ victim
}

// A block about to be overwritten whole: no read, just a zeroed slot.
@ e4_cache_new * Ext4Vol v i blk → i {
    ? ! ( e4_blk_ok v blk ) { ^ - 0 1 } {}
    : i n ( e4_cache_slots v )
    : ~ i k 0
    : ~ i slot - 0 1
    ~ < k n {
        ? == ( _e4_vi . v cblk k ) blk { = slot k } {}
        = k + k 1
    }
    ? < slot 0 {
        = k 0
        : ~ i best 0
        ~ < k n {
            ? == ( _e4_vi . v cdirty k ) 0 {
                : i a ( _e4_vi . v cage k )
                ? | < slot 0 < a best { = best a = slot k } {}
            } {}
            = k + k 1
        }
    } {}
    ? < slot 0 { = slot ( e4_cache_grow v ) } {}
    ? < slot 0 { ^ - 0 1 } {}
    ( _e4_zero . v cbuf * slot . v bs . v bs )
    = . v clock + . v clock 1
    : b _l ( vec_set [i] . v cblk slot blk )
    : b _g ( vec_set [i] . v cage slot . v clock )
    : b _cv ( vec_set [i] . v cver slot 0 )
    : b _cm ( vec_set [i] . v cimask slot 0 )
    ^ slot
}

@ e4_slot_off * Ext4Vol v i slot → i { ^ * slot . v bs }

// ── the data cache ──────────────────────────────────────────────────
//
// File contents, read-only and clean: a small LRU of blocks so that a
// server answering the same small file again does not ask the device
// each time (what a page cache does for Linux). Every write of a data
// block goes to the device AND drops the cached copy; a freed or newly
// allocated block is dropped too, so the cache can never answer with
// bytes the medium no longer holds. Runs longer than e4_data_run_max go
// straight to the caller's buffer: streaming a big file must not flush
// the small ones.
@ e4_data_slots → i { ^ 64 }

@ e4_data_run_max → i { ^ 16 }

// Every change to a directory (a name added, removed or repointed) and
// every rollback forgets the recent lookups: a cached answer must never
// outlive the directory record it came from.
@ e4_lookups_forget * Ext4Vol v → v {
    : i n ( vec_len [String] . v pc_key )
    : ~ i k 0
    ~ < k n { ( string_clear ( vec_at [String] . v pc_key k ) ) = k + k 1 }
}

@ __e4_dcache_init * Ext4Vol v → v {
    = . v pc_key ( vec_new [String] )
    = . v miss ( vec_new [u] )
    = . v pc_val ( vec_zeroed [i] * 32 3 )
    : ~ i q 0
    ~ < q 32 { ( vec_push [String] . v pc_key ( string_new ) ) = q + q 1 }
    = . v pc_next 0
    : i n ( e4_data_slots )
    = . v dbuf ( vec_zeroed [u] * n . v bs )
    = . v dblk ( vec_new [i] )
    = . v dage ( vec_zeroed [i] n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] . v dblk - 0 1 ) = k + k 1 }
    = . v dclock 0
}

// The data-cache slot holding block `blk`, read in if need be; -1 when
// the device refused.
@ e4_data_slot * Ext4Vol v i blk → i {
    : i n ( e4_data_slots )
    = . v dclock + . v dclock 1
    : ~ i k 0
    : ~ i victim 0
    : ~ i best - 0 1
    ~ < k n {
        : i b ( _e4_vi . v dblk k )
        ? == b blk { : b _a ( vec_set [i] . v dage k . v dclock ) ^ k } {}
        : i a ( _e4_vi . v dage k )
        ? | < best 0 < a best { = best a = victim k } {}
        = k + k 1
    }
    : b _e ( vec_set [i] . v dblk victim - 0 1 )
    ? ! ( _e4_dev_read v . v dbuf * victim . v bs blk 1 ) { ^ - 0 1 } {}
    : b _l ( vec_set [i] . v dblk victim blk )
    : b _g ( vec_set [i] . v dage victim . v dclock )
    ^ victim
}

// Drop any cached copy of `n` blocks from `blk`.
@ e4_data_forget * Ext4Vol v i blk i n → v {
    : i slots ( e4_data_slots )
    : ~ i k 0
    ~ < k slots {
        : i b ( _e4_vi . v dblk k )
        ? && >= b blk < b + blk n {
            : b _a ( vec_set [i] . v dblk k - 0 1 )
            : b _g ( vec_set [i] . v dage k 0 )
        } {}
        = k + k 1
    }
}

// A block's checksum is verified when the block comes off the medium,
// not on every lookup through it: the slot remembers WHAT it was verified
// as — a kind (1 directory leaf, 2 index node, 3 extent node) and the
// inode whose seed was used — so the same block reached as something
// else, or through another inode (a crafted volume can do both), is
// checked again. The cache clears the mark whenever the slot is filled
// from the medium; the driver's own writes reseal and keep it.
@ e4_slot_checked * Ext4Vol v i slot i kind i ino → b {
    ^ == ( _e4_vi . v cver slot ) + << kind 40 ino
}

@ e4_slot_mark * Ext4Vol v i slot i kind i ino → v {
    : b _s ( vec_set [i] . v cver slot + << kind 40 ino )
}

// How many dirty blocks an operation may leave before the next operation
// boundary commits them: half the cache, so one more operation (which
// dirties far fewer than that) always fits.
@ e4_dirty_high → i { ^ / ( e4_cache_base ) 2 }

// Mark a slot changed: it now belongs to the open transaction.
@ e4_cache_dirty * Ext4Vol v i slot → v {
    ? == ( _e4_vi . v cdirty slot ) 0 {
        : b _d ( vec_set [i] . v cdirty slot 1 )
        = . v ndirty + . v ndirty 1
    } {}
}

// Forget any cached copy of `blk` (it was freed, or is being written as
// data). A dirty copy is dropped from the transaction too: the block is
// no longer metadata, and journaling it would replay stale bytes over
// whatever the block holds next.
@ e4_cache_forget * Ext4Vol v i blk → v {
    : i n ( e4_cache_slots v )
    : ~ i k 0
    ~ < k n {
        ? == ( _e4_vi . v cblk k ) blk {
            ? != ( _e4_vi . v cdirty k ) 0 { = . v ndirty - . v ndirty 1 } {}
            : b _a ( vec_set [i] . v cblk k - 0 1 )
            : b _b ( vec_set [i] . v cdirty k 0 )
            : b _c ( vec_set [i] . v cage k 0 )
            : b _v ( vec_set [i] . v cver k 0 )
            : b _m ( vec_set [i] . v cimask k 0 )
        } {}
        = k + k 1
    }
}

@ e4_c32 * Ext4Vol v i slot i off → i { ^ ( _e4_u32 . v cbuf + * slot . v bs off ) }

@ e4_c16 * Ext4Vol v i slot i off → i { ^ ( _e4_u16 . v cbuf + * slot . v bs off ) }

@ e4_c8 * Ext4Vol v i slot i off → i { ^ ( _e4_u8 . v cbuf + * slot . v bs off ) }

@ e4_cput32 * Ext4Vol v i slot i off i x → v { ( _e4_put32 . v cbuf + * slot . v bs off x ) }

@ e4_cput16 * Ext4Vol v i slot i off i x → v { ( _e4_put16 . v cbuf + * slot . v bs off x ) }

@ e4_cput8 * Ext4Vol v i slot i off i x → v { ( _e4_put8 . v cbuf + * slot . v bs off x ) }

// ── inodes ──────────────────────────────────────────────────────────
//
// An inode is copied out of its table block into an `Ext4Ino`, worked on
// there, and written back with `e4_inode_put`, which reseals its
// checksum. The copy is what keeps a half-changed inode from being
// visible to a reader of the same table block in the middle of an update.

: Ext4Ino {
    i ino
    ( Vec u ) raw
}

@ e4_ino_ok * Ext4Vol v i ino → b { ^ && >= ino 1 <= ino . v ninodes }

// Where inode `ino` lives: its table block (0 when the number or the
// block is outside the volume) and the byte inside that block.
@ __e4_ino_blk * Ext4Vol v i ino → i {
    ? ! ( e4_ino_ok v ino ) { ^ 0 } {}
    : i g / - ino 1 . v ipg
    : i byte * % - ino 1 . v ipg . v isz
    : i blk + ( e4_gd_inode_table v g ) / byte . v bs
    ^ ? ( e4_blk_ok v blk ) blk 0
}

@ __e4_ino_off * Ext4Vol v i ino → i { ^ % * % - ino 1 . v ipg . v isz . v bs }

@ e4_i16 Ext4Ino n i off → i { ^ ( _e4_u16 . n raw off ) }

@ e4_i32 Ext4Ino n i off → i { ^ ( _e4_u32 . n raw off ) }

@ e4_iput16 Ext4Ino n i off i x → v { ( _e4_put16 . n raw off x ) }

@ e4_iput32 Ext4Ino n i off i x → v { ( _e4_put32 . n raw off x ) }

@ e4_imode Ext4Ino n → i { ^ ( e4_i16 n 0 ) }

@ e4_iflags Ext4Ino n → i { ^ ( e4_i32 n 32 ) }

@ e4_ilinks Ext4Ino n → i { ^ ( e4_i16 n 26 ) }

@ e4_igen Ext4Ino n → i { ^ ( e4_i32 n 100 ) }

@ e4_isize Ext4Ino n → i { ^ | ( e4_i32 n 4 ) << ( e4_i32 n 108 ) 32 }

@ e4_iset_size Ext4Ino n i sz → v {
    ( e4_iput32 n 4 & sz 4294967295 )
    ( e4_iput32 n 108 & >> sz 32 4294967295 )
}

@ e4_imtime Ext4Ino n → i { ^ ( e4_i32 n 16 ) }

@ e4_iis_dir Ext4Ino n → b { ^ == & ( e4_imode n ) ( e4_s_ifmt ) ( e4_s_ifdir ) }

@ e4_iis_reg Ext4Ino n → b { ^ == & ( e4_imode n ) ( e4_s_ifmt ) ( e4_s_ifreg ) }

@ e4_iis_lnk Ext4Ino n → b { ^ == & ( e4_imode n ) ( e4_s_ifmt ) ( e4_s_iflnk ) }

@ e4_ifile_acl Ext4Ino n → i { ^ | ( e4_i32 n 104 ) << ( e4_i16 n 118 ) 32 }

// i_blocks in 512-byte units, whatever the inode stores them in.
@ e4_iblocks * Ext4Vol v Ext4Ino n → i {
    : i lo ( e4_i32 n 28 )
    : i hi ? != 0 & . v fro ( e4_ro_huge_file ) ( e4_i16 n 116 ) 0
    : i raw | lo << hi 32
    ? != 0 & ( e4_iflags n ) ( e4_fl_huge_file ) { ^ * raw . v spb } {}
    ^ raw
}

// Store i_blocks (given in 512-byte units). A count that needs more than
// 32 bits needs huge_file; the file system refuses the growth that would
// need it otherwise (ext4alloc.nu checks before allocating).
@ e4_iset_blocks * Ext4Vol v Ext4Ino n i sectors → v {
    : i fl ( e4_iflags n )
    ? != 0 & fl ( e4_fl_huge_file ) {
        : i fsb / sectors . v spb
        ( e4_iput32 n 28 & fsb 4294967295 )
        ( e4_iput16 n 116 & >> fsb 32 65535 )
        ^
    } {}
    ( e4_iput32 n 28 & sectors 4294967295 )
    ? != 0 & . v fro ( e4_ro_huge_file ) { ( e4_iput16 n 116 & >> sectors 32 65535 ) } {}
}

@ e4_iextra Ext4Ino n → i {
    ? <= ( vec_len [u] . n raw ) 128 { ^ 0 } {}
    ^ ( e4_i16 n 128 )
}

// Does the inode carry i_checksum_hi (at 0x82)?
@ __e4_has_csum_hi Ext4Ino n → b {
    ? <= ( vec_len [u] . n raw ) 128 { ^ F } {}
    ^ >= ( e4_iextra n ) 4
}

// The per-inode checksum seed: crc32c(seed, ino, generation).
@ e4_iseed * Ext4Vol v i ino i gen → i {
    ^ ( _e4_crc_le32 ( _e4_crc_le32 . v seed ino ) gen )
}

@ __e4_inode_csum_calc * Ext4Vol v Ext4Ino n → i {
    : i sz ( vec_len [u] . n raw )
    : i hi ( __has_hi_csum n )
    : i saved_lo ( e4_i16 n 124 )
    : i saved_hi ? != hi 0 ( e4_i16 n 130 ) 0
    ( e4_iput16 n 124 0 )
    ? != hi 0 { ( e4_iput16 n 130 0 ) } {}
    : i c ( _e4_crc_range ( e4_iseed v . n ino ( e4_igen n ) ) . n raw 0 sz )
    ( e4_iput16 n 124 saved_lo )
    ? != hi 0 { ( e4_iput16 n 130 saved_hi ) } {}
    ^ c
}

@ __has_hi_csum Ext4Ino n → i { ^ ? ( __e4_has_csum_hi n ) 1 0 }

@ e4_inode_csum_ok * Ext4Vol v Ext4Ino n → b {
    ? ! . v csum { ^ T } {}
    : i c ( __e4_inode_csum_calc v n )
    ? ( __e4_has_csum_hi n ) { ^ == | ( e4_i16 n 124 ) << ( e4_i16 n 130 ) 16 c } {}
    ^ == ( e4_i16 n 124 ) & c 65535
}

@ e4_inode_seal * Ext4Vol v Ext4Ino n → v {
    ? ! . v csum { ^ } {}
    : i c ( __e4_inode_csum_calc v n )
    ( e4_iput16 n 124 & c 65535 )
    ? ( __e4_has_csum_hi n ) { ( e4_iput16 n 130 & >> c 16 65535 ) } {}
}

// Read inode `ino`. `err` < 0 on failure: the number is outside the
// volume, its table block would not read, or its checksum is wrong.
: Ext4Get {
    Ext4Ino n
    i err
}

@ e4_inode_get * Ext4Vol v i ino → Ext4Get {
    : i iblk ( __e4_ino_blk v ino )
    ? == iblk 0 { ^ @ Ext4Get { @ Ext4Ino { 0 ( vec_new [u] ) } ( fs_ecorrupt ) } } {}
    : i ioff ( __e4_ino_off v ino )
    : i slot ( e4_cache_get v iblk )
    ? < slot 0 { ^ @ Ext4Get { @ Ext4Ino { 0 ( vec_new [u] ) } ( fs_eio ) } } {}
    : ( Vec u ) raw ( vec_zeroed [u] . v isz )
    ( _e4_copy raw 0 . v cbuf + ( e4_slot_off v slot ) ioff . v isz )
    : Ext4Ino n @ Ext4Ino { ino raw }
    // The extra fields must fit in the inode they claim to extend.
    ? > . v isz 128 {
        : i ex ( e4_iextra n )
        ? | > ex - . v isz 128 != 0 & ex 3 { ^ @ Ext4Get { n ( fs_ecorrupt ) } } {}
    } {}
    // Checked once per stay in the cache: the slot remembers which of its
    // inodes passed (at most 64 a block; past that every read checks).
    : i bit / ioff . v isz
    : b remembered && < bit 64 != 0 & ( _e4_vi . v cimask slot ) << 1 bit
    ? ! remembered {
        ? ! ( e4_inode_csum_ok v n ) { ^ @ Ext4Get { n ( fs_ecorrupt ) } } {}
        ? < bit 64 { : b _m ( vec_set [i] . v cimask slot | ( _e4_vi . v cimask slot ) << 1 bit ) } {}
    } {}
    ^ @ Ext4Get { n 0 }
}

// Write an inode back into its table block (in the cache, dirty).
@ e4_inode_put * Ext4Vol v Ext4Ino n → b {
    : i iblk ( __e4_ino_blk v . n ino )
    ? == iblk 0 { ^ F } {}
    : i ioff ( __e4_ino_off v . n ino )
    : i slot ( e4_cache_get v iblk )
    ? < slot 0 { ^ F } {}
    ( e4_inode_seal v n )
    ( _e4_copy . v cbuf + ( e4_slot_off v slot ) ioff . n raw 0 . v isz )
    ( e4_cache_dirty v slot )
    : i bit / ioff . v isz
    ? < bit 64 { : b _m ( vec_set [i] . v cimask slot | ( _e4_vi . v cimask slot ) << 1 bit ) } {}
    ^ T
}

// ── the extent tree, read side ──────────────────────────────────────
//
// A node is 12 bytes of header (magic, entries, max, depth) and 12-byte
// entries: an index (first logical block, child block) above the leaves,
// an extent (first logical block, length, first physical block) in them.
// The root lives in the inode's i_block (60 bytes, four entries); every
// other node is a block with a 4-byte checksum tail after its `max`
// entries.

: E4Map {
    i pblk  // 0 = a hole
    i len  // blocks from the asked one with the same answer
    b unwritten  // allocated but never written: reads as zeros
    i err
}

@ __e4_map_err i e → E4Map { ^ @ E4Map { 0 0 F e } }

// Check a node header in `buf` at `off`, `room` bytes of entries after
// it. Returns the entry count, or -1.
@ _e4_eh_check ( Vec u ) buf i off i room i want_depth → i {
    ? != ( _e4_u16 buf off ) ( e4_ext_magic ) { ^ - 0 1 } {}
    : i ent ( _e4_u16 buf + off 2 )
    : i max ( _e4_u16 buf + off 4 )
    : i dep ( _e4_u16 buf + off 6 )
    ? > * max 12 room { ^ - 0 1 } {}
    ? > ent max { ^ - 0 1 } {}
    ? >= want_depth 0 { ? != dep want_depth { ^ - 0 1 } {} } {}
    ? > dep ( e4_max_depth ) { ^ - 0 1 } {}
    ^ ent
}

@ _e4_ext_tail_ok * Ext4Vol v i slot i iseed i ino → b {
    ? ! . v csum { ^ T } {}
    ? ( e4_slot_checked v slot 3 ino ) { ^ T } {}
    : i max ( e4_c16 v slot 4 )
    : i at + 12 * max 12
    ? > + at 4 . v bs { ^ F } {}
    : i c ( _e4_crc_range iseed . v cbuf ( e4_slot_off v slot ) at )
    ? != ( e4_c32 v slot at ) c { ^ F } {}
    ( e4_slot_mark v slot 3 ino )
    ^ T
}

// Map logical block `lblk` of inode `n`.
@ e4_bmap * Ext4Vol v Ext4Ino n i lblk → E4Map {
    : i fl ( e4_iflags n )
    ? == 0 & fl ( e4_fl_extents ) { ^ ( __e4_bmap_indirect v n lblk ) } {}
    : i iseed ( e4_iseed v . n ino ( e4_igen n ) )
    // The root, inside the inode.
    : i rent ( _e4_eh_check . n raw 40 48 - 0 1 )
    ? < rent 0 { ^ ( __e4_map_err ( fs_ecorrupt ) ) } {}
    : ~ i depth ( _e4_u16 . n raw 46 )
    : ~ b in_inode T
    : ~ i slot - 0 1
    : ~ i ent rent
    : ~ i next_start - 0 1  // the first logical block past this subtree, -1 = none
    ~ > depth 0 {
        // The last index whose first block is <= lblk.
        : ~ i pick - 0 1
        : ~ i k 0
        : ~ i prev - 0 1
        ~ < k ent {
            : i eoff + 12 * k 12
            : i first ? in_inode ( _e4_u32 . n raw + 40 eoff ) ( e4_c32 v slot eoff )
            // Index entries must be in strictly increasing order: a
            // crafted node that is not could send two lookups for one
            // block to different children.
            ? <= first prev { ^ ( __e4_map_err ( fs_ecorrupt ) ) } {}
            = prev first
            ? <= first lblk { = pick k } { ? < next_start 0 { = next_start first } { ? < first next_start { = next_start first } {} } }
            = k + k 1
        }
        ? < pick 0 {
            // Before the first index: a hole up to where it starts.
            ? == ent 0 { ^ @ E4Map { 0 4294967296 F 0 } } {}
            : i first0 ? in_inode ( _e4_u32 . n raw 52 ) ( e4_c32 v slot 12 )
            ^ @ E4Map { 0 - first0 lblk F 0 }
        } {}
        : i poff + 12 * pick 12
        : i lo ? in_inode ( _e4_u32 . n raw + 40 + poff 4 ) ( e4_c32 v slot + poff 4 )
        : i hi ? in_inode ( _e4_u16 . n raw + 40 + poff 8 ) ( e4_c16 v slot + poff 8 )
        : i child | lo << hi 32
        ? ! ( e4_blk_ok v child ) { ^ ( __e4_map_err ( fs_ecorrupt ) ) } {}
        = slot ( e4_cache_get v child )
        ? < slot 0 { ^ ( __e4_map_err ( fs_eio ) ) } {}
        = in_inode F
        = depth - depth 1
        = ent ( _e4_eh_check . v cbuf ( e4_slot_off v slot ) - . v bs 12 depth )
        ? < ent 0 { ^ ( __e4_map_err ( fs_ecorrupt ) ) } {}
        ? ! ( _e4_ext_tail_ok v slot iseed . n ino ) { ^ ( __e4_map_err ( fs_ecorrupt ) ) } {}
    }
    // A leaf: find the extent holding lblk, or the gap it falls in.
    : ~ i k 0
    : ~ i prev_end - 0 1
    : ~ i gap_end next_start
    ~ < k ent {
        : i eoff + 12 * k 12
        : i first ? in_inode ( _e4_u32 . n raw + 40 eoff ) ( e4_c32 v slot eoff )
        : i rawlen ? in_inode ( _e4_u16 . n raw + 40 + eoff 4 ) ( e4_c16 v slot + eoff 4 )
        : i shi ? in_inode ( _e4_u16 . n raw + 40 + eoff 6 ) ( e4_c16 v slot + eoff 6 )
        : i slo ? in_inode ( _e4_u32 . n raw + 40 + eoff 8 ) ( e4_c32 v slot + eoff 8 )
        : b unw > rawlen 32768
        : i len ? unw - rawlen 32768 rawlen
        ? == len 0 { ^ ( __e4_map_err ( fs_ecorrupt ) ) } {}
        ? < first prev_end { ^ ( __e4_map_err ( fs_ecorrupt ) ) } {}
        = prev_end + first len
        : i start | slo << shi 32
        ? ! ( e4_run_ok v start len ) { ^ ( __e4_map_err ( fs_ecorrupt ) ) } {}
        ? && <= first lblk < lblk + first len {
            ^ @ E4Map { + start - lblk first - + first len lblk unw 0 }
        } {}
        ? > first lblk {
            ? | < gap_end 0 < first gap_end { = gap_end first } {}
            = k ent
        } { = k + k 1 }
    }
    ? < gap_end 0 { ^ @ E4Map { 0 4294967296 F 0 } } {}
    ? <= gap_end lblk { ^ @ E4Map { 0 1 F 0 } } {}
    ^ @ E4Map { 0 - gap_end lblk F 0 }
}

// ext2/ext3-style block maps: 12 direct pointers, then single, double
// and triple indirect blocks. Read only — files this code creates are
// always extent-mapped.
@ __e4_bmap_indirect * Ext4Vol v Ext4Ino n i lblk → E4Map {
    ? < lblk 0 { ^ ( __e4_map_err ( fs_einval ) ) } {}
    : i per / . v bs 4
    ? < lblk 12 {
        : i p ( _e4_u32 . n raw + 40 * lblk 4 )
        ? == p 0 { ^ @ E4Map { 0 1 F 0 } } {}
        ? ! ( e4_blk_ok v p ) { ^ ( __e4_map_err ( fs_ecorrupt ) ) } {}
        ^ @ E4Map { p 1 F 0 }
    } {}
    : ~ i rel - lblk 12
    : ~ i level 1
    : ~ i span per
    ~ & <= level 3 >= rel span {
        = rel - rel span
        = level + level 1
        = span * span per
    }
    ? > level 3 { ^ @ E4Map { 0 1 F 0 } } {}
    : ~ i blk ( _e4_u32 . n raw + 40 * + 11 level 4 )
    : ~ i lv level
    ~ > lv 0 {
        ? == blk 0 { ^ @ E4Map { 0 1 F 0 } } {}
        ? ! ( e4_blk_ok v blk ) { ^ ( __e4_map_err ( fs_ecorrupt ) ) } {}
        : i slot ( e4_cache_get v blk )
        ? < slot 0 { ^ ( __e4_map_err ( fs_eio ) ) } {}
        = span / span per
        : i idx / rel span
        = rel % rel span
        = blk ( e4_c32 v slot * idx 4 )
        = lv - lv 1
    }
    ? == blk 0 { ^ @ E4Map { 0 1 F 0 } } {}
    ? ! ( e4_blk_ok v blk ) { ^ ( __e4_map_err ( fs_ecorrupt ) ) } {}
    ^ @ E4Map { blk 1 F 0 }
}

// Does inode `n` describe content this code knows how to find? Inline
// data, encryption, verity and EA inodes are refused per file (the
// volume-level feature checks catch most of them first).
@ e4_inode_readable Ext4Ino n → b {
    : i fl ( e4_iflags n )
    ? != 0 & fl ( e4_fl_inline_data ) { ^ F } {}
    ? != 0 & fl ( e4_fl_encrypt ) { ^ F } {}
    ? != 0 & fl ( e4_fl_verity ) { ^ F } {}
    ? != 0 & fl ( e4_fl_casefold ) { ^ F } {}
    ^ T
}

// ── directory hashing (Linux fs/ext4/hash.c) ────────────────────────
//
// An indexed directory finds a name by its hash. The three hashes, in a
// signed and an unsigned flavour each (how the bytes above 0x7F are
// widened, which depends on the machine that made the volume and is
// recorded in the superblock's s_flags).

@ __e4_m32 i x → i { ^ & x 4294967295 }

@ __e4_rol i x i s → i { ^ ( __e4_m32 | << x s >> ( __e4_m32 x ) - 32 s ) }

@ __e4_hbyte ( Vec u ) name i k b signed_ → i {
    : i c ( _e4_u8 name k )
    ? && signed_ >= c 128 { ^ - c 256 } {}
    ^ c
}

@ __e4_str2hashbuf ( Vec u ) name i off i len0 ( Vec i ) buf i num0 b signed_ → v {
    ( vec_clear [i] buf )
    : ~ i pad | len0 << len0 8
    = pad ( __e4_m32 | pad << pad 16 )
    : ~ i val pad
    : ~ i len len0
    : ~ i num num0
    ? > len * num 4 { = len * num 4 } {}
    : ~ i k 0
    ~ < k len {
        = val ( __e4_m32 + ( __e4_hbyte name + off k signed_ ) << val 8 )
        ? == % k 4 3 {
            ( vec_push [i] buf val )
            = val pad
            = num - num 1
        } {}
        = k + k 1
    }
    = num - num 1
    ? >= num 0 { ( vec_push [i] buf val ) } {}
    = num - num 1
    ~ >= num 0 { ( vec_push [i] buf pad ) = num - num 1 }
}

@ __e4_hmd4_f i x i y i z → i { ^ ^^ z & x ^^ y z }

@ __e4_hmd4_g i x i y i z → i { ^ + & x y & ^^ x y z }

@ __e4_hmd4_h i x i y i z → i { ^ ^^ ^^ x y z }

@ __e4_half_md4 ( Vec i ) st ( Vec i ) in → v {
    : ~ i a ( _e4_vi st 0 )
    : ~ i b ( _e4_vi st 1 )
    : ~ i c ( _e4_vi st 2 )
    : ~ i d ( _e4_vi st 3 )
    : i k2 1518500249  // 013240474631
    : i k3 1859775393  // 015666365641
    // Round 1
    = a ( __e4_rol + + a ( __e4_hmd4_f b c d ) ( _e4_vi in 0 ) 3 )
    = d ( __e4_rol + + d ( __e4_hmd4_f a b c ) ( _e4_vi in 1 ) 7 )
    = c ( __e4_rol + + c ( __e4_hmd4_f d a b ) ( _e4_vi in 2 ) 11 )
    = b ( __e4_rol + + b ( __e4_hmd4_f c d a ) ( _e4_vi in 3 ) 19 )
    = a ( __e4_rol + + a ( __e4_hmd4_f b c d ) ( _e4_vi in 4 ) 3 )
    = d ( __e4_rol + + d ( __e4_hmd4_f a b c ) ( _e4_vi in 5 ) 7 )
    = c ( __e4_rol + + c ( __e4_hmd4_f d a b ) ( _e4_vi in 6 ) 11 )
    = b ( __e4_rol + + b ( __e4_hmd4_f c d a ) ( _e4_vi in 7 ) 19 )
    // Round 2
    = a ( __e4_rol + + a ( __e4_hmd4_g b c d ) + ( _e4_vi in 1 ) k2 3 )
    = d ( __e4_rol + + d ( __e4_hmd4_g a b c ) + ( _e4_vi in 3 ) k2 5 )
    = c ( __e4_rol + + c ( __e4_hmd4_g d a b ) + ( _e4_vi in 5 ) k2 9 )
    = b ( __e4_rol + + b ( __e4_hmd4_g c d a ) + ( _e4_vi in 7 ) k2 13 )
    = a ( __e4_rol + + a ( __e4_hmd4_g b c d ) + ( _e4_vi in 0 ) k2 3 )
    = d ( __e4_rol + + d ( __e4_hmd4_g a b c ) + ( _e4_vi in 2 ) k2 5 )
    = c ( __e4_rol + + c ( __e4_hmd4_g d a b ) + ( _e4_vi in 4 ) k2 9 )
    = b ( __e4_rol + + b ( __e4_hmd4_g c d a ) + ( _e4_vi in 6 ) k2 13 )
    // Round 3
    = a ( __e4_rol + + a ( __e4_hmd4_h b c d ) + ( _e4_vi in 3 ) k3 3 )
    = d ( __e4_rol + + d ( __e4_hmd4_h a b c ) + ( _e4_vi in 7 ) k3 9 )
    = c ( __e4_rol + + c ( __e4_hmd4_h d a b ) + ( _e4_vi in 2 ) k3 11 )
    = b ( __e4_rol + + b ( __e4_hmd4_h c d a ) + ( _e4_vi in 6 ) k3 15 )
    = a ( __e4_rol + + a ( __e4_hmd4_h b c d ) + ( _e4_vi in 1 ) k3 3 )
    = d ( __e4_rol + + d ( __e4_hmd4_h a b c ) + ( _e4_vi in 5 ) k3 9 )
    = c ( __e4_rol + + c ( __e4_hmd4_h d a b ) + ( _e4_vi in 0 ) k3 11 )
    = b ( __e4_rol + + b ( __e4_hmd4_h c d a ) + ( _e4_vi in 4 ) k3 15 )
    : b _a ( vec_set [i] st 0 ( __e4_m32 + ( _e4_vi st 0 ) a ) )
    : b _b ( vec_set [i] st 1 ( __e4_m32 + ( _e4_vi st 1 ) b ) )
    : b _c ( vec_set [i] st 2 ( __e4_m32 + ( _e4_vi st 2 ) c ) )
    : b _d ( vec_set [i] st 3 ( __e4_m32 + ( _e4_vi st 3 ) d ) )
}

@ __e4_tea ( Vec i ) st ( Vec i ) in → v {
    : ~ i sum 0
    : ~ i b0 ( _e4_vi st 0 )
    : ~ i b1 ( _e4_vi st 1 )
    : i a ( _e4_vi in 0 )
    : i b ( _e4_vi in 1 )
    : i c ( _e4_vi in 2 )
    : i d ( _e4_vi in 3 )
    : ~ i n 16
    ~ > n 0 {
        = sum ( __e4_m32 + sum 2654435769 )  // 0x9E3779B9
        = b0 ( __e4_m32 + b0 ^^ ^^ + << b1 4 a + b1 sum + >> b1 5 b )
        = b1 ( __e4_m32 + b1 ^^ ^^ + << b0 4 c + b0 sum + >> b0 5 d )
        = n - n 1
    }
    : b _a ( vec_set [i] st 0 ( __e4_m32 + ( _e4_vi st 0 ) b0 ) )
    : b _b ( vec_set [i] st 1 ( __e4_m32 + ( _e4_vi st 1 ) b1 ) )
}

@ __e4_dx_hack ( Vec u ) name i off i len b signed_ → i {
    : ~ i h0 312737325  // 0x12a3fe2d
    : ~ i h1 934013177  // 0x37abe8f9
    : ~ i k 0
    ~ < k len {
        : i c ( __e4_hbyte name + off k signed_ )
        : ~ i h ( __e4_m32 + h1 ^^ h0 * c 7152373 )
        ? != 0 & h 2147483648 { = h ( __e4_m32 - h 2147483647 ) } {}
        = h1 h0
        = h0 h
        = k + k 1
    }
    ^ ( __e4_m32 << h0 1 )
}

// The directory hash of `len` bytes of `name` at `off`, as stored in an
// htree (the major hash; bit 0 cleared). `hv` is the version with the
// unsigned adjustment applied (0..5). -1 for a version this code does
// not know (siphash, which only casefolded directories use).
@ e4_dirhash * Ext4Vol v ( Vec u ) name i off i len i hv → i {
    : ( Vec i ) st ( vec_new [i] )
    ( vec_push [i] st 1732584193 )  // 0x67452301
    ( vec_push [i] st 4023233417 )  // 0xefcdab89
    ( vec_push [i] st 2562383102 )  // 0x98badcfe
    ( vec_push [i] st 271733878 )  // 0x10325476
    : b seeded | | | != ( _e4_vi . v hseed 0 ) 0 != ( _e4_vi . v hseed 1 ) 0 != ( _e4_vi . v hseed 2 ) 0 != ( _e4_vi . v hseed 3 ) 0
    ? seeded {
        : ~ i k 0
        ~ < k 4 { : b _s ( vec_set [i] st k ( _e4_vi . v hseed k ) ) = k + k 1 }
    } {}
    : ~ i h 0
    ? | == hv 0 == hv 3 {
        = h ( __e4_dx_hack name off len == hv 0 )
    } {
        ? | == hv 1 == hv 4 {
            : ( Vec i ) in ( vec_new [i] )
            : ~ i p 0
            : ~ i left len
            ~ > left 0 {
                ( __e4_str2hashbuf name + off p left in 8 == hv 1 )
                ( __e4_half_md4 st in )
                = left - left 32
                = p + p 32
            }
            = h ( _e4_vi st 1 )
        } {
            ? | == hv 2 == hv 5 {
                : ( Vec i ) in ( vec_new [i] )
                : ~ i p 0
                : ~ i left len
                ~ > left 0 {
                    ( __e4_str2hashbuf name + off p left in 4 == hv 2 )
                    ( __e4_tea st in )
                    = left - left 16
                    = p + p 16
                }
                = h ( _e4_vi st 0 )
            } { ^ - 0 1 }
        }
    }
    = h & h 4294967294
    ? == h 4294967294 { = h 4294967292 } {}  // (EOF_32BIT << 1) → (EOF_32BIT - 1) << 1
    ^ h
}
