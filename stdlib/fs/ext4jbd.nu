// stdlib/fs/ext4jbd.nu — the ext4 journal (jbd2): replaying one a
// crashed writer left behind, and committing this code's own changes
// through it.
//
// THE PROTOCOL, one transaction per commit, nothing held across commits:
//
//   1. File data was written in place before this is called (ordered
//      mode). Freshly allocated data blocks are not reachable from any
//      metadata on the medium yet, so writing them early is invisible
//      until the commit that publishes them.
//   2. The journal superblock gets `s_start`, then a descriptor block
//      (target block numbers), copies of every dirty metadata block,
//      and so on until all are in. FLUSH.
//   3. The commit block. FLUSH. From here a crash is replayed: the
//      transaction is durable.
//   4. Checkpoint: every block written in place. FLUSH.
//   5. The journal superblock gets `s_start = 0` (empty) and the next
//      sequence number. FLUSH.
//
// A crash before 3 leaves the old metadata in place and the journal
// holding an uncommitted transaction, which replay ignores. A crash
// between 3 and 5 is replayed — the same bytes written again, which is
// idempotent. Because the journal is emptied by every commit, it never
// holds two transactions, so no block a later transaction reuses can be
// overwritten by replaying an older one and no revoke records are ever
// needed. (Replay still honours revoke records: other writers use them.)
//
// BLOCKS FREED in a transaction may not be reused for DATA before that
// transaction commits: the data would be written in place at once, and
// a crash before the commit would replay the old metadata that still
// points at it. `e4_bfree` does not commit; every caller that frees
// blocks commits before anything can allocate data again — truncation,
// unlink, rmdir, rename over a file, a block map converted to extents
// (ext4fs.nu), the orphan list (ext4.nu), and the long truncation's own
// chunks (e4_ext_truncate). A new caller must do the same.
//
// jbd2's structures are BIG-endian, unlike the rest of ext4.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/crc32c.nu`
$ `stdlib/hal/blockdev.nu`
$ `stdlib/fs/fserr.nu`
$ `stdlib/fs/ext4core.nu`

@ jbd_magic → i { ^ 3225106840 }  // 0xC03B3998

@ jbd_desc → i { ^ 1 }

@ jbd_commit → i { ^ 2 }

@ jbd_sb_v1 → i { ^ 3 }

@ jbd_sb_v2 → i { ^ 4 }

@ jbd_revoke → i { ^ 5 }

@ jbd_inc_revoke → i { ^ 1 }

@ jbd_inc_64bit → i { ^ 2 }

@ jbd_inc_async_commit → i { ^ 4 }

@ jbd_inc_csum_v2 → i { ^ 8 }

@ jbd_inc_csum_v3 → i { ^ 16 }

@ jbd_inc_fast_commit → i { ^ 32 }

@ jbd_flag_escape → i { ^ 1 }

@ jbd_flag_same_uuid → i { ^ 2 }

@ jbd_flag_deleted → i { ^ 4 }

@ jbd_flag_last → i { ^ 8 }

// ── the journal's blocks ────────────────────────────────────────────

// The volume block holding journal block `j`, or 0.
@ __jbd_phys * Ext4Vol v i j → i {
    : i n / ( vec_len [i] . v jmap ) 3
    : ~ i k 0
    ~ < k n {
        : i lb ( _e4_vi . v jmap * k 3 )
        : i pb ( _e4_vi . v jmap + * k 3 1 )
        : i ln ( _e4_vi . v jmap + * k 3 2 )
        ? && >= j lb < j + lb ln { ^ + pb - j lb } {}
        = k + k 1
    }
    ^ 0
}

@ __jbd_read * Ext4Vol v i j ( Vec u ) buf → b {
    : i p ( __jbd_phys v j )
    ? == p 0 { ^ F } {}
    ^ ( _e4_dev_read v buf 0 p 1 )
}

@ __jbd_write * Ext4Vol v i j ( Vec u ) buf → b {
    : i p ( __jbd_phys v j )
    ? == p 0 { ^ F } {}
    ^ ( _e4_dev_write v buf 0 p 1 )
}

// The journal block after `j`, wrapping from the end of the log back to
// its first block.
@ __jbd_next * Ext4Vol v i j → i {
    : i n + j 1
    ? >= n . v jlen { ^ . v jfirst } {}
    ^ n
}

