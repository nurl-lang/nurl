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
$ `stdlib/std/bytes.nu`
$ `stdlib/fs/fserr.nu`
$ `stdlib/fs/ext4core.nu`
$ `stdlib/fs/ext4alloc.nu`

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
    ^ ( _e4_crc_range iseed . v cbuf ( e4_slot_off v slot ) - . v bs 12 )
}

// How many bytes of the block hold records: bs, or bs - 12 when the block
// carries a checksum tail. -1 when the block cannot be a valid leaf of
// this directory: a checksum that fails, or a missing tail on a volume
// that needs one (an index node of an indexed directory excepted — its
// checksum lives elsewhere, and it holds no names).
@ e4_dir_limit * Ext4Vol v i slot i iseed b indexed i ino → i {
    ? ! . v csum { ^ . v bs } {}
    ? ( __e4_has_dtail v slot ) {
        ? ! ( e4_slot_checked v slot 1 ino ) {
            ? != ( e4_c32 v slot - . v bs 4 ) ( __e4_dtail_csum v slot iseed ) { ^ - 0 1 } {}
            ( e4_slot_mark v slot 1 ino )
        } {}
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
    : i limit ( e4_dir_limit v slot iseed indexed . d ino )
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
    : ~ i c ( _e4_crc_range iseed . v cbuf ( e4_slot_off v slot ) + coff * count 8 )
    = c ( _e4_crc_range c . v cbuf + ( e4_slot_off v slot ) toff 4 )
    // … and four zero bytes standing in for the checksum field itself
    // (Linux's ext4_dx_csum hashes a dummy word there).
    ^ ( _e4_crc_le32 c 0 )
}

// Validate an index node; its count, or -1.
@ __e4_dx_check * Ext4Vol v i slot b root i iseed i ino → i {
    : i coff ( __e4_dx_count_off v slot root )
    ? > + coff 8 . v bs { ^ - 0 1 } {}
    : i limit ( e4_c16 v slot coff )
    : i count ( e4_c16 v slot + coff 2 )
    ? != limit ( __e4_dx_limit v coff ) { ^ - 0 1 } {}
    ? | == count 0 > count limit { ^ - 0 1 } {}
    ? && . v csum ! ( e4_slot_checked v slot 2 ino ) {
        : i toff + coff * limit 8
        ? > + toff 8 . v bs { ^ - 0 1 } {}
        ? != ( e4_c32 v slot + toff 4 ) ( __e4_dx_csum v slot coff iseed ) { ^ - 0 1 } {}
        ( e4_slot_mark v slot 2 ino )
    } {}
    ^ count
}

// What the volume's char signedness adds to a hash version: s_flags bit 1
// (0x2) says that it hashes unsigned.
@ __e4_hash_unsigned * Ext4Vol v → i { ^ ? != 0 & ( _e4_sb32 v 352 ) 2 3 0 }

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
    ( vec_push [i] out + hv ( __e4_hash_unsigned v ) )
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
    : i hv ( _e4_vi info 0 )
    : i levels ( _e4_vi info 1 )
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
        : i count ( __e4_dx_check v slot root iseed . d ino )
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
            : i k + ( _e4_vi pent up ) 1
            ? < k ( _e4_vi pcnt up ) { = found T } { = up - up 1 }
        }
        ? ! found { ^ ( __e4_dent_none 0 ) } {}
        : i k + ( _e4_vi pent up ) 1
        : b _p ( vec_set [i] pent up k )
        : i slotu ( e4_dir_block v d ( _e4_vi pblk up ) )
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
            : i c2 ( __e4_dx_check v s2 F iseed . d ino )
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
    // `.` and `..` are always the first two records of block 0 — in an
    // indexed directory too, where they sit in front of the index root
    // and are in no leaf the index names.
    ? && <= len 2 == # i ( vec_at [u] name noff ) 46 {
        ? | == len 1 == # i ( vec_at [u] name + noff 1 ) 46 {
            ^ ( __e4_leaf_find v d 0 name noff len iseed ( e4_dir_indexed d ) )
        } {}
    } {}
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
        : i limit ( e4_dir_limit v slot iseed indexed . d ino )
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

