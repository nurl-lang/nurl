// stdlib/fs/ext4dir.nu — ext4 directories: reading a directory block,
// finding a name (linearly, or through the htree index when the
// directory has one), listing, and — in the write half below — adding
// and removing names, keeping an htree index valid as it changes.
//
// A DIRECTORY BLOCK is a run of records: inode (u32), record length
// (u16), name length (u8), file type (u8), name. The record lengths tile
// the block exactly. With metadata_csum a leaf block ends in a 12-byte
// fake record (inode 0, length 12, type 0xDE) holding the block's
// checksum. Every record is checked before its name is read: a length
// that does not tile, a name that overruns its record, an inode number
// outside the volume — each is `fs_ecorrupt`, and the directory is not
// read further.
//
// AN INDEXED DIRECTORY (EXT4_INDEX_FL) has, in its block 0, an htree
// root after the `.` and `..` records: a hash version, a depth, and
// sorted (hash, block) pairs; deeper index nodes look like an empty
// record spanning the block followed by more pairs. Leaves are ordinary
// directory blocks. A linear scan of an indexed directory therefore
// sees every name (index blocks read as empty), which is how listing
// works; lookups go through the index.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/fs/fserr.nu`
$ `stdlib/fs/ext4core.nu`

@ e4_ft_unknown → i { ^ 0 }

@ e4_ft_reg → i { ^ 1 }

@ e4_ft_dir → i { ^ 2 }

@ e4_ft_symlink → i { ^ 7 }

@ e4_name_max → i { ^ 255 }

// The checksum tail of a leaf block, if this block has one.
@ __e4_has_dtail * Ext4Vol v i slot → b {
    : i t - . v bs 12
    ? != ( e4_c32 v slot t ) 0 { ^ F } {}
    ? != ( e4_c16 v slot + t 4 ) 12 { ^ F } {}
    ? != ( e4_c8 v slot + t 6 ) 0 { ^ F } {}
    ^ == ( e4_c8 v slot + t 7 ) 222  // 0xDE
}

@ __e4_dtail_csum * Ext4Vol v i slot i iseed → i {
    ^ ( __e4_crc_range iseed . v cbuf ( e4_slot_off v slot ) - . v bs 12 )
}

// How many bytes of the block hold records: bs, or bs - 12 when the block
// carries a checksum tail. -1 when the block cannot be a valid leaf of
// this directory: a checksum that fails, or a missing tail on a volume
// that needs one (an index node of an indexed directory excepted — its
// checksum lives elsewhere, and it holds no names).
@ e4_dir_limit * Ext4Vol v i slot i iseed b indexed → i {
    ? ! . v csum { ^ . v bs } {}
    ? ( __e4_has_dtail v slot ) {
        ? != ( e4_c32 v slot - . v bs 4 ) ( __e4_dtail_csum v slot iseed ) { ^ - 0 1 } {}
        ^ - . v bs 12
    } {}
    ? indexed { ^ . v bs } {}
    ^ - 0 1
}

// Check the record at `off` of a block whose records end at `limit`.
// Returns its length, or -1.
@ e4_dent_check * Ext4Vol v i slot i off i limit → i {
    ? > + off 8 limit { ^ - 0 1 } {}
    : i rl ( e4_c16 v slot + off 4 )
    : i nl ( e4_c8 v slot + off 6 )
    ? < rl 12 { ^ - 0 1 } {}
    ? != 0 & rl 3 { ^ - 0 1 } {}
    ? > rl - limit off { ^ - 0 1 } {}
    ? > + nl 8 rl { ^ - 0 1 } {}
    : i ino ( e4_c32 v slot off )
    ? && != ino 0 ! ( e4_ino_ok v ino ) { ^ - 0 1 } {}
    ^ rl
}

// Does the record at `off` name `name` (len bytes at noff)?
@ __e4_dent_is * Ext4Vol v i slot i off ( Vec u ) name i noff i len → b {
    ? == ( e4_c32 v slot off ) 0 { ^ F } {}
    ? != ( e4_c8 v slot + off 6 ) len { ^ F } {}
    : i base + ( e4_slot_off v slot ) + off 8
    ^ ( slice_bytes_eq ( slice_window [u] ( slice_from_vec [u] . v cbuf ) base len ) ( slice_window [u] ( slice_from_vec [u] name ) noff len ) )
}

: E4Dent {
    i ino  // 0 = not found
    i ftype
    i lblk  // where the record is: the directory's logical block …
    i off  // … and the byte inside it
    i err
}

@ __e4_dent_none i err → E4Dent { ^ @ E4Dent { 0 0 0 0 err } }