@ __jbd_hdr_ok ( Vec u ) b i seq → i {
    ? != ( _e4_be32 b 0 ) ( jbd_magic ) { ^ - 0 1 } {}
    ? != ( _e4_be32 b 8 ) & seq 4294967295 { ^ - 0 1 } {}
    ^ ( _e4_be32 b 4 )
}

// A descriptor's or revoke block's checksum tail: crc32c over the whole
// block with the tail's own word zeroed.
@ __jbd_tail_ok * Ext4Vol v ( Vec u ) b → b {
    ? ! . v jcsum { ^ T } {}
    : i at - . v bs 4
    : i want ( _e4_be32 b at )
    ( _e4_putbe32 b at 0 )
    : i c ( _e4_crc_range . v jseed b 0 . v bs )
    ( _e4_putbe32 b at want )
    ^ == c want
}

@ __jbd_tail_seal * Ext4Vol v ( Vec u ) b → v {
    ? ! . v jcsum { ^ } {}
    : i at - . v bs 4
    ( _e4_putbe32 b at 0 )
    ( _e4_putbe32 b at ( _e4_crc_range . v jseed b 0 . v bs ) )
}

@ __jbd_commit_ok * Ext4Vol v ( Vec u ) b → b {
    ? ! . v jcsum { ^ T } {}
    : i want ( _e4_be32 b 16 )
    ( _e4_putbe32 b 16 0 )
    : i c ( _e4_crc_range . v jseed b 0 . v bs )
    ( _e4_putbe32 b 16 want )
    ^ == c want
}

// The checksum a tag carries for the journal copy of a block.
@ __jbd_data_csum * Ext4Vol v ( Vec u ) b i seq → i {
    : ( Vec u ) sw ( vec_zeroed [u] 4 )
    ( _e4_putbe32 sw 0 seq )
    : i c ( _e4_crc_range . v jseed sw 0 4 )
    ^ ( _e4_crc_range c b 0 . v bs )
}

// ── tags ────────────────────────────────────────────────────────────

@ __jbd_tag_flags * Ext4Vol v ( Vec u ) b i at → i {
    ? . v jcsum3 { ^ ( _e4_be32 b + at 4 ) } {}
    ^ | << ( _e4_u8 b + at 6 ) 8 ( _e4_u8 b + at 7 )
}

@ __jbd_tag_blk * Ext4Vol v ( Vec u ) b i at → i {
    : i lo ( _e4_be32 b at )
    ? ! . v j64 { ^ lo } {}
    ^ | lo << ( _e4_be32 b + at 8 ) 32
}

@ __jbd_tag_csum * Ext4Vol v ( Vec u ) b i at → i {
    ? . v jcsum3 { ^ ( _e4_be32 b + at 12 ) } {}
    ^ | << ( _e4_u8 b + at 4 ) 8 ( _e4_u8 b + at 5 )
}

// Where a descriptor's tags end: before the checksum tail.
@ __jbd_tag_room * Ext4Vol v → i { ^ - . v bs ? . v jcsum 4 0 }

// ── loading ─────────────────────────────────────────────────────────