// ── writing ─────────────────────────────────────────────────────────

// The room a record for a `len`-byte name takes.
@ e4_rec_size i len → i { ^ & + 11 len ^^ 3 4294967295 }

// Reseal a leaf block's checksum tail (metadata_csum) and mark it dirty.
@ _e4_leaf_seal * Ext4Vol v i slot i iseed → v {
    ? && . v csum ( __e4_has_dtail v slot ) {
        ( e4_cput32 v slot - . v bs 4 ( __e4_dtail_csum v slot iseed ) )
    } {}
    ( e4_cache_dirty v slot )
}

// Write a record at `off`: inode, record length, name, file type.
@ _e4_dent_write * Ext4Vol v i slot i off i ino i rl ( Vec u ) name i noff i len i ft → v {
    ( e4_cput32 v slot off ino )
    ( e4_cput16 v slot + off 4 rl )
    ( e4_cput8 v slot + off 6 len )
    // Without the filetype feature byte 7 is the high byte of a 16-bit
    // name length, and must stay 0.
    ( e4_cput8 v slot + off 7 ? != 0 & . v finc ( e4_inc_filetype ) ft 0 )
    ( _e4_copy . v cbuf + + ( e4_slot_off v slot ) off 8 name noff len )
}

// Put a record into leaf `lblk` if it has room: 1 = done, 0 = no room.
@ __e4_leaf_insert * Ext4Vol v Ext4Ino d i lblk ( Vec u ) name i noff i len i ino i ft i iseed → i {
    : i slot ( e4_dir_block v d lblk )
    ? < slot 0 { ^ slot } {}
    : i limit ( e4_dir_limit v slot iseed ( e4_dir_indexed d ) . d ino )
    ? < limit 0 { ^ ( fs_ecorrupt ) } {}
    : i need ( e4_rec_size len )
    : ~ i off 0
    ~ < off limit {
        : i rl ( e4_dent_check v slot off limit )
        ? < rl 0 { ^ ( fs_ecorrupt ) } {}
        : i cur ( e4_c32 v slot off )
        ? && == cur 0 >= rl need {
            ( _e4_dent_write v slot off ino rl name noff len ft )
            ( _e4_leaf_seal v slot iseed )
            ^ 1
        } {}
        ? != cur 0 {
            : i used ( e4_rec_size ( e4_c8 v slot + off 6 ) )
            ? >= - rl used need {
                ( e4_cput16 v slot + off 4 used )
                ( _e4_dent_write v slot + off used ino - rl used name noff len ft )
                ( _e4_leaf_seal v slot iseed )
                ^ 1
            } {}
        } {}
        = off + off rl
    }
    ^ 0
}

// Lay out an empty leaf in `slot`: one unused record spanning the block,
// and the checksum tail.
@ __e4_leaf_init * Ext4Vol v i slot i iseed → v {
    ( _e4_zero . v cbuf ( e4_slot_off v slot ) . v bs )
    : i limit ? . v csum - . v bs 12 . v bs
    ( e4_cput32 v slot 0 0 )
    ( e4_cput16 v slot 4 limit )
    ? . v csum {
        : i t - . v bs 12
        ( e4_cput16 v slot + t 4 12 )
        ( e4_cput8 v slot + t 7 222 )
    } {}
    ( _e4_leaf_seal v slot iseed )
}

