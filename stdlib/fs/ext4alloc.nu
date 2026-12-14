// stdlib/fs/ext4alloc.nu — ext4, the write side of the format: block and
// inode bitmaps, allocating and freeing, and the extent tree as a thing
// that grows (inserting extents, splitting full nodes, growing the tree a
// level) and shrinks (truncation).
//
// EVERY CHANGE IS IN THE CACHE until `e4_commit` (ext4jbd.nu) journals
// and checkpoints it: bitmaps, descriptors, the superblock's counters,
// inode tables and tree blocks are all metadata. Counters move together
// — a block marked in a bitmap is subtracted from its group's free count
// and from the superblock's in the same call — so any commit point sees
// a volume `e2fsck` calls consistent.
//
// UNINITIALISED GROUPS (uninit_bg / metadata_csum). A group flagged
// BLOCK_UNINIT has no block bitmap on the medium yet: the first
// allocation there builds it (every block the group's own metadata and
// any other group's bitmaps and tables occupy, plus the padding past the
// group's end) before using it. INODE_UNINIT likewise, with a zeroed
// inode bitmap, and `bg_itable_unused` moves down as inodes are handed
// out past it.
//
// WHAT A WRITABLE MOUNT NEEDS: the `extents` feature. Files are always
// extent-mapped; a block-mapped file (one an ext3 tool wrote) is
// converted to extents the first time it is written or truncated, which
// is a change e2fsck accepts on a volume with the feature. A volume
// without it (ext2, ext3) mounts read-only.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/fs/fserr.nu`
$ `stdlib/fs/ext4core.nu`
$ `stdlib/fs/ext4jbd.nu`

// ── bitmaps ─────────────────────────────────────────────────────────

@ __e4_bit_get * Ext4Vol v i slot i k → b {
    ^ != 0 & ( e4_c8 v slot >> k 3 ) << 1 & k 7
}

@ __e4_bit_set * Ext4Vol v i slot i k b on → v {
    : i byte ( e4_c8 v slot >> k 3 )
    : i m << 1 & k 7
    ( e4_cput8 v slot >> k 3 ? on | byte m & byte ^^ m 255 )
}

// Set every bit from `from` to the end of the block (the padding Linux
// marks past a group's last block or inode).
@ __e4_bits_pad * Ext4Vol v i slot i from → v {
    : ~ i k from
    : i end * . v bs 8
    ~ < k end { ( __e4_bit_set v slot k T ) = k + k 1 }
}