// Map the journal inode and read its superblock. `fs_eopnotsupp` for a
// journal this code cannot drive (an external device, unknown incompat
// features); `fs_ecorrupt` for one whose structures do not hold up.
@ e4_jbd_load * Ext4Vol v → i {
    = . v jrnl F
    ? == 0 & . v fcompat ( e4_compat_has_journal ) { ^ 0 } {}
    ? != 0 & . v finc ( e4_inc_journal_dev ) { ^ ( fs_eopnotsupp ) } {}
    : i jino ( _e4_sb32 v 224 )
    ? ! ( e4_ino_ok v jino ) { ^ ( fs_ecorrupt ) } {}
    : Ext4Get g ( e4_inode_get v jino )
    ? < . g err 0 { ^ . g err } {}
    : Ext4Ino ji . g n
    : i nblk / ( e4_isize ji ) . v bs
    ? < nblk 1024 { ^ ( fs_ecorrupt ) } {}  // jbd2's minimum
    = . v jino jino
    = . v jmap ( vec_new [i] )
    : ~ i lb 0
    ~ < lb nblk {
        : E4Map m ( e4_bmap v ji lb )
        ? < . m err 0 { ^ . m err } {}
        ? | == . m pblk 0 . m unwritten { ^ ( fs_ecorrupt ) } {}
        : i len ? < . m len - nblk lb . m len - nblk lb
        ( vec_push [i] . v jmap lb )
        ( vec_push [i] . v jmap . m pblk )
        ( vec_push [i] . v jmap len )
        = lb + lb len
    }
    // The superblock, journal block 0.
    : ( Vec u ) b . v scratch
    ? ! ( __jbd_read v 0 b ) { ^ ( fs_eio ) } {}
    ? != ( _e4_be32 b 0 ) ( jbd_magic ) { ^ ( fs_ecorrupt ) } {}
    : i bt ( _e4_be32 b 4 )
    ? & != bt ( jbd_sb_v1 ) != bt ( jbd_sb_v2 ) { ^ ( fs_ecorrupt ) } {}
    ? != ( _e4_be32 b 12 ) . v bs { ^ ( fs_ecorrupt ) } {}
    : i maxlen ( _e4_be32 b 16 )
    : i first ( _e4_be32 b 20 )
    ? | > maxlen nblk < maxlen 1024 { ^ ( fs_ecorrupt ) } {}
    ? | < first 1 >= first maxlen { ^ ( fs_ecorrupt ) } {}
    : i inc ? == bt ( jbd_sb_v2 ) ( _e4_be32 b 40 ) 0
    : i known | | | | | ( jbd_inc_revoke ) ( jbd_inc_64bit ) ( jbd_inc_async_commit ) ( jbd_inc_csum_v2 ) ( jbd_inc_csum_v3 ) ( jbd_inc_fast_commit )
    ? != 0 & inc ^^ known 4294967295 { ^ ( fs_eopnotsupp ) } {}
    = . v jinc inc
    = . v jcsum != 0 & inc | ( jbd_inc_csum_v2 ) ( jbd_inc_csum_v3 )
    = . v jcsum3 != 0 & inc ( jbd_inc_csum_v3 )
    = . v j64 != 0 & inc ( jbd_inc_64bit )
    ? . v jcsum {
        // checksum type 4 = crc32c
        ? != ( _e4_u8 b 80 ) 4 { ^ ( fs_ecorrupt ) } {}
        : i want ( _e4_be32 b 252 )
        ( _e4_putbe32 b 252 0 )
        : i c ( _e4_crc_range 4294967295 b 0 1024 )
        ( _e4_putbe32 b 252 want )
        ? != c want { ^ ( fs_ecorrupt ) } {}
    } {}
    = . v jseed ( _e4_crc_range 4294967295 b 48 16 )
    // Fast-commit blocks sit at the end of the log; the log proper stops
    // before them.
    : i nfc ? != 0 & inc ( jbd_inc_fast_commit ) ( _e4_be32 b 84 ) 0
    : i fc ? && != 0 & inc ( jbd_inc_fast_commit ) == nfc 0 256 nfc
    = . v jlen ? != 0 & inc ( jbd_inc_fast_commit ) - maxlen fc maxlen
    ? <= . v jlen + first 16 { ^ ( fs_ecorrupt ) } {}
    = . v jfirst first
    = . v jseq ( _e4_be32 b 24 )
    = . v jtag ? . v jcsum3 16 - + 12 ? . v jcsum 2 0 ? . v j64 0 4
    = . v jrnl T
    ^ 0
}

// Is there something to replay? (journal superblock s_start != 0)
// 1 when there is, 0 when not, -errno when the journal superblock would
// not read — which is NOT "nothing to replay": mounting over committed
// transactions and then overwriting them would lose them for good.
@ e4_jbd_dirty * Ext4Vol v → i {
    ? ! . v jrnl { ^ 0 } {}
    : ( Vec u ) b . v scratch
    ? ! ( __jbd_read v 0 b ) { ^ ( fs_eio ) } {}
    ^ ? != ( _e4_be32 b 28 ) 0 1 0
}

// ── replay ──────────────────────────────────────────────────────────