// Give directory `d` one more block, at its end; its logical number, or
// -errno. The inode (size, blocks, tree) changes; the caller writes it.
@ _e4_dir_grow * Ext4Vol v Ext4Ino d i iseed → i {
    : i lb ( e4_dir_nblocks v d )
    : ~ i goal 0
    ? > lb 0 {
        : E4Map m ( e4_bmap v d - lb 1 )
        ? && >= . m err 0 > . m pblk 0 { = goal + . m pblk 1 } {}
    } {}
    : E4Run r ( e4_balloc v goal 1 )
    ? < . r err 0 { ^ . r err } {}
    : i rc ( e4_ext_insert v d lb . r start 1 F )
    ? < rc 0 { ^ rc } {}
    ( e4_iset_blocks v d + ( e4_iblocks v d ) . v spb )
    ( e4_iset_size d * + lb 1 . v bs )
    : i slot ( e4_cache_new v . r start )
    ? < slot 0 { ^ ( fs_eio ) } {}
    ( __e4_leaf_init v slot iseed )
    ^ lb
}

// Add `name` → `ino` to directory `d` (which must not hold the name).
// The caller writes the directory inode back.
@ e4_dir_add * Ext4Vol v Ext4Ino d ( Vec u ) name i noff i len i ino i ft → i {
    ( e4_lookups_forget v )
    ? | <= len 0 > len ( e4_name_max ) { ^ ( fs_enametoolong ) } {}
    : i iseed ( e4_iseed v . d ino ( e4_igen d ) )
    ? && ( e4_dir_indexed d ) != 0 & . v fcompat ( e4_compat_dir_index ) {
        ^ ( __e4_dx_add v d name noff len ino ft iseed )
    } {}
    ? ( e4_dir_indexed d ) {
        // An index this volume does not claim to keep (no dir_index
        // feature) is dropped, as Linux does: the directory is read and
        // written linearly from here on.
        ( e4_iput32 d 32 & ( e4_iflags d ) ^^ ( e4_fl_index ) 4294967295 )
    } {}
    : i nb ( e4_dir_nblocks v d )
    : ~ i lb 0
    ~ < lb nb {
        : i r ( __e4_leaf_insert v d lb name noff len ino ft iseed )
        ? != r 0 { ^ ? < r 0 r 0 } {}
        = lb + lb 1
    }
    // (Only under a journal. The names move to other blocks, and a power loss
    // half way would leave a volume that cannot replay the rest without them.)
    ? && && == nb 1 . v jrnl != 0 & . v fcompat ( e4_compat_dir_index ) {
        : i made ( __e4_dx_make v d iseed )
        ? < made 0 { ^ made } {}
        ? > made 0 { ^ ( __e4_dx_add v d name noff len ino ft iseed ) } {}
    } {}
    : i nl ( _e4_dir_grow v d iseed )
    ? < nl 0 { ^ nl } {}
    : i r2 ( __e4_leaf_insert v d nl name noff len ino ft iseed )
    ? < r2 0 { ^ r2 } {}
    ? == r2 0 { ^ ( fs_ecorrupt ) } {}
    ^ 0
}

// Remove the record `de` names (found by e4_dir_find): merged into the
// record before it, or marked unused when it is the first in its block.
@ e4_dir_remove * Ext4Vol v Ext4Ino d E4Dent de → i {
    ( e4_lookups_forget v )
    : i iseed ( e4_iseed v . d ino ( e4_igen d ) )
    : i slot ( e4_dir_block v d . de lblk )
    ? < slot 0 { ^ slot } {}
    : i limit ( e4_dir_limit v slot iseed ( e4_dir_indexed d ) . d ino )
    ? < limit 0 { ^ ( fs_ecorrupt ) } {}
    : ~ i off 0
    : ~ i prev - 0 1
    ~ < off . de off {
        : i rl ( e4_dent_check v slot off limit )
        ? < rl 0 { ^ ( fs_ecorrupt ) } {}
        = prev off
        = off + off rl
    }
    ? != off . de off { ^ ( fs_ecorrupt ) } {}
    : i rl ( e4_dent_check v slot off limit )
    ? < rl 0 { ^ ( fs_ecorrupt ) } {}
    ? >= prev 0 {
        ( e4_cput16 v slot + prev 4 + ( e4_c16 v slot + prev 4 ) rl )
    } {
        ( e4_cput32 v slot off 0 )
    }
    ( _e4_leaf_seal v slot iseed )
    ^ 0
}