// Read logical block `lblk` of directory `d` into the cache. Directories
// have no holes: a hole is corruption.
@ e4_dir_block * Ext4Vol v Ext4Ino d i lblk → i {
    : E4Map m ( e4_bmap v d lblk )
    ? < . m err 0 { ^ . m err } {}
    ? | == . m pblk 0 . m unwritten { ^ ( fs_ecorrupt ) } {}
    : i slot ( e4_cache_get v . m pblk )
    ? < slot 0 { ^ ( fs_eio ) } {}
    ^ slot
}

@ e4_dir_nblocks * Ext4Vol v Ext4Ino d → i {
    : i sz ( e4_isize d )
    ^ / + sz - . v bs 1 . v bs
}

// Search one leaf block for the name.
@ __e4_leaf_find * Ext4Vol v Ext4Ino d i lblk ( Vec u ) name i noff i len i iseed b indexed → E4Dent {
    : i slot ( e4_dir_block v d lblk )
    ? < slot 0 { ^ ( __e4_dent_none slot ) } {}
    : i limit ( e4_dir_limit v slot iseed indexed )
    ? < limit 0 { ^ ( __e4_dent_none ( fs_ecorrupt ) ) } {}
    : ~ i off 0
    ~ < off limit {
        : i rl ( e4_dent_check v slot off limit )
        ? < rl 0 { ^ ( __e4_dent_none ( fs_ecorrupt ) ) } {}
        ? ( __e4_dent_is v slot off name noff len ) {
            ^ @ E4Dent { ( e4_c32 v slot off ) ( e4_c8 v slot + off 7 ) lblk off 0 }
        } {}
        = off + off rl
    }
    ^ ( __e4_dent_none 0 )
}

@ __e4_dir_find_linear * Ext4Vol v Ext4Ino d ( Vec u ) name i noff i len i iseed b indexed → E4Dent {
    : i nb ( e4_dir_nblocks v d )
    : ~ i lb 0
    ~ < lb nb {
        : E4Dent r ( __e4_leaf_find v d lb name noff len iseed indexed )
        ? | < . r err 0 != . r ino 0 { ^ r } {}
        = lb + lb 1
    }
    ^ ( __e4_dent_none 0 )
}

// ── the htree index ─────────────────────────────────────────────────

// Where an index node's (limit, count) pair sits: after the root's
// `.`/`..` records and its info block, or after a node's fake record.
@ __e4_dx_count_off * Ext4Vol v i slot b root → i {
    ? root { ^ + 24 ( e4_c8 v slot 29 ) } {}
    ^ 8
}

// The limit an index node must have (Linux computes it the same way;
// a node claiming more entries than fit would index past its block).
@ __e4_dx_limit * Ext4Vol v i coff → i {
    : i room - . v bs coff
    ^ / ? . v csum - room 8 room 8
}

@ __e4_dx_csum * Ext4Vol v i slot i coff i iseed → i {
    : i count ( e4_c16 v slot + coff 2 )
    : i limit ( e4_c16 v slot coff )
    : i toff + coff * limit 8
    : ~ i c ( __e4_crc_range iseed . v cbuf ( e4_slot_off v slot ) + coff * count 8 )
    = c ( __e4_crc_range c . v cbuf + ( e4_slot_off v slot ) toff 4 )
    ^ c
}

// Validate an index node; its count, or -1.
@ __e4_dx_check * Ext4Vol v i slot b root i iseed → i {
    : i coff ( __e4_dx_count_off v slot root )
    ? > + coff 8 . v bs { ^ - 0 1 } {}
    : i limit ( e4_c16 v slot coff )
    : i count ( e4_c16 v slot + coff 2 )
    ? != limit ( __e4_dx_limit v coff ) { ^ - 0 1 } {}
    ? | == count 0 > count limit { ^ - 0 1 } {}
    ? . v csum {
        : i toff + coff * limit 8
        ? > + toff 8 . v bs { ^ - 0 1 } {}
        ? != ( e4_c32 v slot + toff 4 ) ( __e4_dx_csum v slot coff iseed ) { ^ - 0 1 } {}
    } {}
    ^ count
}