// Revoked blocks: (block, tid) pairs; a block revoked in transaction T
// is not replayed from any transaction up to T.
@ __jbd_revoked ( Vec i ) rv i blk i tid → b {
    : i n / ( vec_len [i] rv ) 2
    : ~ i k 0
    ~ < k n {
        ? == ( _e4_vi rv * k 2 ) blk {
            ? <= ( __jbd_tid_cmp tid ( _e4_vi rv + * k 2 1 ) ) 0 { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

// Transaction ids wrap at 32 bits: a < b when (a - b) is negative as an
// i32, as jbd2's tid_gt/tid_geq read them.
@ __jbd_tid_cmp i a i b → i {
    : i d & - a b 4294967295
    ? == d 0 { ^ 0 } {}
    ? != 0 & d 2147483648 { ^ - 0 1 } {}
    ^ 1
}

@ __jbd_add_revoke ( Vec i ) rv i blk i tid → v {
    : i n / ( vec_len [i] rv ) 2
    : ~ i k 0
    ~ < k n {
        ? == ( _e4_vi rv * k 2 ) blk {
            ? > ( __jbd_tid_cmp tid ( _e4_vi rv + * k 2 1 ) ) 0 { : b _s ( vec_set [i] rv + * k 2 1 tid ) } {}
            ^
        } {}
        = k + k 1
    }
    ( vec_push [i] rv blk )
    ( vec_push [i] rv tid )
}

// One walk of the log: pass 0 finds where it ends (the first transaction
// without a valid commit), pass 1 collects revokes, pass 2 replays.
// Returns the id one past the last committed transaction, or < 0.
@ __jbd_pass * Ext4Vol v i pass i end_tid ( Vec i ) rv → i {
    : ( Vec u ) jsb . v scratch2
    ? ! ( __jbd_read v 0 jsb ) { ^ ( fs_eio ) } {}
    : ~ i tid ( _e4_be32 jsb 24 )
    : ~ i at ( _e4_be32 jsb 28 )
    ? | < at . v jfirst >= at . v jlen { ^ ( fs_ecorrupt ) } {}
    : ( Vec u ) b ( vec_zeroed [u] . v bs )
    : ( Vec u ) data ( vec_zeroed [u] . v bs )
    : ~ i steps 0
    ~ T {
        ? && > pass 0 == ( __jbd_tid_cmp tid end_tid ) 0 { ^ tid } {}
        // A log can hold at most its own length of blocks.
        = steps + steps 1
        ? > steps . v jlen { ^ tid } {}
        ? ! ( __jbd_read v at b ) { ^ ( fs_eio ) } {}
        : i bt ( __jbd_hdr_ok b tid )
        ? == bt ( jbd_desc ) {
            : b dok ( __jbd_tail_ok v b )
            ? ! dok { ^ tid } {}  // a torn descriptor ends the log
            : ~ i off 12
            : ~ b last F
            : i room ( __jbd_tag_room v )
            ~ & ! last <= + off . v jtag room {
                : i fl ( __jbd_tag_flags v b off )
                : i target ( __jbd_tag_blk v b off )
                : i tcs ( __jbd_tag_csum v b off )
                = at ( __jbd_next v at )
                ? == pass 2 {
                    ? ! ( __jbd_read v at data ) { ^ ( fs_eio ) } {}
                    // Block 0 is a legitimate target: at block sizes over
                    // 1 KiB it holds the superblock.
                    : b skip | ( __jbd_revoked rv target tid ) | < target 0 >= target . v nblocks
                    : ~ b good T
                    ? . v jcsum {
                        : i c ( __jbd_data_csum v data tid )
                        = good ? . v jcsum3 == c tcs == & c 65535 tcs
                    } {}
                    // A block the committed transaction needs that fails its
                    // checksum cannot be replayed, and skipping it would
                    // leave the volume half-updated with an empty journal:
                    // the mount is refused, the journal kept as it is.
                    ? & ! skip ! good { ^ ( fs_ecorrupt ) } {}
                    ? ! skip {
                        ? != 0 & fl ( jbd_flag_escape ) { ( _e4_putbe32 data 0 ( jbd_magic ) ) } {}
                        ? ! ( _e4_dev_write v data 0 target 1 ) { ^ ( fs_eio ) } {}
                    } {}
                } {}
                = off + off . v jtag
                ? == 0 & fl ( jbd_flag_same_uuid ) { = off + off 16 } {}
                = last != 0 & fl ( jbd_flag_last )
            }
            = at ( __jbd_next v at )
        } {
            ? == bt ( jbd_commit ) {
                ? && == pass 0 ! ( __jbd_commit_ok v b ) { ^ tid } {}
                = tid & + tid 1 4294967295
                = at ( __jbd_next v at )
            } {
                ? == bt ( jbd_revoke ) {
                    ? ! ( __jbd_tail_ok v b ) { ^ tid } {}
                    ? == pass 1 {
                        : i used ( _e4_be32 b 12 )
                        : i rsz ? . v j64 8 4
                        : i lim - . v bs ? . v jcsum 4 0
                        ? | < used 16 > used lim { ^ ( fs_ecorrupt ) } {}
                        : ~ i o 16
                        ~ <= + o rsz used {
                            : i blk ? . v j64 | << ( _e4_be32 b o ) 32 ( _e4_be32 b + o 4 ) ( _e4_be32 b o )
                            ( __jbd_add_revoke rv blk tid )
                            = o + o rsz
                        }
                    } {}
                    = at ( __jbd_next v at )
                } { ^ tid }
            }
        }
    }
    ^ tid
}

// Replay whatever committed transactions the journal holds, then mark it
// empty. The device must be writable.
@ e4_jbd_replay * Ext4Vol v → i {
    ? ! . v jrnl { ^ 0 } {}
    : ( Vec i ) rv ( vec_new [i] )
    : i end ( __jbd_pass v 0 0 rv )
    ? < end 0 { ^ end } {}
    : i r1 ( __jbd_pass v 1 end rv )
    ? < r1 0 { ^ r1 } {}
    : i r2 ( __jbd_pass v 2 end rv )
    ? < r2 0 { ^ r2 } {}
    ? ! ( _e4_flush v ) { ^ ( fs_eio ) } {}
    = . v jseq end
    ^ ( __jbd_mark_empty v )
}

// Write the journal superblock saying "empty, next transaction is jseq".
@ __jbd_mark_empty * Ext4Vol v → i {
    : ( Vec u ) b . v scratch2
    ? ! ( __jbd_read v 0 b ) { ^ ( fs_eio ) } {}
    ( _e4_putbe32 b 24 . v jseq )
    ( _e4_putbe32 b 28 0 )
    ( __jbd_sb_seal v b )
    ? ! ( __jbd_write v 0 b ) { ^ ( fs_eio ) } {}
    ? ! ( _e4_flush v ) { ^ ( fs_eio ) } {}
    ^ 0
}

@ __jbd_sb_seal * Ext4Vol v ( Vec u ) b → v {
    ? ! . v jcsum { ^ } {}
    ( _e4_putbe32 b 252 0 )
    ( _e4_putbe32 b 252 ( _e4_crc_range 4294967295 b 0 1024 ) )
}

// ── commit ──────────────────────────────────────────────────────────

// The blocks of the open transaction, as (target block, source) pairs:
// source -1 = the superblock's block, -2 - k = GDT block k, >= 0 = cache
// slot.
@ __jbd_collect * Ext4Vol v ( Vec i ) out → v {
    ( vec_clear [i] out )
    ? . v sb_dirty {
        ( vec_push [i] out . v sb_blkno )
        ( vec_push [i] out - 0 1 )
    } {}
    : ~ i k 0
    ~ < k . v gdt_nblk {
        ? != ( _e4_vi . v gdt_dirty k ) 0 {
            ( vec_push [i] out + . v gdt_blk k )
            ( vec_push [i] out - - 0 2 k )
        } {}
        = k + k 1
    }
    = k 0
    ~ < k ( e4_cache_slots v ) {
        ? != ( _e4_vi . v cdirty k ) 0 {
            ( vec_push [i] out ( _e4_vi . v cblk k ) )
            ( vec_push [i] out k )
        } {}
        = k + k 1
    }
}

// Copy the current bytes of a collected block into `dst`.
@ __jbd_source * Ext4Vol v i src ( Vec u ) dst → v {
    ? == src - 0 1 { ( _e4_copy dst 0 . v sbblk 0 . v bs ) ^ } {}
    ? < src - 0 1 {
        : i k - - 0 2 src
        ( _e4_copy dst 0 . v gdt * k . v bs . v bs )
        ^
    } {}
    ( _e4_copy dst 0 . v cbuf ( e4_slot_off v src ) . v bs )
}

@ __jbd_hdr ( Vec u ) b i type i seq → v {
    ( _e4_putbe32 b 0 ( jbd_magic ) )
    ( _e4_putbe32 b 4 type )
    ( _e4_putbe32 b 8 seq )
}

// Put the open transaction on the medium. Superblock and descriptor
// checksums are resealed here, so callers only change fields.
@ e4_commit * Ext4Vol v → i {
    ? . v dead { ^ ( fs_eio ) } {}
    ? ! . v rw { ^ 0 } {}
    : ( Vec i ) set ( vec_new [i] )
    // Seal what changed: descriptors (their checksums) and the superblock.
    : ~ i g 0
    ~ < g . v ngroups {
        : i gb / ( _e4_gd_off v g ) . v bs
        ? != ( _e4_vi . v gdt_dirty gb ) 0 { ( _e4_gd_seal v g ) } {}
        = g + g 1
    }
    ? . v sb_dirty {
        ? != . v now 0 { ( _e4_put32 . v sbblk + . v sb_off 48 & . v now 4294967295 ) } {}
        ( _e4_sb_seal v )
    } {}
    ( __jbd_collect v set )
    : i n / ( vec_len [i] set ) 2
    ? == n 0 { ^ 0 } {}
    ? . v jrnl {
        : i rc ( __jbd_write_txn v set n )
        ? < rc 0 { = . v dead T ^ rc } {}
    } {}
    // Checkpoint (or, with no journal, simply write).
    : ( Vec u ) blk . v scratch
    : ~ i k 0
    ~ < k n {
        ( __jbd_source v ( _e4_vi set + * k 2 1 ) blk )
        ? ! ( _e4_dev_write v blk 0 ( _e4_vi set * k 2 ) 1 ) { = . v dead T ^ ( fs_eio ) } {}
        = k + k 1
    }
    ? ! ( _e4_flush v ) { = . v dead T ^ ( fs_eio ) } {}
    ? . v jrnl {
        = . v jseq & + . v jseq 1 4294967295
        : i rc2 ( __jbd_mark_empty v )
        ? < rc2 0 { = . v dead T ^ rc2 } {}
    } {}
    // Everything is clean now.
    = . v sb_dirty F
    = k 0
    ~ < k . v gdt_nblk { : b _g ( vec_set [i] . v gdt_dirty k 0 ) = k + k 1 }
    = k 0
    ~ < k ( e4_cache_slots v ) { : b _c ( vec_set [i] . v cdirty k 0 ) = k + k 1 }
    = . v ndirty 0
    ^ 0
}

// How many journal blocks a transaction of `n` blocks takes: the blocks,
// their descriptors and a commit.
@ __jbd_txn_blocks * Ext4Vol v i n → i {
    : i per / - - ( __jbd_tag_room v ) 12 16 . v jtag
    ? <= per 0 { ^ << 1 62 } {}
    ^ + + n / + n - per 1 per 1
}

@ __jbd_write_txn * Ext4Vol v ( Vec i ) set i n → i {
    ? > ( __jbd_txn_blocks v n ) - - . v jlen . v jfirst 1 { ^ ( fs_enospc ) } {}
    : i tid . v jseq
    // The journal superblock first: the log starts at jfirst with tid.
    : ( Vec u ) jsb . v scratch2
    ? ! ( __jbd_read v 0 jsb ) { ^ ( fs_eio ) } {}
    ( _e4_putbe32 jsb 24 tid )
    ( _e4_putbe32 jsb 28 . v jfirst )
    ( __jbd_sb_seal v jsb )
    ? ! ( __jbd_write v 0 jsb ) { ^ ( fs_eio ) } {}
    : ( Vec u ) desc ( vec_zeroed [u] . v bs )
    : ( Vec u ) data . v scratch
    : i room ( __jbd_tag_room v )
    : ~ i at . v jfirst
    : ~ i k 0
    ~ < k n {
        // One descriptor and the blocks it names.
        ( _e4_zero desc 0 . v bs )
        ( __jbd_hdr desc ( jbd_desc ) tid )
        : i dat at
        = at ( __jbd_next v at )
        : ~ i off 12
        : ~ b first T
        : ~ i lasttag 0
        ~ & < k n <= + + off . v jtag ? first 16 0 room {
            : i target ( _e4_vi set * k 2 )
            ( __jbd_source v ( _e4_vi set + * k 2 1 ) data )
            : ~ i fl ? first 0 ( jbd_flag_same_uuid )
            ? == ( _e4_be32 data 0 ) ( jbd_magic ) {
                ( _e4_putbe32 data 0 0 )
                = fl | fl ( jbd_flag_escape )
            } {}
            : i c ( __jbd_data_csum v data tid )
            ( _e4_putbe32 desc off & target 4294967295 )
            ? . v jcsum3 {
                ( _e4_putbe32 desc + off 4 fl )
                ( _e4_putbe32 desc + off 8 & >> target 32 4294967295 )
                ( _e4_putbe32 desc + off 12 c )
            } {
                ( _e4_put8 desc + off 4 ? . v jcsum >> & c 65535 8 0 )
                ( _e4_put8 desc + off 5 ? . v jcsum & c 255 0 )
                ( _e4_put8 desc + off 6 >> fl 8 )
                ( _e4_put8 desc + off 7 & fl 255 )
                ? . v j64 { ( _e4_putbe32 desc + off 8 & >> target 32 4294967295 ) } {}
            }
            = lasttag off
            = off + off . v jtag
            ? first {
                // The volume's journal UUID follows the first tag.
                ( _e4_copy desc off jsb 48 16 )
                = off + off 16
            } {}
            = first F
            ? ! ( __jbd_write v at data ) { ^ ( fs_eio ) } {}
            = at ( __jbd_next v at )
            = k + k 1
        }
        // Mark the last tag of this descriptor.
        ? . v jcsum3 {
            ( _e4_putbe32 desc + lasttag 4 | ( _e4_be32 desc + lasttag 4 ) ( jbd_flag_last ) )
        } {
            ( _e4_put8 desc + lasttag 7 | ( _e4_u8 desc + lasttag 7 ) ( jbd_flag_last ) )
        }
        ( __jbd_tail_seal v desc )
        ? ! ( __jbd_write v dat desc ) { ^ ( fs_eio ) } {}
    }
    ? ! ( _e4_flush v ) { ^ ( fs_eio ) } {}
    // The commit block.
    ( _e4_zero desc 0 . v bs )
    ( __jbd_hdr desc ( jbd_commit ) tid )
    ? . v jcsum {
        ( _e4_put8 desc 12 4 )  // JBD2_CRC32C_CHKSUM
        ( _e4_put8 desc 13 4 )  // JBD2_CRC32_CHKSUM_SIZE
    } {}
    ( _e4_putbe32 desc 48 0 )
    ( _e4_putbe32 desc 52 & . v now 4294967295 )
    ? . v jcsum {
        ( _e4_putbe32 desc 16 0 )
        ( _e4_putbe32 desc 16 ( _e4_crc_range . v jseed desc 0 . v bs ) )
    } {}
    ? ! ( __jbd_write v at desc ) { ^ ( fs_eio ) } {}
    ? ! ( _e4_flush v ) { ^ ( fs_eio ) } {}
    ^ 0
}

// ── fail-atomic operations ──────────────────────────────────────────
//
// An operation that fails half-way (a directory full at the wrong
// moment, a corrupt block met mid-rename) must not leave its first half
// to be committed by whatever runs next. Every metadata operation starts
// from a committed state (e4_savepoint) and, on failure, throws away
// everything it changed (e4_rollback): the dirty cache blocks are
// dropped and the superblock and descriptors are read back from the
// medium, which holds exactly the last commit.

@ e4_savepoint * Ext4Vol v → i {
    ? | | . v sb_dirty > . v ndirty 0 ( __e4_gdt_any_dirty v ) { ^ ( e4_commit v ) } {}
    ^ 0
}

@ __e4_gdt_any_dirty * Ext4Vol v → b {
    : ~ i k 0
    ~ < k . v gdt_nblk {
        ? != ( _e4_vi . v gdt_dirty k ) 0 { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ e4_rollback * Ext4Vol v → v {
    ( e4_lookups_forget v )
    : ~ i k 0
    ~ < k ( e4_cache_slots v ) {
        ? != ( _e4_vi . v cdirty k ) 0 {
            : b _a ( vec_set [i] . v cblk k - 0 1 )
            : b _b ( vec_set [i] . v cdirty k 0 )
            : b _c ( vec_set [i] . v cage k 0 )
            : b _v ( vec_set [i] . v cver k 0 )
            : b _m ( vec_set [i] . v cimask k 0 )
        } {}
        = k + k 1
    }
    = . v ndirty 0
    ? ! ( blk_read . v dev . v sbblk 0 * . v sb_blkno . v spb . v spb ) { = . v dead T } {}
    ? ! ( _e4_dev_read v . v gdt 0 . v gdt_blk . v gdt_nblk ) { = . v dead T } {}
    = . v sb_dirty F
    = k 0
    ~ < k . v gdt_nblk { : b _g ( vec_set [i] . v gdt_dirty k 0 ) = k + k 1 }
}