// Point the record `de` names at another inode (rename over an existing
// name; a moved directory's `..`).
@ e4_dir_retarget * Ext4Vol v Ext4Ino d E4Dent de i ino i ft → i {
    ( e4_lookups_forget v )
    : i iseed ( e4_iseed v . d ino ( e4_igen d ) )
    : i slot ( e4_dir_block v d . de lblk )
    ? < slot 0 { ^ slot } {}
    ( e4_cput32 v slot . de off ino )
    ( e4_cput8 v slot + . de off 7 ? != 0 & . v finc ( e4_inc_filetype ) ft 0 )
    // Block 0 of an indexed directory is the index root, whose checksum
    // covers the `..` record too.
    ? && == . de lblk 0 && ( e4_dir_indexed d ) ! ( __e4_has_dtail v slot ) {
        ( __e4_dx_seal v slot T iseed )
        ^ 0
    } {}
    ( _e4_leaf_seal v slot iseed )
    ^ 0
}

// Does directory `d` hold anything besides `.` and `..`?
@ e4_dir_empty * Ext4Vol v Ext4Ino d → i {
    : ~ E4Cursor c @ E4Cursor { 0 0 }
    : String nm ( string_new )
    : ( Vec i ) ft ( vec_new [i] )
    ~ T {
        : i ino ( e4_dir_next v d c nm ft )
        ? < ino 0 { ^ ino } {}
        ? == ino 0 { ^ 1 } {}
        : ( Slice u ) b ( string_bytes nm )
        : i n ( slice_len [u] b )
        : b dots | && == n 1 == # i ( slice_at [u] b 0 ) 46 && == n 2 && == # i ( slice_at [u] b 0 ) 46 == # i ( slice_at [u] b 1 ) 46
        ? ! dots { ^ 0 } {}
    }
    ^ 1
}

// ── keeping an htree index valid ────────────────────────────────────
//
// Inserting into an indexed directory: find the leaf the name's hash
// belongs to (as a lookup does) and put it there. A full leaf is split —
// its records sorted by hash, the upper half moved to a new block, and
// an index entry for that block added to the node above; a full index
// node is split the same way into its parent; a full root grows the tree
// a level (up to the format's limit: two levels, three with largedir).
// Then the insert starts over, which now finds room.

@ __e4_dx_seal * Ext4Vol v i slot b root i iseed → v {
    ? . v csum {
        : i coff ( __e4_dx_count_off v slot root )
        : i limit ( e4_c16 v slot coff )
        : i toff + coff * limit 8
        ( e4_cput32 v slot toff 0 )
        ( e4_cput32 v slot + toff 4 ( __e4_dx_csum v slot coff iseed ) )
    } {}
    ( e4_cache_dirty v slot )
}

// The index path for `hash`: per level, the node's logical block and the
// entry chosen; the leaf's logical block last in `node`.
@ __e4_dx_path * Ext4Vol v Ext4Ino d i hash i levels i iseed ( Vec i ) node ( Vec i ) pos → i {
    ( vec_clear [i] node )
    ( vec_clear [i] pos )
    : i nb ( e4_dir_nblocks v d )
    : ~ i lblk 0
    : ~ i lv 0
    ~ <= lv levels {
        : i slot ( e4_dir_block v d lblk )
        ? < slot 0 { ^ slot } {}
        : i count ( __e4_dx_check v slot == lv 0 iseed . d ino )
        ? < count 0 { ^ ( fs_ecorrupt ) } {}
        : i coff ( __e4_dx_count_off v slot == lv 0 )
        : i k ( __e4_dx_pick v slot coff count hash )
        ? < k 0 { ^ ( fs_ecorrupt ) } {}
        ( vec_push [i] node lblk )
        ( vec_push [i] pos k )
        = lblk ( __e4_dx_entry_blk v slot coff k )
        ? | <= lblk 0 >= lblk nb { ^ ( fs_ecorrupt ) } {}
        = lv + lv 1
    }
    ( vec_push [i] node lblk )
    ^ 0
}