// The root's facts: hash version (with the unsigned adjustment) and
// depth; -1 in `hv` when the root is not one this code can follow.
@ __e4_dx_root * Ext4Vol v i slot ( Vec i ) out → b {
    ( vec_clear [i] out )
    // `.` then `..`, whose record runs to the end of the block.
    ? != ( e4_c16 v slot 4 ) 12 { ^ F } {}
    ? != ( e4_c16 v slot 16 ) - . v bs 12 { ^ F } {}
    ? != ( e4_c32 v slot 24 ) 0 { ^ F } {}
    : i hv ( e4_c8 v slot 28 )
    : i ilen ( e4_c8 v slot 29 )
    : i levels ( e4_c8 v slot 30 )
    ? != ilen 8 { ^ F } {}
    : i maxlv ? != 0 & . v finc ( e4_inc_largedir ) 2 1
    ? > levels maxlv { ^ F } {}
    ? > hv 2 { ^ F } {}
    // s_flags bit 1 (0x2): this volume hashes unsigned.
    : i unsig ? != 0 & ( __e4_sb32 v 352 ) 2 3 0
    ( vec_push [i] out + hv unsig )
    ( vec_push [i] out levels )
    ^ T
}

// The entry of a node to descend through for `hash`: the last one whose
// hash is <= it (entry 0's hash is implicitly 0). Entries must be sorted;
// a node that is not is corrupt.
@ __e4_dx_pick * Ext4Vol v i slot i coff i count i hash → i {
    : ~ i k 1
    : ~ i pick 0
    : ~ i prev 0
    ~ < k count {
        : i h ( e4_c32 v slot + coff * k 8 )
        ? < h prev { ^ - 0 1 } {}
        = prev h
        ? <= h hash { = pick k } {}
        = k + k 1
    }
    ^ pick
}

@ __e4_dx_entry_blk * Ext4Vol v i slot i coff i k → i { ^ ( e4_c32 v slot + + coff * k 8 4 ) }

@ __e4_dx_entry_hash * Ext4Vol v i slot i coff i k → i {
    ? == k 0 { ^ 0 } {}
    ^ ( e4_c32 v slot + coff * k 8 )
}

// Find through the index. The path from the root is kept (block, entry,
// count per level) so that a run of equal hashes continuing into the
// next leaf — a collision, marked by bit 0 of the next entry's hash —
// is followed even across index nodes.
@ __e4_dx_find * Ext4Vol v Ext4Ino d ( Vec u ) name i noff i len i iseed → E4Dent {
    : i slot0 ( e4_dir_block v d 0 )
    ? < slot0 0 { ^ ( __e4_dent_none slot0 ) } {}
    : ( Vec i ) info ( vec_new [i] )
    ? ! ( __e4_dx_root v slot0 info ) { ^ ( __e4_dent_none ( fs_ecorrupt ) ) } {}
    : i hv ( __e4_vi info 0 )
    : i levels ( __e4_vi info 1 )
    : i hash ( e4_dirhash v name noff len hv )
    ? < hash 0 { ^ ( __e4_dent_none ( fs_eopnotsupp ) ) } {}
    : i nb ( e4_dir_nblocks v d )
    // path: per level, (logical block, chosen entry, count)
    : ( Vec i ) pblk ( vec_new [i] )
    : ( Vec i ) pent ( vec_new [i] )
    : ( Vec i ) pcnt ( vec_new [i] )
    : ~ i lblk 0
    : ~ i lv 0
    ~ <= lv levels {
        : i slot ( e4_dir_block v d lblk )
        ? < slot 0 { ^ ( __e4_dent_none slot ) } {}
        : b root == lv 0
        : i count ( __e4_dx_check v slot root iseed )
        ? < count 0 { ^ ( __e4_dent_none ( fs_ecorrupt ) ) } {}
        : i coff ( __e4_dx_count_off v slot root )
        : i k ( __e4_dx_pick v slot coff count hash )
        ? < k 0 { ^ ( __e4_dent_none ( fs_ecorrupt ) ) } {}
        ( vec_push [i] pblk lblk )
        ( vec_push [i] pent k )
        ( vec_push [i] pcnt count )
        = lblk ( __e4_dx_entry_blk v slot coff k )
        ? | <= lblk 0 >= lblk nb { ^ ( __e4_dent_none ( fs_ecorrupt ) ) } {}
        = lv + lv 1
    }
    // Leaves, in hash order, for as long as the hash run continues.
    : ~ i guard 0
    ~ T {
        : E4Dent r ( __e4_leaf_find v d lblk name noff len iseed T )
        ? | < . r err 0 != . r ino 0 { ^ r } {}
        // Step to the next leaf: the deepest level with an entry left.
        : ~ i up levels
        : ~ b found F
        ~ & >= up 0 ! found {
            : i k + ( __e4_vi pent up ) 1
            ? < k ( __e4_vi pcnt up ) { = found T } { = up - up 1 }
        }
        ? ! found { ^ ( __e4_dent_none 0 ) } {}
        : i k + ( __e4_vi pent up ) 1
        : b _p ( vec_set [i] pent up k )
        : i slotu ( e4_dir_block v d ( __e4_vi pblk up ) )
        ? < slotu 0 { ^ ( __e4_dent_none slotu ) } {}
        : i coffu ( __e4_dx_count_off v slotu == up 0 )
        : i nh ( __e4_dx_entry_hash v slotu coffu k )
        // Only a continued run (bit 0) of the same hash goes on.
        ? | == 0 & nh 1 != & nh 4294967294 hash { ^ ( __e4_dent_none 0 ) } {}
        = lblk ( __e4_dx_entry_blk v slotu coffu k )
        ? | <= lblk 0 >= lblk nb { ^ ( __e4_dent_none ( fs_ecorrupt ) ) } {}
        // Below that level, the leftmost path.
        : ~ i dl + up 1
        ~ <= dl levels {
            : i s2 ( e4_dir_block v d lblk )
            ? < s2 0 { ^ ( __e4_dent_none s2 ) } {}
            : i c2 ( __e4_dx_check v s2 F iseed )
            ? < c2 0 { ^ ( __e4_dent_none ( fs_ecorrupt ) ) } {}
            : b _b ( vec_set [i] pblk dl lblk )
            : b _e ( vec_set [i] pent dl 0 )
            : b _c ( vec_set [i] pcnt dl c2 )
            = lblk ( __e4_dx_entry_blk v s2 8 0 )
            ? | <= lblk 0 >= lblk nb { ^ ( __e4_dent_none ( fs_ecorrupt ) ) } {}
            = dl + dl 1
        }
        // Each step consumes an entry, so the walk ends; the guard is a
        // second line against a crafted tree.
        = guard + guard 1
        ? > guard nb { ^ ( __e4_dent_none ( fs_ecorrupt ) ) } {}
    }
    ^ ( __e4_dent_none 0 )
}