// Is cache slot `blk` already present (no load)?
@ __e4_cached * Ext4Vol v i blk → b {
    : ~ i k 0
    ~ < k ( e4_cache_slots v ) {
        ? == ( _e4_vi . v cblk k ) blk { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ __e4_mark_range * Ext4Vol v i slot i gfirst i gn i start i n → v {
    : ~ i b start
    ~ < b + start n {
        ? && >= b gfirst < b + gfirst gn { ( __e4_bit_set v slot - b gfirst T ) } {}
        = b + b 1
    }
}

// Build the block bitmap of a BLOCK_UNINIT group into `slot`.
@ __e4_bb_build * Ext4Vol v i g i slot → v {
    : i first ( e4_group_first v g )
    : i gn ( e4_group_nblocks v g )
    ? ( e4_group_has_super v g ) {
        ( __e4_mark_range v slot first gn first + + 1 . v gdt_nblk . v rgdt )
    } {}
    : i itb / * . v ipg . v isz . v bs
    : ~ i h 0
    ~ < h . v ngroups {
        ( __e4_mark_range v slot first gn ( e4_gd_block_bitmap v h ) 1 )
        ( __e4_mark_range v slot first gn ( e4_gd_inode_bitmap v h ) 1 )
        ( __e4_mark_range v slot first gn ( e4_gd_inode_table v h ) itb )
        = h + h 1
    }
    ( __e4_bits_pad v slot gn )
}

// The block bitmap of group `g`, ready to change: loaded and checked, or
// built when the group has none yet. -errno on failure.
@ __e4_bb_slot * Ext4Vol v i g → i {
    : i bb ( e4_gd_block_bitmap v g )
    : i fl ( e4_gd_flags v g )
    ? && | . v csum . v gdtcsum != 0 & fl ( e4_bg_block_uninit ) {
        : i slot ( e4_cache_new v bb )
        ? < slot 0 { ^ ( fs_eio ) } {}
        ( __e4_bb_build v g slot )
        ( e4_cache_dirty v slot )
        ( _e4_gd_set_flags v g & fl ^^ ( e4_bg_block_uninit ) 65535 )
        ( _e4_gd_set_bb_csum v g ( _e4_bitmap_csum v . v cbuf / . v bpg 8 ) )
        ( __e4_bb_reseal v g slot )
        ^ slot
    } {}
    : b fresh ! ( __e4_cached v bb )
    : i slot ( e4_cache_get v bb )
    ? < slot 0 { ^ ( fs_eio ) } {}
    ? fresh {
        // A bitmap that fails its check leaves the cache: a retry reads
        // it again and is refused again, never trusting it unchecked.
        ? ! ( __e4_bb_csum_slot_ok v g slot ) { ( e4_cache_forget v bb ) ^ ( fs_ecorrupt ) } {}
    } {}
    ^ slot
}

@ __e4_slot_crc * Ext4Vol v i slot i nbytes → i {
    ^ ( _e4_crc_range . v seed . v cbuf ( e4_slot_off v slot ) nbytes )
}

@ __e4_bb_csum_slot_ok * Ext4Vol v i g i slot → b {
    ? ! . v csum { ^ T } {}
    : i base ( _e4_gd_off v g )
    : i c ( __e4_slot_crc v slot / . v bpg 8 )
    ? != ( _e4_u16 . v gdt + base 24 ) & c 65535 { ^ F } {}
    ? >= . v desc_size 64 { ^ == ( _e4_u16 . v gdt + base 56 ) & >> c 16 65535 } {}
    ^ T
}

@ __e4_ib_csum_slot_ok * Ext4Vol v i g i slot → b {
    ? ! . v csum { ^ T } {}
    : i base ( _e4_gd_off v g )
    : i c ( __e4_slot_crc v slot / . v ipg 8 )
    ? != ( _e4_u16 . v gdt + base 26 ) & c 65535 { ^ F } {}
    ? >= . v desc_size 64 { ^ == ( _e4_u16 . v gdt + base 58 ) & >> c 16 65535 } {}
    ^ T
}

@ __e4_bb_reseal * Ext4Vol v i g i slot → v {
    ? ! . v csum { ^ } {}
    ( _e4_gd_set_bb_csum v g ( __e4_slot_crc v slot / . v bpg 8 ) )
}

@ __e4_ib_reseal * Ext4Vol v i g i slot → v {
    ? ! . v csum { ^ } {}
    ( _e4_gd_set_ib_csum v g ( __e4_slot_crc v slot / . v ipg 8 ) )
}

@ __e4_ib_slot * Ext4Vol v i g → i {
    : i ib ( e4_gd_inode_bitmap v g )
    : i fl ( e4_gd_flags v g )
    ? && | . v csum . v gdtcsum != 0 & fl ( e4_bg_inode_uninit ) {
        : i slot ( e4_cache_new v ib )
        ? < slot 0 { ^ ( fs_eio ) } {}
        ( __e4_bits_pad v slot . v ipg )
        ( e4_cache_dirty v slot )
        ( _e4_gd_set_flags v g & fl ^^ ( e4_bg_inode_uninit ) 65535 )
        ( __e4_ib_reseal v g slot )
        ^ slot
    } {}
    : b fresh ! ( __e4_cached v ib )
    : i slot ( e4_cache_get v ib )
    ? < slot 0 { ^ ( fs_eio ) } {}
    ? fresh {
        ? ! ( __e4_ib_csum_slot_ok v g slot ) { ( e4_cache_forget v ib ) ^ ( fs_ecorrupt ) } {}
    } {}
    ^ slot
}

// ── blocks ──────────────────────────────────────────────────────────

: E4Run {
    i start
    i n
    i err
}

// Find up to `want` free blocks in a row in group `g`, from bit `from`.
@ __e4_scan_group * Ext4Vol v i g i slot i from i want → E4Run {
    : i gn ( e4_group_nblocks v g )
    : ~ i k from
    ~ < k gn {
        // Whole bytes of used blocks are skipped eight at a time.
        ? && == & k 7 0 == ( e4_c8 v slot >> k 3 ) 255 {
            = k + k 8
        } {
            ? ! ( __e4_bit_get v slot k ) {
                : ~ i e k
                ~ & & < e gn < - e k want ! ( __e4_bit_get v slot e ) { = e + e 1 }
                ^ @ E4Run { + ( e4_group_first v g ) k - e k 0 }
            } {}
            = k + k 1
        }
    }
    ^ @ E4Run { 0 0 0 }
}

// Allocate a run of 1..`want` blocks, as close to `goal` as the bitmaps
// allow. The run is marked used and every counter follows.
@ e4_balloc * Ext4Vol v i goal i want → E4Run {
    ? ! . v rw { ^ @ E4Run { 0 0 ( fs_erofs ) } } {}
    ? <= want 0 { ^ @ E4Run { 0 0 ( fs_einval ) } } {}
    ? <= ( e4_free_blocks v ) 0 { ^ @ E4Run { 0 0 ( fs_enospc ) } } {}
    : i g0 ? ( e4_blk_ok v goal ) ( e4_blk_group v goal ) ? < . v bgoal . v ngroups . v bgoal 0
    : ~ i t 0
    ~ < t . v ngroups {
        : i g % + g0 t . v ngroups
        ? > ( e4_gd_free_blocks v g ) 0 {
            : i slot ( __e4_bb_slot v g )
            ? < slot 0 { ^ @ E4Run { 0 0 slot } } {}
            : i from ? && == t 0 ( e4_blk_ok v goal ) - goal ( e4_group_first v g ) 0
            : ~ E4Run r ( __e4_scan_group v g slot from want )
            ? && == . r n 0 > from 0 { = r ( __e4_scan_group v g slot 0 want ) } {}
            ? > . r n 0 {
                : i base - . r start ( e4_group_first v g )
                : ~ i k 0
                ~ < k . r n { ( __e4_bit_set v slot + base k T ) = k + k 1 }
                ( e4_cache_dirty v slot )
                ( __e4_bb_reseal v g slot )
                ( _e4_gd_set_free_blocks v g - ( e4_gd_free_blocks v g ) . r n )
                ( _e4_set_free_blocks v - ( e4_free_blocks v ) . r n )
                = . v bgoal g
                // A block that was metadata before (and is still cached)
                // is somebody's data now.
                = k 0
                ~ < k . r n { ( e4_cache_forget v + . r start k ) = k + k 1 }
                ( e4_data_forget v . r start . r n )
                ^ r
            } {}
        } {}
        = t + t 1
    }
    ^ @ E4Run { 0 0 ( fs_enospc ) }
}

// Free `n` blocks from `start`. A block that is already free is
// corruption (freeing it again would let two files share it later).
@ e4_bfree * Ext4Vol v i start i n → i {
    ? ! ( e4_run_ok v start n ) { ^ ( fs_ecorrupt ) } {}
    : ~ i b start
    : i end + start n
    ~ < b end {
        : i g ( e4_blk_group v b )
        : i gfirst ( e4_group_first v g )
        : i gend + gfirst ( e4_group_nblocks v g )
        : i stop ? < end gend end gend
        : i slot ( __e4_bb_slot v g )
        ? < slot 0 { ^ slot } {}
        : ~ i k b
        ~ < k stop {
            ? ! ( __e4_bit_get v slot - k gfirst ) { ^ ( fs_ecorrupt ) } {}
            ( __e4_bit_set v slot - k gfirst F )
            ( e4_cache_forget v k )
            ( e4_data_forget v k 1 )
            = k + k 1
        }
        ( e4_cache_dirty v slot )
        ( __e4_bb_reseal v g slot )
        : i cnt - stop b
        ( _e4_gd_set_free_blocks v g + ( e4_gd_free_blocks v g ) cnt )
        ( _e4_set_free_blocks v + ( e4_free_blocks v ) cnt )
        = b stop
    }
    ^ 0
}

// ── inodes ──────────────────────────────────────────────────────────

@ __e4_has_itable_unused * Ext4Vol v → b { ^ | . v csum . v gdtcsum }

// Allocate an inode. Directories are spread over groups (the next group
// with room after the last one used for a directory), files go to their
// parent's group first. 0 < ino, or -errno.
@ e4_ialloc * Ext4Vol v i parent b dir → i {
    ? ! . v rw { ^ ( fs_erofs ) } {}
    ? <= ( e4_free_inodes v ) 0 { ^ ( fs_enospc ) } {}
    : i pg / - parent 1 . v ipg
    : i g0 ? dir % + . v igoal 1 . v ngroups ? < pg . v ngroups pg 0
    : ~ i t 0
    ~ < t . v ngroups {
        : i g % + g0 t . v ngroups
        ? > ( e4_gd_free_inodes v g ) 0 {
            // An inode handed out in a group whose block bitmap was never
            // built: build it first, as Linux does, so a group never has
            // inodes in use and its blocks uninitialised. (Before the
            // inode bitmap is taken: loading it after could evict the
            // slot in use.)
            ? != 0 & ( e4_gd_flags v g ) ( e4_bg_block_uninit ) {
                : i bbs ( __e4_bb_slot v g )
                ? < bbs 0 { ^ bbs } {}
            } {}
            : i slot ( __e4_ib_slot v g )
            ? < slot 0 { ^ slot } {}
            : ~ i k 0
            ~ & < k . v ipg ( __e4_bit_get v slot k ) { = k + k 1 }
            ? < k . v ipg {
                : i ino + * g . v ipg + k 1
                ? < ino . v first_ino { ^ ( fs_ecorrupt ) } {}
                ( __e4_bit_set v slot k T )
                ( e4_cache_dirty v slot )
                ( __e4_ib_reseal v g slot )
                ( _e4_gd_set_free_inodes v g - ( e4_gd_free_inodes v g ) 1 )
                ( _e4_set_free_inodes v - ( e4_free_inodes v ) 1 )
                ? dir {
                    ( _e4_gd_set_used_dirs v g + ( e4_gd_used_dirs v g ) 1 )
                    = . v igoal g
                } {}
                ? ( __e4_has_itable_unused v ) {
                    : i unused ( e4_gd_itable_unused v g )
                    ? >= k - . v ipg unused { ( _e4_gd_set_itable_unused v g - - . v ipg k 1 ) } {}
                } {}
                ^ ino
            } {}
        } {}
        = t + t 1
    }
    ^ ( fs_enospc )
}

@ e4_ifree * Ext4Vol v i ino b dir → i {
    ? ! ( e4_ino_ok v ino ) { ^ ( fs_ecorrupt ) } {}
    : i g / - ino 1 . v ipg
    : i k % - ino 1 . v ipg
    : i slot ( __e4_ib_slot v g )
    ? < slot 0 { ^ slot } {}
    ? ! ( __e4_bit_get v slot k ) { ^ ( fs_ecorrupt ) } {}
    ( __e4_bit_set v slot k F )
    ( e4_cache_dirty v slot )
    ( __e4_ib_reseal v g slot )
    ( _e4_gd_set_free_inodes v g + ( e4_gd_free_inodes v g ) 1 )
    ( _e4_set_free_inodes v + ( e4_free_inodes v ) 1 )
    ? dir {
        : i ud ( e4_gd_used_dirs v g )
        ? > ud 0 { ( _e4_gd_set_used_dirs v g - ud 1 ) } {}
    } {}
    ^ 0
}

// A fresh inode image: mode, one link (two for a directory, set by the
// caller), times, the extra-size field, and an empty extent root.
: ~ i g_e4_gen 0

@ e4_inode_fresh * Ext4Vol v i ino i mode → Ext4Ino {
    : ( Vec u ) raw ( vec_zeroed [u] . v isz )
    : Ext4Ino n @ Ext4Ino { ino raw }
    ( e4_iput16 n 0 mode )
    ( e4_iput16 n 26 1 )
    : i t & . v now 4294967295
    ( e4_iput32 n 8 t )  // atime
    ( e4_iput32 n 12 t )  // ctime
    ( e4_iput32 n 16 t )  // mtime
    = g_e4_gen & + + * g_e4_gen 1103515245 12345 . v now 4294967295
    ( e4_iput32 n 100 g_e4_gen )
    ? > . v isz 128 {
        ( e4_iput16 n 128 . v want_extra )
        ? >= . v want_extra 24 { ( e4_iput32 n 144 t ) } {}  // crtime
    } {}
    ( e4_iput32 n 32 ( e4_fl_extents ) )
    ( __e4_root_init n )
    ^ n
}

@ __e4_root_init Ext4Ino n → v {
    ( _e4_zero . n raw 40 60 )
    ( e4_iput16 n 40 ( e4_ext_magic ) )
    ( e4_iput16 n 42 0 )
    ( e4_iput16 n 44 4 )
    ( e4_iput16 n 46 0 )
}

@ e4_touch * Ext4Vol v Ext4Ino n → v {
    : i t & . v now 4294967295
    ( e4_iput32 n 12 t )
    ( e4_iput32 n 16 t )
    ? >= ( e4_iextra n ) 8 { ( e4_iput32 n 132 0 ) } {}  // ctime_extra
    ? >= ( e4_iextra n ) 12 { ( e4_iput32 n 136 0 ) } {}  // mtime_extra
}

// ── the extent tree, write side ─────────────────────────────────────
//
// A node is named by its BLOCK NUMBER, 0 for the root inside the inode,
// and found in the cache on every access. Holding a cache slot across a
// call that loads other blocks (a bitmap, a new node) would let the
// cache evict it underneath; a block number cannot go stale that way.
// The accessors below hide root versus block.

@ __e4_nslot * Ext4Vol v i nb → i {
    ? == nb 0 { ^ - 0 1 } {}
    : i s ( e4_cache_get v nb )
    ? < s 0 { ^ - 0 2 } {}
    ^ s
}

@ __e4_n16 * Ext4Vol v Ext4Ino n i nb i off → i {
    ? == nb 0 { ^ ( _e4_u16 . n raw + 40 off ) } {}
    : i s ( __e4_nslot v nb )
    ? < s 0 { ^ 0 } {}
    ^ ( e4_c16 v s off )
}

@ __e4_n32 * Ext4Vol v Ext4Ino n i nb i off → i {
    ? == nb 0 { ^ ( _e4_u32 . n raw + 40 off ) } {}
    : i s ( __e4_nslot v nb )
    ? < s 0 { ^ 0 } {}
    ^ ( e4_c32 v s off )
}

@ __e4_np16 * Ext4Vol v Ext4Ino n i nb i off i x → v {
    ? == nb 0 { ( _e4_put16 . n raw + 40 off x ) ^ } {}
    : i s ( __e4_nslot v nb )
    ? < s 0 { ^ } {}
    ( e4_cput16 v s off x )
    ( e4_cache_dirty v s )
}

@ __e4_np32 * Ext4Vol v Ext4Ino n i nb i off i x → v {
    ? == nb 0 { ( _e4_put32 . n raw + 40 off x ) ^ } {}
    : i s ( __e4_nslot v nb )
    ? < s 0 { ^ } {}
    ( e4_cput32 v s off x )
    ( e4_cache_dirty v s )
}

@ __e4_nent * Ext4Vol v Ext4Ino n i nb → i { ^ ( __e4_n16 v n nb 2 ) }

@ __e4_nmax * Ext4Vol v Ext4Ino n i nb → i { ^ ( __e4_n16 v n nb 4 ) }

@ __e4_ndepth * Ext4Vol v Ext4Ino n i nb → i { ^ ( __e4_n16 v n nb 6 ) }

@ __e4_blk_max * Ext4Vol v → i { ^ / - . v bs 12 12 }

// Entry k's first logical block (index or extent alike).
@ __e4_ekey * Ext4Vol v Ext4Ino n i nb i k → i { ^ ( __e4_n32 v n nb + 12 * k 12 ) }

@ __e4_ichild * Ext4Vol v Ext4Ino n i nb i k → i {
    : i o + 12 * k 12
    ^ | ( __e4_n32 v n nb + o 4 ) << ( __e4_n16 v n nb + o 8 ) 32
}

@ __e4_eput_index * Ext4Vol v Ext4Ino n i nb i k i key i child → v {
    : i o + 12 * k 12
    ( __e4_np32 v n nb o key )
    ( __e4_np32 v n nb + o 4 & child 4294967295 )
    ( __e4_np16 v n nb + o 8 & >> child 32 65535 )
    ( __e4_np16 v n nb + o 10 0 )
}

@ __e4_eput_ext * Ext4Vol v Ext4Ino n i nb i k i lblk i pblk i len b unw → v {
    : i o + 12 * k 12
    ( __e4_np32 v n nb o lblk )
    ( __e4_np16 v n nb + o 4 ? unw + len 32768 len )
    ( __e4_np16 v n nb + o 6 & >> pblk 32 65535 )
    ( __e4_np32 v n nb + o 8 & pblk 4294967295 )
}

@ __e4_elen * Ext4Vol v Ext4Ino n i nb i k → i {
    : i r ( __e4_n16 v n nb + 16 * k 12 )
    ^ ? > r 32768 - r 32768 r
}

@ __e4_eunw * Ext4Vol v Ext4Ino n i nb i k → b { ^ > ( __e4_n16 v n nb + 16 * k 12 ) 32768 }

@ __e4_epblk * Ext4Vol v Ext4Ino n i nb i k → i {
    : i o + 12 * k 12
    ^ | ( __e4_n32 v n nb + o 8 ) << ( __e4_n16 v n nb + o 6 ) 32
}

// Move entries [from, count) of a node one place right (to make room),
// or left with dir = -1.
@ __e4_eshift * Ext4Vol v Ext4Ino n i nb i from i count i dir → v {
    ? == nb 0 {
        ? > dir 0 {
            : ~ i k - count 1
            ~ >= k from { ( _e4_copy . n raw + 52 * + k 1 12 . n raw + 52 * k 12 12 ) = k - k 1 }
        } {
            : ~ i k from
            ~ < k count { ( _e4_copy . n raw + 52 * - k 1 12 . n raw + 52 * k 12 12 ) = k + k 1 }
        }
        ^
    } {}
    : i slot ( __e4_nslot v nb )
    ? < slot 0 { ^ } {}
    : i base ( e4_slot_off v slot )
    ? > dir 0 {
        : ~ i k - count 1
        ~ >= k from { ( _e4_copy . v cbuf + base + 12 * + k 1 12 . v cbuf + base + 12 * k 12 12 ) = k - k 1 }
    } {
        : ~ i k from
        ~ < k count { ( _e4_copy . v cbuf + base + 12 * - k 1 12 . v cbuf + base + 12 * k 12 12 ) = k + k 1 }
    }
    ( e4_cache_dirty v slot )
}

// Reseal a tree block's checksum tail (and mark it dirty).
@ __e4_node_seal * Ext4Vol v Ext4Ino n i nb → v {
    ? == nb 0 { ^ } {}
    : i slot ( __e4_nslot v nb )
    ? < slot 0 { ^ } {}
    ? . v csum {
        : i at + 12 * ( e4_c16 v slot 4 ) 12
        : i c ( _e4_crc_range ( e4_iseed v . n ino ( e4_igen n ) ) . v cbuf ( e4_slot_off v slot ) at )
        ( e4_cput32 v slot at c )
    } {}
    ( e4_cache_dirty v slot )
}

// The path from the root to the leaf that `lblk` belongs in: per level,
// the node (block number, 0 = root) and the entry chosen in it.
: E4Path {
    ( Vec i ) node
    ( Vec i ) pos
    i err
}

@ __e4_path_err E4Path p i e → E4Path { ^ @ E4Path { . p node . p pos e } }

@ __e4_descend * Ext4Vol v Ext4Ino n i lblk → E4Path {
    : E4Path p @ E4Path { ( vec_new [i] ) ( vec_new [i] ) 0 }
    : ~ i nb 0
    ? < ( _e4_eh_check . n raw 40 48 - 0 1 ) 0 { ^ ( __e4_path_err p ( fs_ecorrupt ) ) } {}
    : ~ i depth ( __e4_ndepth v n 0 )
    : ~ i guard 0
    ~ > depth 0 {
        : i cnt ( __e4_nent v n nb )
        ? == cnt 0 { ^ ( __e4_path_err p ( fs_ecorrupt ) ) } {}
        : ~ i pick 0
        : ~ i k 1
        ~ < k cnt {
            ? <= ( __e4_ekey v n nb k ) lblk { = pick k } {}
            = k + k 1
        }
        ( vec_push [i] . p node nb )
        ( vec_push [i] . p pos pick )
        : i child ( __e4_ichild v n nb pick )
        ? ! ( e4_blk_ok v child ) { ^ ( __e4_path_err p ( fs_ecorrupt ) ) } {}
        : i slot ( e4_cache_get v child )
        ? < slot 0 { ^ ( __e4_path_err p ( fs_eio ) ) } {}
        = depth - depth 1
        ? < ( _e4_eh_check . v cbuf ( e4_slot_off v slot ) - . v bs 12 depth ) 0 { ^ ( __e4_path_err p ( fs_ecorrupt ) ) } {}
        = nb child
        = guard + guard 1
        ? > guard ( e4_max_depth ) { ^ ( __e4_path_err p ( fs_ecorrupt ) ) } {}
    }
    ( vec_push [i] . p node nb )
    ( vec_push [i] . p pos 0 )
    ^ p
}

// After entry 0 of the node at level `lv` changed key, carry the new
// first key up for as long as each node is its parent's first child.
@ __e4_fix_keys * Ext4Vol v Ext4Ino n E4Path p i lv i key → v {
    : ~ i l - lv 1
    ~ >= l 0 {
        : i nb ( _e4_vi . p node l )
        : i k ( _e4_vi . p pos l )
        ( __e4_np32 v n nb + 12 * k 12 key )
        ( __e4_node_seal v n nb )
        ? != k 0 { ^ } {}
        = l - l 1
    }
}

// A new, empty tree block at `depth`, near `goal`: its block number, or
// -errno.
@ __e4_new_node * Ext4Vol v Ext4Ino n i goal i depth → i {
    : E4Run r ( e4_balloc v goal 1 )
    ? < . r err 0 { ^ . r err } {}
    : i slot ( e4_cache_new v . r start )
    ? < slot 0 { ^ ( fs_eio ) } {}
    ( e4_cput16 v slot 0 ( e4_ext_magic ) )
    ( e4_cput16 v slot 2 0 )
    ( e4_cput16 v slot 4 ( __e4_blk_max v ) )
    ( e4_cput16 v slot 6 depth )
    ( e4_cache_dirty v slot )
    ( e4_iset_blocks v n + ( e4_iblocks v n ) . v spb )
    ^ . r start
}

// Copy `cnt` entries from node `src` (from entry `sfrom`) to node `dst`
// (from entry `dfrom`).
@ __e4_ecopy * Ext4Vol v Ext4Ino n i dst i dfrom i src i sfrom i cnt → v {
    : ~ i k 0
    ~ < k cnt {
        : i so + 12 * + sfrom k 12
        : i do + 12 * + dfrom k 12
        ( __e4_np32 v n dst do ( __e4_n32 v n src so ) )
        ( __e4_np32 v n dst + do 4 ( __e4_n32 v n src + so 4 ) )
        ( __e4_np32 v n dst + do 8 ( __e4_n32 v n src + so 8 ) )
        = k + k 1
    }
}

// The tree is full to the root: move the root's entries into a new block
// and make the root a one-entry index above it.
@ __e4_grow * Ext4Vol v Ext4Ino n i goal → i {
    : i depth ( __e4_ndepth v n 0 )
    ? >= depth ( e4_max_depth ) { ^ ( fs_efbig ) } {}
    : i nb ( __e4_new_node v n goal depth )
    ? < nb 0 { ^ nb } {}
    : i cnt ( __e4_nent v n 0 )
    ( __e4_ecopy v n nb 0 0 0 cnt )
    ( __e4_np16 v n nb 2 cnt )
    ( __e4_node_seal v n nb )
    : i key ? > cnt 0 ( __e4_ekey v n 0 0 ) 0
    ( _e4_zero . n raw 52 48 )
    ( e4_iput16 n 42 1 )
    ( e4_iput16 n 46 + depth 1 )
    ( __e4_eput_index v n 0 0 key nb )
    ^ 0
}

// Split the full node at level `lv` of `p` (its parent, level lv - 1,
// has room). `lblk` is what is being inserted: when it goes past every
// key of a full LEAF (an append), the new leaf starts empty at `lblk`
// instead of taking half — files grow at the end, and half-empty leaves
// behind every append would double the tree.
@ __e4_split * Ext4Vol v Ext4Ino n E4Path p i lv i lblk i goal → i {
    : i nb ( _e4_vi . p node lv )
    : i cnt ( __e4_nent v n nb )
    : i depth ( __e4_ndepth v n nb )
    : b append && == depth 0 > lblk ( __e4_ekey v n nb - cnt 1 )
    : i m ? append cnt / cnt 2
    : i nn ( __e4_new_node v n goal depth )
    ? < nn 0 { ^ nn } {}
    : i moved - cnt m
    ( __e4_ecopy v n nn 0 nb m moved )
    ( __e4_np16 v n nn 2 moved )
    ( __e4_np16 v n nb 2 m )
    ( __e4_node_seal v n nb )
    ( __e4_node_seal v n nn )
    : i key ? append lblk ( __e4_ekey v n nn 0 )
    // The parent gets an entry for the new node right after the old one.
    : i pn ( _e4_vi . p node - lv 1 )
    : i pp ( _e4_vi . p pos - lv 1 )
    : i pc ( __e4_nent v n pn )
    ( __e4_eshift v n pn + pp 1 pc 1 )
    ( __e4_eput_index v n pn + pp 1 key nn )
    ( __e4_np16 v n pn 2 + pc 1 )
    ( __e4_node_seal v n pn )
    ^ 0
}

// Insert extent (lblk, pblk, len) — len <= 32768, or 32767 unwritten —
// merging with a neighbour when the blocks line up. The inode's root may
// change; the caller writes the inode back.
@ e4_ext_insert * Ext4Vol v Ext4Ino n i lblk i pblk i len b unw → i {
    : i maxlen ? unw 32767 32768
    ? | <= len 0 > len maxlen { ^ ( fs_einval ) } {}
    ? > + lblk len 4294967296 { ^ ( fs_efbig ) } {}
    : ~ i tries 0
    : ~ b reserved F
    ~ < tries 16 {
        = tries + tries 1
        : E4Path p ( __e4_descend v n lblk )
        ? < . p err 0 { ^ . p err } {}
        : i lv - ( vec_len [i] . p node ) 1
        : i nb ( _e4_vi . p node lv )
        : i cnt ( __e4_nent v n nb )
        // Where it goes: before the first extent that starts after it.
        : ~ i at 0
        ~ & < at cnt <= ( __e4_ekey v n nb at ) lblk { = at + at 1 }
        // Merge onto the end of the previous extent?
        ? > at 0 {
            : i q - at 1
            : i ql ( __e4_ekey v n nb q )
            : i qn ( __e4_elen v n nb q )
            : i qp ( __e4_epblk v n nb q )
            ? > + ql qn lblk { ^ ( fs_ecorrupt ) } {}  // overlaps an existing extent
            ? && && == + ql qn lblk == + qp qn pblk && == ( __e4_eunw v n nb q ) unw <= + qn len maxlen {
                ( __e4_eput_ext v n nb q ql qp + qn len unw )
                ( __e4_node_seal v n nb )
                ^ 0
            } {}
        } {}
        // … or onto the start of the next one?
        ? < at cnt {
            : i nl ( __e4_ekey v n nb at )
            : i nn ( __e4_elen v n nb at )
            : i np ( __e4_epblk v n nb at )
            ? > + lblk len nl { ^ ( fs_ecorrupt ) } {}
            ? && && == + lblk len nl == + pblk len np && == ( __e4_eunw v n nb at ) unw <= + nn len maxlen {
                ( __e4_eput_ext v n nb at lblk pblk + nn len unw )
                ( __e4_node_seal v n nb )
                ? == at 0 { ( __e4_fix_keys v n p lv lblk ) } {}
                ^ 0
            } {}
        } {}
        ? < cnt ( __e4_nmax v n nb ) {
            ( __e4_eshift v n nb at cnt 1 )
            ( __e4_eput_ext v n nb at lblk pblk len unw )
            ( __e4_np16 v n nb 2 + cnt 1 )
            ( __e4_node_seal v n nb )
            ? == at 0 { ( __e4_fix_keys v n p lv lblk ) } {}
            ^ 0
        } {}
        // Full. Splitting may take a block per level and one more for a new
        // root level: asked for once, before the first block is taken, so
        // running out of room is refused before the tree is touched —
        // never half-way, with a node allocated that nothing points at.
        // (An insert that merges or fits takes no block and needs none.)
        ? ! reserved {
            ? < ( e4_free_blocks v ) + ( __e4_ndepth v n 0 ) 2 { ^ ( fs_enospc ) } {}
            = reserved T
        } {}
        // Split at the deepest level whose parent has room, or grow the
        // tree when every level up to the root is full.
        : ~ i up lv
        ~ & > up 0 >= ( __e4_nent v n ( _e4_vi . p node up ) ) ( __e4_nmax v n ( _e4_vi . p node up ) ) { = up - up 1 }
        ? & == up 0 >= ( __e4_nent v n 0 ) ( __e4_nmax v n 0 ) {
            : i rc ( __e4_grow v n pblk )
            ? < rc 0 { ^ rc } {}
        } {
            : i rc2 ( __e4_split v n p + up 1 lblk pblk )
            ? < rc2 0 { ^ rc2 } {}
        }
    }
    ^ ( fs_ecorrupt )
}

// ── reading the whole tree ──────────────────────────────────────────

// Every extent of inode `n` as (lblk, pblk, len, unwritten) quads, in
// order, and every tree block into `tree`. For a block-mapped inode the
// data blocks come out as one-block "extents" and the indirect blocks as
// tree blocks.
@ e4_ext_all * Ext4Vol v Ext4Ino n ( Vec i ) out ( Vec i ) tree → i {
    ( vec_clear [i] out )
    ( vec_clear [i] tree )
    ? == 0 & ( e4_iflags n ) ( e4_fl_extents ) { ^ ( __e4_ind_all v n out tree ) } {}
    ? < ( _e4_eh_check . n raw 40 48 - 0 1 ) 0 { ^ ( fs_ecorrupt ) } {}
    ^ ( __e4_ext_walk v n 0 ( __e4_ndepth v n 0 ) out tree )
}

@ __e4_ext_walk * Ext4Vol v Ext4Ino n i nb i depth ( Vec i ) out ( Vec i ) tree → i {
    : i cnt ( __e4_nent v n nb )
    : ~ i k 0
    ~ < k cnt {
        ? == depth 0 {
            : i l ( __e4_ekey v n nb k )
            : i ln ( __e4_elen v n nb k )
            : i pb ( __e4_epblk v n nb k )
            ? | == ln 0 ! ( e4_run_ok v pb ln ) { ^ ( fs_ecorrupt ) } {}
            : i nq / ( vec_len [i] out ) 4
            ? > nq 0 {
                : i pl ( _e4_vi out * - nq 1 4 )
                : i pn ( _e4_vi out + * - nq 1 4 2 )
                ? < l + pl pn { ^ ( fs_ecorrupt ) } {}
            } {}
            ( vec_push [i] out l )
            ( vec_push [i] out pb )
            ( vec_push [i] out ln )
            ( vec_push [i] out ? ( __e4_eunw v n nb k ) 1 0 )
        } {
            : i child ( __e4_ichild v n nb k )
            ? ! ( e4_blk_ok v child ) { ^ ( fs_ecorrupt ) } {}
            // A crafted tree can name one block twice (it would be freed
            // twice) or loop; the count of tree blocks is bounded by the
            // volume either way.
            ? > ( vec_len [i] tree ) . v nblocks { ^ ( fs_ecorrupt ) } {}
            ( vec_push [i] tree child )
            : i cs ( e4_cache_get v child )
            ? < cs 0 { ^ ( fs_eio ) } {}
            ? < ( _e4_eh_check . v cbuf ( e4_slot_off v cs ) - . v bs 12 - depth 1 ) 0 { ^ ( fs_ecorrupt ) } {}
            ? ! ( _e4_ext_tail_ok v cs ( e4_iseed v . n ino ( e4_igen n ) ) . n ino ) { ^ ( fs_ecorrupt ) } {}
            : i rc ( __e4_ext_walk v n child - depth 1 out tree )
            ? < rc 0 { ^ rc } {}
        }
        = k + k 1
    }
    ^ 0
}

// Block-mapped: 12 direct, then indirect levels.
@ __e4_ind_all * Ext4Vol v Ext4Ino n ( Vec i ) out ( Vec i ) tree → i {
    : ~ i k 0
    ~ < k 12 {
        : i p ( _e4_u32 . n raw + 40 * k 4 )
        ? != p 0 {
            ? ! ( e4_blk_ok v p ) { ^ ( fs_ecorrupt ) } {}
            ( vec_push [i] out k ) ( vec_push [i] out p ) ( vec_push [i] out 1 ) ( vec_push [i] out 0 )
        } {}
        = k + k 1
    }
    : i per / . v bs 4
    : ~ i base 12
    : ~ i span per
    : ~ i lv 1
    ~ <= lv 3 {
        : i p ( _e4_u32 . n raw + 40 * + 11 lv 4 )
        ? != p 0 {
            : i rc ( __e4_ind_walk v p lv base out tree )
            ? < rc 0 { ^ rc } {}
        } {}
        = base + base span
        = span * span per
        = lv + lv 1
    }
    ^ 0
}

@ __e4_ind_walk * Ext4Vol v i blk i lv i base ( Vec i ) out ( Vec i ) tree → i {
    ? ! ( e4_blk_ok v blk ) { ^ ( fs_ecorrupt ) } {}
    ? > ( vec_len [i] tree ) . v nblocks { ^ ( fs_ecorrupt ) } {}
    ( vec_push [i] tree blk )
    : i per / . v bs 4
    : ( Vec u ) b ( vec_zeroed [u] . v bs )
    ? ! ( _e4_dev_read v b 0 blk 1 ) { ^ ( fs_eio ) } {}
    : ~ i span 1
    : ~ i j 1
    ~ < j lv { = span * span per = j + j 1 }
    : ~ i k 0
    ~ < k per {
        : i p ( _e4_u32 b * k 4 )
        ? != p 0 {
            ? == lv 1 {
                ? ! ( e4_blk_ok v p ) { ^ ( fs_ecorrupt ) } {}
                ( vec_push [i] out + base k ) ( vec_push [i] out p ) ( vec_push [i] out 1 ) ( vec_push [i] out 0 )
            } {
                : i rc ( __e4_ind_walk v p - lv 1 + base * k span out tree )
                ? < rc 0 { ^ rc } {}
            }
        } {}
        = k + k 1
    }
    ^ 0
}

// ── truncation ──────────────────────────────────────────────────────
//
// Keep the first `keep` logical blocks of inode `n`, free the rest, and
// rebuild the tree from what is kept: every tree block is freed and the
// survivors are inserted afresh. That is linear in the file's extents,
// it leaves no empty or half-empty nodes behind, and it is the same code
// path whether the file was extent- or block-mapped (a block-mapped file
// comes out extent-mapped). The caller writes the inode back and
// commits; freed blocks must not be reused for data before that commit
// (ext4jbd.nu).
@ __e4_trunc_once * Ext4Vol v Ext4Ino n i keep → i {
    : ( Vec i ) ex ( vec_new [i] )
    : ( Vec i ) tree ( vec_new [i] )
    : i rc ( e4_ext_all v n ex tree )
    ? < rc 0 { ^ rc } {}
    : ~ i blocks ( e4_iblocks v n )
    : ( Vec i ) keepv ( vec_new [i] )
    : i nq / ( vec_len [i] ex ) 4
    : ~ i k 0
    ~ < k nq {
        : i l ( _e4_vi ex * k 4 )
        : i pb ( _e4_vi ex + * k 4 1 )
        : i ln ( _e4_vi ex + * k 4 2 )
        : i uw ( _e4_vi ex + * k 4 3 )
        ? >= l keep {
            : i f ( e4_bfree v pb ln )
            ? < f 0 { ^ f } {}
            = blocks - blocks * ln . v spb
        } {
            ? > + l ln keep {
                : i cut - + l ln keep
                : i f2 ( e4_bfree v + pb - ln cut cut )
                ? < f2 0 { ^ f2 } {}
                = blocks - blocks * cut . v spb
                ( vec_push [i] keepv l ) ( vec_push [i] keepv pb ) ( vec_push [i] keepv - ln cut ) ( vec_push [i] keepv uw )
            } {
                ( vec_push [i] keepv l ) ( vec_push [i] keepv pb ) ( vec_push [i] keepv ln ) ( vec_push [i] keepv uw )
            }
        }
        = k + k 1
    }
    : i nt ( vec_len [i] tree )
    = k 0
    ~ < k nt {
        : i f3 ( e4_bfree v ( _e4_vi tree k ) 1 )
        ? < f3 0 { ^ f3 } {}
        = blocks - blocks . v spb
        = k + k 1
    }
    ? < blocks 0 { = blocks 0 } {}
    ( e4_iset_blocks v n blocks )
    // Block maps become extents.
    ? == 0 & ( e4_iflags n ) ( e4_fl_extents ) {
        ( e4_iput32 n 32 | ( e4_iflags n ) ( e4_fl_extents ) )
    } {}
    ( __e4_root_init n )
    : i nk / ( vec_len [i] keepv ) 4
    = k 0
    ~ < k nk {
        : i r2 ( e4_ext_insert v n ( _e4_vi keepv * k 4 ) ( _e4_vi keepv + * k 4 1 ) ( _e4_vi keepv + * k 4 2 ) == ( _e4_vi keepv + * k 4 3 ) 1 )
        ? < r2 0 { ^ r2 } {}
        = k + k 1
    }
    ^ 0
}

// How many block groups the blocks past `keep` touch (extents counted by
// their first and last block), capped at `cap + 1`.
@ __e4_trunc_groups * Ext4Vol v ( Vec i ) ex i keep i cap → i {
    : ( Vec i ) seen ( vec_new [i] )
    : i nq / ( vec_len [i] ex ) 4
    : ~ i k 0
    ~ < k nq {
        : i l ( _e4_vi ex * k 4 )
        : i pb ( _e4_vi ex + * k 4 1 )
        : i ln ( _e4_vi ex + * k 4 2 )
        ? > + l ln keep {
            : i from ? < l keep + pb - keep l pb
            : i last + pb - ln 1
            : ~ i g ( e4_blk_group v from )
            : i gl ( e4_blk_group v last )
            ~ <= g gl {
                : ~ b have F
                : ~ i j 0
                ~ < j ( vec_len [i] seen ) { ? == ( _e4_vi seen j ) g { = have T } {} = j + j 1 }
                ? ! have { ( vec_push [i] seen g ) } {}
                ? > ( vec_len [i] seen ) cap { ^ + cap 1 } {}
                = g + g 1
            }
        } {}
        = k + k 1
    }
    ^ ( vec_len [i] seen )
}

// The block groups one truncation step may free into: each is a block
// bitmap the open transaction holds until it commits.
@ e4_trunc_groups_max → i { ^ 8 }

// Keep the first `keep` logical blocks of inode `n` and free the rest.
//
// A file whose blocks past `keep` lie in few groups is cut in one go: one
// transaction, which the caller commits. A long, scattered one is cut
// from its end in steps of at most e4_trunc_groups_max groups, each step
// committed — one transaction holding every bitmap it touched would not
// fit the cache. Between steps the inode is on the ORPHAN LIST, so a
// crash mid-way is finished at the next mount (ext4.nu, e4_orphans)
// rather than leaving a half-cut file. `orphaned`: the caller already
// put it there (an unlinked inode, or the mount's own orphan pass) and
// keeps it there; otherwise this adds it and takes it off at the end.
@ e4_ext_truncate * Ext4Vol v Ext4Ino n i keep b orphaned → i {
    : ( Vec i ) ex ( vec_new [i] )
    : ( Vec i ) tree ( vec_new [i] )
    : i rc ( e4_ext_all v n ex tree )
    ? < rc 0 { ^ rc } {}
    ? <= ( __e4_trunc_groups v ex keep ( e4_trunc_groups_max ) ) ( e4_trunc_groups_max ) {
        ^ ( __e4_trunc_once v n keep )
    } {}
    ? ! orphaned {
        ( e4_orphan_add v n )
        ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
        : i c0 ( e4_commit v )
        ? < c0 0 { ^ c0 } {}
    } {}
    : ~ i guard 0
    ~ T {
        : i r1 ( e4_ext_all v n ex tree )
        ? < r1 0 { ^ r1 } {}
        // From the end, extents until the step's groups are used up.
        : i nq / ( vec_len [i] ex ) 4
        : ~ i k - nq 1
        : ~ i cut 4294967296
        ~ >= k 0 {
            : i l ( _e4_vi ex * k 4 )
            : i ln ( _e4_vi ex + * k 4 2 )
            ? <= + l ln keep { = k - 0 1 } {
                : i c ? < l keep keep l
                ? > ( __e4_trunc_groups v ex c ( e4_trunc_groups_max ) ) ( e4_trunc_groups_max ) {
                    // One extent alone may span more groups than a step
                    // holds: it is cut on its own anyway.
                    ? == cut 4294967296 { = cut c } {}
                    = k - 0 1
                } {
                    = cut c
                    = k - k 1
                }
            }
        }
        ? == cut 4294967296 { = cut keep } {}
        : i r2 ( __e4_trunc_once v n cut )
        ? < r2 0 { ^ r2 } {}
        ? <= cut keep {
            ? ! orphaned {
                : i od ( e4_orphan_del v . n ino )
                ? < od 0 { ^ od } {}
                ( e4_iput32 n 20 0 )
            } {}
            ^ 0
        } {}
        ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
        : i c1 ( e4_commit v )
        ? < c1 0 { ^ c1 } {}
        = guard + guard 1
        ? > guard . v nblocks { ^ ( fs_ecorrupt ) } {}
    }
    ^ 0
}

// The deletion time to stamp on a freed inode. e2fsck calls a deleted
// inode with dtime 0 damaged, and reads a dtime below the inode count as
// an orphan-list link — so without a clock it is the latest time the
// superblock itself records (last write, mkfs), and never below the
// inode count.
@ e4_dtime * Ext4Vol v → i {
    : ~ i t & . v now 4294967295
    : i wt ( _e4_sb32 v 48 )
    : i mk ( _e4_sb32 v 264 )
    ? < t wt { = t wt } {}
    ? < t mk { = t mk } {}
    ? <= t . v ninodes { = t + . v ninodes 1 } {}
    ^ t
}

// Zero bytes [from, end of its block) of the block holding byte `from`
// in inode `n` — the tail past a new, shorter end of file — so a later
// extension does not uncover them.
@ e4_zero_tail * Ext4Vol v Ext4Ino n i from → i {
    : i boff & from - . v bs 1
    ? == boff 0 { ^ 0 } {}
    : E4Map m ( e4_bmap v n >> from . v bs_log )
    ? < . m err 0 { ^ . m err } {}
    ? | == . m pblk 0 . m unwritten { ^ 0 } {}
    ? ! ( _e4_dev_read v . v scratch 0 . m pblk 1 ) { ^ ( fs_eio ) } {}
    ( _e4_zero . v scratch boff - . v bs boff )
    ( e4_data_forget v . m pblk 1 )
    ? ! ( _e4_dev_write v . v scratch 0 . m pblk 1 ) { ^ ( fs_eio ) } {}
    ^ 0
}

// ── the orphan list ─────────────────────────────────────────────────
//
// Inodes whose work is not finished — unlinked while still open, or in
// the middle of a long truncation — are chained from s_last_orphan
// through their i_dtime, as Linux chains them. A mount finishes each.

@ e4_orphan_add * Ext4Vol v Ext4Ino n → v {
    ( e4_iput32 n 20 ( _e4_sb32 v 232 ) )
    ( _e4_sbput32 v 232 . n ino )
}

// Take `ino` off the list. 0, or -errno for a list that does not lead to
// it within the inode count (a damaged chain).
@ e4_orphan_del * Ext4Vol v i ino → i {
    : i head ( _e4_sb32 v 232 )
    ? == head 0 { ^ 0 } {}
    : Ext4Get g ( e4_inode_get v ino )
    ? < . g err 0 { ^ . g err } {}
    : i next ( e4_i32 . g n 20 )
    ? == head ino { ( _e4_sbput32 v 232 next ) ^ 0 } {}
    : ~ i cur head
    : ~ i steps 0
    ~ != cur 0 {
        = steps + steps 1
        ? > steps . v ninodes { ^ ( fs_ecorrupt ) } {}
        : Ext4Get cg ( e4_inode_get v cur )
        ? < . cg err 0 { ^ . cg err } {}
        : i cn ( e4_i32 . cg n 20 )
        ? == cn ino {
            ( e4_iput32 . cg n 20 next )
            ? ! ( e4_inode_put v . cg n ) { ^ ( fs_eio ) } {}
            ^ 0
        } {}
        = cur cn
    }
    ^ 0
}

// Make a block-mapped inode extent-mapped before it is written (its
// blocks stay where they are; only the map changes). A no-op for an
// extent-mapped one.
// Returns 1 when it converted: the indirect blocks it freed must reach
// the medium as free (the caller writes the inode and commits) before
// any of them may be reused for data.
@ e4_ensure_extents * Ext4Vol v Ext4Ino n → i {
    ? != 0 & ( e4_iflags n ) ( e4_fl_extents ) { ^ 0 } {}
    : i rc ( __e4_trunc_once v n 4294967296 )
    ? < rc 0 { ^ rc } {}
    ^ 1
}

// Turn the written blocks [lblk, lblk + cnt) of an unwritten extent into
// a written one, splitting it into up to three. `cnt` must lie inside
// one extent (the caller maps first).
@ e4_ext_mark_written * Ext4Vol v Ext4Ino n i lblk i cnt → i {
    : E4Path p ( __e4_descend v n lblk )
    ? < . p err 0 { ^ . p err } {}
    : i lv - ( vec_len [i] . p node ) 1
    : i s ( _e4_vi . p node lv )
    : i ecnt ( __e4_nent v n s )
    : ~ i at 0
    ~ & < at ecnt ! && <= ( __e4_ekey v n s at ) lblk < lblk + ( __e4_ekey v n s at ) ( __e4_elen v n s at ) { = at + at 1 }
    ? >= at ecnt { ^ ( fs_ecorrupt ) } {}
    ? ! ( __e4_eunw v n s at ) { ^ 0 } {}
    : i el ( __e4_ekey v n s at )
    : i en ( __e4_elen v n s at )
    : i ep ( __e4_epblk v n s at )
    ? > + lblk cnt + el en { ^ ( fs_einval ) } {}
    : i head - lblk el
    : i tail - + el en + lblk cnt
    // The entry changes, then a head and a tail piece (when there are
    // any) are inserted next to it. Only when the node cannot hold them
    // may the inserts split it: the room a split needs is asked for
    // first, so a refusal leaves the tree as it was. A conversion of the
    // whole extent, or one whose pieces fit the node, takes no block.
    : i inserts + ? > head 0 1 0 ? > tail 0 1 0
    : b fits <= + ecnt inserts ( __e4_nmax v n s )
    ? && ! fits < ( e4_free_blocks v ) * inserts + ( __e4_ndepth v n 0 ) 2 { ^ ( fs_enospc ) } {}
    // The middle replaces the old entry; head and tail are inserted
    // (they cannot merge with it: different written state).
    ? > head 0 {
        ( __e4_eput_ext v n s at el ep head T )
        ( __e4_node_seal v n s )
        : i r1 ( e4_ext_insert v n lblk + ep head cnt F )
        ? < r1 0 { ^ r1 } {}
    } {
        ( __e4_eput_ext v n s at lblk ep cnt F )
        ( __e4_node_seal v n s )
    }
    ? > tail 0 {
        : i r2 ( e4_ext_insert v n + lblk cnt + + ep head cnt tail T )
        ? < r2 0 { ^ r2 } {}
    } {}
    ^ 0
}

// ── extended attribute blocks ───────────────────────────────────────

// Drop the inode's reference to its xattr block: decrement the block's
// count, freeing it at zero.
@ e4_xattr_release * Ext4Vol v Ext4Ino n → i {
    : i b ( e4_ifile_acl n )
    ? == b 0 { ^ 0 } {}
    ? ! ( e4_blk_ok v b ) { ^ ( fs_ecorrupt ) } {}
    : i slot ( e4_cache_get v b )
    ? < slot 0 { ^ ( fs_eio ) } {}
    ? != ( e4_c32 v slot 0 ) 3925999616 { ^ ( fs_ecorrupt ) } {}  // 0xEA020000
    // The reference count decides whether the block is freed: it is
    // trusted only when the block's checksum says it is what was written.
    ? . v csum {
        : i want ( e4_c32 v slot 16 )
        ( e4_cput32 v slot 16 0 )
        : i got ( _e4_crc_range ( _e4_crc_le64 . v seed b ) . v cbuf ( e4_slot_off v slot ) . v bs )
        ( e4_cput32 v slot 16 want )
        ? != got want { ( e4_cache_forget v b ) ^ ( fs_ecorrupt ) } {}
    } {}
    : i refs ( e4_c32 v slot 4 )
    ( e4_iput32 n 104 0 )
    ( e4_iput16 n 118 0 )
    ( e4_iset_blocks v n - ( e4_iblocks v n ) . v spb )
    ? > refs 1 {
        ( e4_cput32 v slot 4 - refs 1 )
        ? . v csum {
            // h_checksum (at 0x10): crc32c(seed, block number, block with
            // the field zeroed).
            ( e4_cput32 v slot 16 0 )
            : i c ( _e4_crc_range ( _e4_crc_le64 . v seed b ) . v cbuf ( e4_slot_off v slot ) . v bs )
            ( e4_cput32 v slot 16 c )
        } {}
        ( e4_cache_dirty v slot )
        ^ 0
    } {}
    ^ ( e4_bfree v b 1 )
}