@ __e4_dx_full * Ext4Vol v Ext4Ino d i lblk b root → i {
    : i slot ( e4_dir_block v d lblk )
    ? < slot 0 { ^ slot } {}
    : i coff ( __e4_dx_count_off v slot root )
    ^ ? >= ( e4_c16 v slot + coff 2 ) ( e4_c16 v slot coff ) 1 0
}

// Insert (hash, block) into index node `lblk` after entry `at`.
@ __e4_dx_insert_entry * Ext4Vol v Ext4Ino d i lblk b root i at i hash i child i iseed → i {
    : i slot ( e4_dir_block v d lblk )
    ? < slot 0 { ^ slot } {}
    : i coff ( __e4_dx_count_off v slot root )
    : i count ( e4_c16 v slot + coff 2 )
    ? >= count ( e4_c16 v slot coff ) { ^ ( fs_ecorrupt ) } {}
    : ~ i k - count 1
    ~ > k at {
        ( e4_cput32 v slot + coff * + k 1 8 ( e4_c32 v slot + coff * k 8 ) )
        ( e4_cput32 v slot + + coff * + k 1 8 4 ( e4_c32 v slot + + coff * k 8 4 ) )
        = k - k 1
    }
    ( e4_cput32 v slot + coff * + at 1 8 hash )
    ( e4_cput32 v slot + + coff * + at 1 8 4 child )
    ( e4_cput16 v slot + coff 2 + count 1 )
    ( __e4_dx_seal v slot root iseed )
    ^ 0
}

// A fresh index node (not the root) in a new block at the directory's
// end: its logical block, or -errno.
@ __e4_dx_new_node * Ext4Vol v Ext4Ino d i iseed → i {
    : i lb ( _e4_dir_grow v d iseed )
    ? < lb 0 { ^ lb } {}
    : i slot ( e4_dir_block v d lb )
    ? < slot 0 { ^ slot } {}
    ( _e4_zero . v cbuf ( e4_slot_off v slot ) . v bs )
    ( e4_cput32 v slot 0 0 )
    ( e4_cput16 v slot 4 . v bs )
    ( e4_cput16 v slot 8 ( __e4_dx_limit v 8 ) )
    ( e4_cput16 v slot 10 0 )
    ( e4_cache_dirty v slot )
    ^ lb
}

// Move entries [from, count) of index node `src` into the empty node
// `dst`.
@ __e4_dx_move * Ext4Vol v Ext4Ino d i src b sroot i from i dst i iseed → i {
    : i ss ( e4_dir_block v d src )
    ? < ss 0 { ^ ss } {}
    : i scoff ( __e4_dx_count_off v ss sroot )
    : i count ( e4_c16 v ss + scoff 2 )
    : ( Vec i ) moved ( vec_new [i] )
    : ~ i k from
    ~ < k count {
        ( vec_push [i] moved ( e4_c32 v ss + scoff * k 8 ) )
        ( vec_push [i] moved ( e4_c32 v ss + + scoff * k 8 4 ) )
        = k + k 1
    }
    ( e4_cput16 v ss + scoff 2 from )
    ( __e4_dx_seal v ss sroot iseed )
    : i ds ( e4_dir_block v d dst )
    ? < ds 0 { ^ ds } {}
    : i m / ( vec_len [i] moved ) 2
    = k 0
    ~ < k m {
        // Entry 0's hash field is the (limit, count) pair: skipped.
        ? > k 0 { ( e4_cput32 v ds + 8 * k 8 ( _e4_vi moved * k 2 ) ) } {}
        ( e4_cput32 v ds + + 8 * k 8 4 ( _e4_vi moved + * k 2 1 ) )
        = k + k 1
    }
    ( e4_cput16 v ds 10 m )
    ( __e4_dx_seal v ds F iseed )
    ^ 0
}