@ e4_dir_indexed Ext4Ino d → b { ^ != 0 & ( e4_iflags d ) ( e4_fl_index ) }

// Find `len` bytes of `name` (at `noff`) in directory `d`.
@ e4_dir_find * Ext4Vol v Ext4Ino d ( Vec u ) name i noff i len → E4Dent {
    ? ! ( e4_iis_dir d ) { ^ ( __e4_dent_none ( fs_enotdir ) ) } {}
    ? | <= len 0 > len ( e4_name_max ) { ^ ( __e4_dent_none ( fs_enoent ) ) } {}
    : i iseed ( e4_iseed v . d ino ( e4_igen d ) )
    ? && ( e4_dir_indexed d ) != 0 & . v fcompat ( e4_compat_dir_index ) {
        ^ ( __e4_dx_find v d name noff len iseed )
    } {}
    ^ ( __e4_dir_find_linear v d name noff len iseed ( e4_dir_indexed d ) )
}

// ── listing ─────────────────────────────────────────────────────────
//
// A cursor is (logical block, byte offset); `e4_dir_next` returns the
// next live record at or after it and advances. Index blocks read as
// empty, so an indexed directory lists through the same walk.

: E4Cursor {
    i lblk
    i off
}

// The next name: its inode (0 at the end, < 0 on error); the name goes
// into `out`, the file type into `ft` (one element).
@ e4_dir_next * Ext4Vol v Ext4Ino d inout E4Cursor c String out ( Vec i ) ft → i {
    ( string_clear out )
    ( vec_clear [i] ft )
    : i nb ( e4_dir_nblocks v d )
    : i iseed ( e4_iseed v . d ino ( e4_igen d ) )
    : b indexed ( e4_dir_indexed d )
    ~ < . c lblk nb {
        : i slot ( e4_dir_block v d . c lblk )
        ? < slot 0 { ^ slot } {}
        : i limit ( e4_dir_limit v slot iseed indexed )
        ? < limit 0 { ^ ( fs_ecorrupt ) } {}
        ~ < . c off limit {
            : i off . c off
            : i rl ( e4_dent_check v slot off limit )
            ? < rl 0 { ^ ( fs_ecorrupt ) } {}
            = . c off + off rl
            : i ino ( e4_c32 v slot off )
            ? != ino 0 {
                : i nl ( e4_c8 v slot + off 6 )
                : i base + ( e4_slot_off v slot ) + off 8
                ( string_push_window out ( slice_from_vec [u] . v cbuf ) base nl )
                ( vec_push [i] ft ( e4_c8 v slot + off 7 ) )
                ^ ino
            } {}
        }
        = . c lblk + . c lblk 1
        = . c off 0
    }
    ^ 0
}