// Add a level under the root: the root's entries move to a new node and
// the root points at it alone.
@ __e4_dx_add_level * Ext4Vol v Ext4Ino d i iseed → i {
    : i nn ( __e4_dx_new_node v d iseed )
    ? < nn 0 { ^ nn } {}
    : i first_hash 0
    : i r ( __e4_dx_move v d 0 T 0 nn iseed )
    ? < r 0 { ^ r } {}
    // __e4_dx_move left the root with 0 entries; give it the one.
    : i rs ( e4_dir_block v d 0 )
    ? < rs 0 { ^ rs } {}
    : i coff ( __e4_dx_count_off v rs T )
    ( e4_cput32 v rs + coff 4 nn )
    ( e4_cput16 v rs + coff 2 1 )
    ( e4_cput8 v rs 30 + ( e4_c8 v rs 30 ) 1 )
    ( __e4_dx_seal v rs T iseed )
    ^ first_hash
}

// Append the live records of the leaf in `slot`, from `from` to `limit`, to
// `hs` — hash, inode, file type, name offset, name length for each — and
// their names to `names`.
@ __e4_leaf_gather * Ext4Vol v i slot i from i limit i hv ( Vec i ) hs ( Vec u ) names → i {
    : ~ i off from
    ~ < off limit {
        : i rl ( e4_dent_check v slot off limit )
        ? < rl 0 { ^ ( fs_ecorrupt ) } {}
        : i ino ( e4_c32 v slot off )
        ? != ino 0 {
            : i nl ( e4_c8 v slot + off 6 )
            : i at ( vec_len [u] names )
            : i base + + ( e4_slot_off v slot ) off 8
            : ~ i q 0
            ~ < q nl { ( vec_push [u] names ( vec_at [u] . v cbuf + base q ) ) = q + q 1 }
            ( vec_push [i] hs ( e4_dirhash v names at nl hv ) )
            ( vec_push [i] hs ino )
            ( vec_push [i] hs ( e4_c8 v slot + off 7 ) )
            ( vec_push [i] hs at )
            ( vec_push [i] hs nl )
        } {}
        = off + off rl
    }
    ^ 0
}

// Split a full leaf: records sorted by hash, the upper half to a new
// block, and its (hash, block) entry into the index node above.
@ __e4_dx_split_leaf * Ext4Vol v Ext4Ino d i leaf i parent b proot i ppos i hv i iseed → i {
    : ( Vec i ) hs ( vec_new [i] )
    : ( Vec u ) names ( vec_new [u] )
    : i slot ( e4_dir_block v d leaf )
    ? < slot 0 { ^ slot } {}
    : i limit ( e4_dir_limit v slot iseed T . d ino )
    ? < limit 0 { ^ ( fs_ecorrupt ) } {}
    : i got ( __e4_leaf_gather v slot 0 limit hv hs names )
    ? < got 0 { ^ got } {}
    : i cnt / ( vec_len [i] hs ) 5
    ? < cnt 2 { ^ ( fs_ecorrupt ) } {}
    // Sort record indices by hash (insertion sort: a block holds at most
    // a few hundred records).
    : ( Vec i ) ord ( vec_new [i] )
    : ~ i k 0
    ~ < k cnt { ( vec_push [i] ord k ) = k + k 1 }
    = k 1
    ~ < k cnt {
        : i cur ( _e4_vi ord k )
        : i ch ( _e4_vi hs * cur 5 )
        : ~ i j - k 1
        ~ & >= j 0 > ( _e4_vi hs * ( _e4_vi ord j ) 5 ) ch {
            : b _s ( vec_set [i] ord + j 1 ( _e4_vi ord j ) )
            = j - j 1
        }
        : b _t ( vec_set [i] ord + j 1 cur )
        = k + k 1
    }
    : i m / cnt 2
    : i h2 ( _e4_vi hs * ( _e4_vi ord m ) 5 )
    : i hprev ( _e4_vi hs * ( _e4_vi ord - m 1 ) 5 )
    // A run of equal hashes split across the two blocks is marked by bit
    // 0 of the new block's key, so a lookup knows to look in both.
    : i key ? == h2 hprev | h2 1 h2
    : i nl ( _e4_dir_grow v d iseed )
    ? < nl 0 { ^ nl } {}
    // Rewrite both blocks.
    : i r1 ( __e4_leaf_fill v d leaf hs names ord 0 m iseed )
    ? < r1 0 { ^ r1 } {}
    : i r2 ( __e4_leaf_fill v d nl hs names ord m cnt iseed )
    ? < r2 0 { ^ r2 } {}
    ^ ( __e4_dx_insert_entry v d parent proot ppos key nl iseed )
}

// Lay out records ord[from, to) into leaf `lblk`, packed.
@ __e4_leaf_fill * Ext4Vol v Ext4Ino d i lblk ( Vec i ) hs ( Vec u ) names ( Vec i ) ord i from i to i iseed → i {
    : i slot ( e4_dir_block v d lblk )
    ? < slot 0 { ^ slot } {}
    ( __e4_leaf_init v slot iseed )
    : i limit ? . v csum - . v bs 12 . v bs
    : ~ i off 0
    : ~ i k from
    ~ < k to {
        : i r ( _e4_vi ord k )
        : i nl ( _e4_vi hs + * r 5 4 )
        : i rl ? == k - to 1 - limit off ( e4_rec_size nl )
        ? > + off rl limit { ^ ( fs_ecorrupt ) } {}
        ( _e4_dent_write v slot off ( _e4_vi hs + * r 5 1 ) rl names ( _e4_vi hs + * r 5 3 ) nl ( _e4_vi hs + * r 5 2 ) )
        = off + off rl
        = k + k 1
    }
    ( _e4_leaf_seal v slot iseed )
    ^ 0
}

// Give a directory of one full block an index, as Linux does when such a
// directory needs its second block: the names behind `.` and `..` move to
// block 1, and block 0 becomes the root with that one leaf. Without an
// index each name added is looked for, and room for it, in every block. 1 =
// done, 0 = this directory stays as it is (a hash this code does not know,
// or a first block that is not laid out as every directory's is).
@ __e4_dx_make * Ext4Vol v Ext4Ino d i iseed → i {
    ? > . v hashv 2 { ^ 0 } {}
    : i slot ( e4_dir_block v d 0 )
    ? < slot 0 { ^ slot } {}
    : i limit ( e4_dir_limit v slot iseed F . d ino )
    ? < limit 0 { ^ ( fs_ecorrupt ) } {}
    : i dot ( e4_dent_check v slot 0 limit )
    ? || != dot 12 ! ( __e4_dent_is v slot 0 ( bytes_from_str `.` ) 0 1 ) { ^ 0 } {}
    : i dotdot ( e4_dent_check v slot 12 limit )
    ? || < dotdot 12 ! ( __e4_dent_is v slot 12 ( bytes_from_str `..` ) 0 2 ) { ^ 0 } {}
    : ( Vec i ) hs ( vec_new [i] )
    : ( Vec u ) names ( vec_new [u] )
    : i got ( __e4_leaf_gather v slot + 12 dotdot limit + . v hashv ( __e4_hash_unsigned v ) hs names )
    ? < got 0 { ^ got } {}
    : i cnt / ( vec_len [i] hs ) 5
    ? == cnt 0 { ^ 0 } {}
    : i leaf ( _e4_dir_grow v d iseed )
    ? < leaf 0 { ^ leaf } {}
    : ( Vec i ) ord ( vec_new [i] )
    : ~ i k 0
    ~ < k cnt { ( vec_push [i] ord k ) = k + k 1 }
    : i filled ( __e4_leaf_fill v d leaf hs names ord 0 cnt iseed )
    ? < filled 0 { ^ filled } {}
    // The root: `..` runs to the end of the block, and inside it lie the
    // hash version, the info's length (8), the depth (0), and the entries.
    : i root ( e4_dir_block v d 0 )
    ? < root 0 { ^ root } {}
    ( e4_cput16 v root 16 - . v bs 12 )
    ( _e4_zero . v cbuf + ( e4_slot_off v root ) 24 - . v bs 24 )
    ( e4_cput8 v root 28 . v hashv )
    ( e4_cput8 v root 29 8 )
    ( e4_cput16 v root 32 ( __e4_dx_limit v 32 ) )
    ( e4_cput16 v root 34 1 )
    ( e4_cput32 v root 36 leaf )
    ( __e4_dx_seal v root T iseed )
    ( e4_iput32 d 32 | ( e4_iflags d ) ( e4_fl_index ) )
    ^ 1
}

@ __e4_dx_add * Ext4Vol v Ext4Ino d ( Vec u ) name i noff i len i ino i ft i iseed → i {
    : i s0 ( e4_dir_block v d 0 )
    ? < s0 0 { ^ s0 } {}
    : ( Vec i ) info ( vec_new [i] )
    ? ! ( __e4_dx_root v s0 info ) { ^ ( fs_ecorrupt ) } {}
    : i hv ( _e4_vi info 0 )
    : i hash ( e4_dirhash v name noff len hv )
    ? < hash 0 { ^ ( fs_eopnotsupp ) } {}
    : ( Vec i ) node ( vec_new [i] )
    : ( Vec i ) pos ( vec_new [i] )
    : ~ i tries 0
    ~ < tries 8 {
        = tries + tries 1
        : i rs ( e4_dir_block v d 0 )
        ? < rs 0 { ^ rs } {}
        : i levels ( e4_c8 v rs 30 )
        : i rc ( __e4_dx_path v d hash levels iseed node pos )
        ? < rc 0 { ^ rc } {}
        : i leaf ( _e4_vi node + levels 1 )
        : i r ( __e4_leaf_insert v d leaf name noff len ino ft iseed )
        ? < r 0 { ^ r } {}
        ? > r 0 { ^ 0 } {}
        // The leaf is full. The deepest index level with room takes the
        // split from the level below it.
        : ~ i lv levels
        ~ & >= lv 0 == ( __e4_dx_full v d ( _e4_vi node lv ) == lv 0 ) 1 { = lv - lv 1 }
        ? == lv levels {
            : i sp ( __e4_dx_split_leaf v d leaf ( _e4_vi node levels ) == levels 0 ( _e4_vi pos levels ) hv iseed )
            ? < sp 0 { ^ sp } {}
        } {
            ? < lv 0 {
                // Every index level is full, the root too: a level more.
                : i maxlv ? != 0 & . v finc ( e4_inc_largedir ) 2 1
                ? >= levels maxlv { ^ ( fs_enospc ) } {}
                : i al ( __e4_dx_add_level v d iseed )
                ? < al 0 { ^ al } {}
            } {
                // Split index node lv + 1 (full) into node lv (has room).
                : i full ( _e4_vi node + lv 1 )
                : i fs ( e4_dir_block v d full )
                ? < fs 0 { ^ fs } {}
                : i fc ( e4_c16 v fs 10 )
                : i half / fc 2
                : i hkey ( e4_c32 v fs + 8 * half 8 )
                : i nn ( __e4_dx_new_node v d iseed )
                ? < nn 0 { ^ nn } {}
                : i mv ( __e4_dx_move v d full F half nn iseed )
                ? < mv 0 { ^ mv } {}
                : i ie ( __e4_dx_insert_entry v d ( _e4_vi node lv ) == lv 0 ( _e4_vi pos lv ) hkey nn iseed )
                ? < ie 0 { ^ ie } {}
            }
        }
    }
    ^ ( fs_ecorrupt )
}
