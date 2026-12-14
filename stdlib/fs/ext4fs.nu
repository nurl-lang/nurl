// stdlib/fs/ext4fs.nu — files and directories on a mounted ext4 volume:
// the POSIX-shaped half, open/read/write/lseek/close plus stat, unlink,
// rename, mkdir, rmdir, truncate and readdir, over the format layers in
// `ext4core.nu`, `ext4dir.nu`, `ext4alloc.nu` and `ext4.nu`.
//
// Every call names the volume (the id `e4_mount` returned) and a path
// INSIDE it, starting at its root: the guest's VFS strips the mount
// point. Errors are negative Linux errno values (stdlib/fs/fserr.nu).
//
// SYMLINKS are followed, up to 40 in one lookup (Linux's limit; a loop is
// ELOOP, not a hang). An absolute target is resolved from the VOLUME's
// root, as if the volume were the whole tree: the volume cannot see what
// else the machine mounts, and resolving `/etc/x` against a tree this
// layer does not have would answer for a different file.
//
// TIMES. Modification and change times are written from the clock the
// volume was told (`e4_set_time`); a volume never told writes 0, the
// honest "unknown". Access times are never written (noatime): a read
// that dirtied metadata would turn every GET into a journal commit.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/hal/blockdev.nu`
$ `stdlib/fs/fserr.nu`
$ `stdlib/fs/ext4core.nu`
$ `stdlib/fs/ext4alloc.nu`
$ `stdlib/fs/ext4dir.nu`
$ `stdlib/fs/ext4.nu`

@ e4fs_max_open → i { ^ 64 }

@ e4fs_symlink_max → i { ^ 40 }

// ── open files ──────────────────────────────────────────────────────

: E4File {
    b used
    i vol
    i ino
    i pos
    i flags
    b dir
    E4Cursor cur
}

: ~ ( Vec E4File ) g_e4ftab 0
: ~ b g_e4ftab_made F

@ __e4f_slot i h → *E4File {
    ? ! g_e4ftab_made {
        = g_e4ftab ( vec_zeroed [E4File] ( e4fs_max_open ) )
        = g_e4ftab_made T
    } {}
    ^ # *E4File + # i ( vec_data [E4File] g_e4ftab ) * h Z E4File
}

@ __e4f i h → *E4File {
    ? | < h 0 >= h ( e4fs_max_open ) { ^ # *E4File 0 } {}
    : *E4File f ( __e4f_slot h )
    ? ! . f used { ^ # *E4File 0 } {}
    ? ! ( e4_vol_live . f vol ) { ^ # *E4File 0 } {}
    ^ f
}

@ __e4f_free → i {
    : ~ i k 0
    ~ < k ( e4fs_max_open ) {
        ? ! . ( __e4f_slot k ) used { ^ k } {}
        = k + k 1
    }
    ^ - 0 1
}

// Is any handle open on inode `ino` of volume `vol`?
@ __e4f_open_on i vol i ino → b {
    ? ! g_e4ftab_made { ^ F } {}
    : ~ i k 0
    ~ < k ( e4fs_max_open ) {
        : *E4File f ( __e4f_slot k )
        ? && . f used && == . f vol vol == . f ino ino { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Close every handle on a volume (it is being unmounted).
@ e4fs_forget_vol i vol → v {
    ? ! g_e4ftab_made { ^ } {}
    : ~ i k 0
    ~ < k ( e4fs_max_open ) {
        : *E4File f ( __e4f_slot k )
        ? && . f used == . f vol vol { = . f used F } {}
        = k + k 1
    }
}

// ── path resolution ─────────────────────────────────────────────────

: E4Res {
    i ino  // the inode the path names (0 = it does not exist)
    i parent  // the directory holding the last component
    i err  // < 0: the lookup itself failed (ENOENT for a missing middle)
}

// The bytes of a path, as a Vec, so components are byte windows.
@ __e4_path_bytes s path → ( Vec u ) {
    : ( Slice u ) sv ( slice_of_str path )
    ^ ( slice_to_vec [u] sv )
}

// Read a symlink's target into `out`.
@ e4_readlink_ino * Ext4Vol v Ext4Ino n ( Vec u ) out → i {
    ( vec_clear [u] out )
    : i sz ( e4_isize n )
    ? | <= sz 0 > sz 4096 { ^ ( fs_ecorrupt ) } {}
    ? && < sz 60 == 0 & ( e4_iflags n ) ( e4_fl_extents ) {
        : ~ i k 0
        ~ < k sz { ( vec_push [u] out ( vec_at [u] . n raw + 40 k ) ) = k + k 1 }
        ^ sz
    } {}
    ? ! ( e4_inode_readable n ) { ^ ( fs_eopnotsupp ) } {}
    : E4Map m ( e4_bmap v n 0 )
    ? < . m err 0 { ^ . m err } {}
    ? | == . m pblk 0 . m unwritten { ^ ( fs_ecorrupt ) } {}
    ? > sz . v bs { ^ ( fs_ecorrupt ) } {}
    : ( Vec u ) b ( vec_zeroed [u] . v bs )
    ? ! ( _e4_dev_read v b 0 . m pblk 1 ) { ^ ( fs_eio ) } {}
    : ~ i k 0
    ~ < k sz { ( vec_push [u] out ( vec_at [u] b k ) ) = k + k 1 }
    ^ sz
}

// Walk `pb` (a path, absolute within the volume or relative to `start`).
// `follow` says whether a symlink in the LAST position is followed.
// `depth` counts symlinks across the whole lookup.
@ __e4_walk * Ext4Vol v ( Vec u ) pb i start b follow ( Vec i ) depth → E4Res {
    : i len ( vec_len [u] pb )
    : ~ i cur ? && > len 0 == # i ( vec_at [u] pb 0 ) 47 ( e4_root_ino ) start
    : ~ i parent cur
    : ~ i k 0
    ~ T {
        // Skip separators.
        ~ & < k len == # i ( vec_at [u] pb k ) 47 { = k + k 1 }
        ? >= k len { ^ @ E4Res { cur parent 0 } } {}
        : ~ i e k
        ~ & < e len != # i ( vec_at [u] pb e ) 47 { = e + e 1 }
        : i nlen - e k
        : ~ i t e
        ~ & < t len == # i ( vec_at [u] pb t ) 47 { = t + t 1 }
        : b last >= t len
        ? > nlen ( e4_name_max ) { ^ @ E4Res { 0 cur ( fs_enametoolong ) } } {}
        // `.` stays; `..` is found like any name (every directory has one;
        // the root's points at itself).
        : b dot && == nlen 1 == # i ( vec_at [u] pb k ) 46
        ? dot {
            = parent cur
            = k e
        } {
            : Ext4Get dg ( e4_inode_get v cur )
            ? < . dg err 0 { ^ @ E4Res { 0 cur . dg err } } {}
            ? ! ( e4_iis_dir . dg n ) { ^ @ E4Res { 0 cur ( fs_enotdir ) } } {}
            : E4Dent de ( e4_dir_find v . dg n pb k nlen )
            ? < . de err 0 { ^ @ E4Res { 0 cur . de err } } {}
            ? == . de ino 0 {
                ? last {
                    // The name a create makes: after a followed symlink it is
                    // the link TARGET's last component, not the path's.
                    ( vec_clear [u] . v miss )
                    : ~ i q k
                    ~ < q e { ( vec_push [u] . v miss ( vec_at [u] pb q ) ) = q + q 1 }
                    ^ @ E4Res { 0 cur 0 }
                } {}
                ^ @ E4Res { 0 cur ( fs_enoent ) }
            } {}
            : i found . de ino
            // A symlink is replaced by its target, unless it is the last
            // component and the caller wants the link itself.
            : ~ b is_link == . de ftype ( e4_ft_symlink )
            ? && ! is_link == . de ftype ( e4_ft_unknown ) {
                : Ext4Get lg ( e4_inode_get v found )
                ? < . lg err 0 { ^ @ E4Res { 0 cur . lg err } } {}
                = is_link ( e4_iis_lnk . lg n )
            } {}
            ? && is_link | ! last follow {
                : i dn + ( _e4_vi depth 0 ) 1
                : b _d ( vec_set [i] depth 0 dn )
                ? > dn ( e4fs_symlink_max ) { ^ @ E4Res { 0 cur ( fs_eloop ) } } {}
                : Ext4Get lg2 ( e4_inode_get v found )
                ? < . lg2 err 0 { ^ @ E4Res { 0 cur . lg2 err } } {}
                : ( Vec u ) tgt ( vec_new [u] )
                : i tl ( e4_readlink_ino v . lg2 n tgt )
                ? < tl 0 { ^ @ E4Res { 0 cur tl } } {}
                // The rest of the path goes after the target.
                ? ! last {
                    ( vec_push [u] tgt # u 47 )
                    : ~ i r t
                    ~ < r len { ( vec_push [u] tgt ( vec_at [u] pb r ) ) = r + r 1 }
                } {}
                ^ ( __e4_walk v tgt cur follow depth )
            } {}
            = parent cur
            = cur found
            = k e
        }
    }
    ^ @ E4Res { cur parent 0 }
}

// Resolve `path`. The last few answers are remembered (a server asks
// for the same handful of paths over and over), keyed by the path and
// whether the last symlink was followed, and forgotten as soon as any
// directory changes (e4_lookups_forget) — so a remembered answer is
// exactly what a fresh walk would say.
@ e4_lookup * Ext4Vol v s path b follow → E4Res {
    : i n ( vec_len [String] . v pc_key )
    : ~ i k 0
    ~ < k n {
        : String key ( vec_at [String] . v pc_key k )
        ? && > ( string_len key ) 0 != 0 ( nurl_str_eq ( string_data key ) path ) {
            ? == ( _e4_vi . v pc_val + * k 3 2 ) ? follow 1 0 {
                ^ @ E4Res { ( _e4_vi . v pc_val * k 3 ) ( _e4_vi . v pc_val + * k 3 1 ) 0 }
            } {}
        } {}
        = k + k 1
    }
    : ( Vec u ) pb ( __e4_path_bytes path )
    : ( Vec i ) depth ( vec_zeroed [i] 1 )
    : E4Res r ( __e4_walk v pb ( e4_root_ino ) follow depth )
    // Only names that exist are remembered: a miss also leaves behind the
    // name a create would make (`miss`), which a remembered miss would not.
    ? && && == . r err 0 != . r ino 0 > n 0 {
        : i at . v pc_next
        = . v pc_next % + at 1 n
        : String slot ( vec_at [String] . v pc_key at )
        ( string_clear slot )
        ( string_push_str slot path )
        : b _a ( vec_set [i] . v pc_val * at 3 . r ino )
        : b _b ( vec_set [i] . v pc_val + * at 3 1 . r parent )
        : b _c ( vec_set [i] . v pc_val + * at 3 2 ? follow 1 0 )
    } {}
    ^ r
}

@ __e4_is_dots ( Vec u ) b → b {
    : i n ( vec_len [u] b )
    ? | == n 0 > n 2 { ^ F } {}
    ? != # i ( vec_at [u] b 0 ) 46 { ^ F } {}
    ^ | == n 1 == # i ( vec_at [u] b 1 ) 46
}

// The last component of a path (for creating it), as bytes.
@ __e4_leaf s path ( Vec u ) out → b {
    ( vec_clear [u] out )
    : ( Vec u ) pb ( __e4_path_bytes path )
    : ~ i e ( vec_len [u] pb )
    ~ & > e 0 == # i ( vec_at [u] pb - e 1 ) 47 { = e - e 1 }
    : ~ i s e
    ~ & > s 0 != # i ( vec_at [u] pb - s 1 ) 47 { = s - s 1 }
    ? == s e { ^ F } {}
    : ~ i k s
    ~ < k e { ( vec_push [u] out ( vec_at [u] pb k ) ) = k + k 1 }
    ^ T
}

// The target of the symlink at `path` (not followed), into `out`; its
// length or < 0.
@ e4fs_readlink i vol s path ( Vec u ) out → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    : *Ext4Vol v ( e4_vol vol )
    : E4Res r ( e4_lookup v path F )
    ? < . r err 0 { ^ . r err } {}
    ? == . r ino 0 { ^ ( fs_enoent ) } {}
    : Ext4Get g ( e4_inode_get v . r ino )
    ? < . g err 0 { ^ . g err } {}
    ? ! ( e4_iis_lnk . g n ) { ^ ( fs_einval ) } {}
    ^ ( e4_readlink_ino v . g n out )
}

// ── stat ────────────────────────────────────────────────────────────

: E4Stat {
    i ino
    i mode
    i size
    i nlink
    i mtime
    i mtime_ns
    i ctime
    i blocks  // 512-byte units
    i err
}

@ __e4_stat_of * Ext4Vol v Ext4Ino n → E4Stat {
    : i ns ? >= ( e4_iextra n ) 12 >> ( e4_i32 n 136 ) 2 0
    ^ @ E4Stat { . n ino ( e4_imode n ) ( e4_isize n ) ( e4_ilinks n ) ( e4_imtime n ) ns ( e4_i32 n 12 ) ( e4_iblocks v n ) 0 }
}

@ __e4_stat_err i e → E4Stat { ^ @ E4Stat { 0 0 0 0 0 0 0 0 e } }

@ e4fs_stat i vol s path b follow → E4Stat {
    ? ! ( e4_vol_live vol ) { ^ ( __e4_stat_err ( fs_ebadf ) ) } {}
    : *Ext4Vol v ( e4_vol vol )
    : E4Res r ( e4_lookup v path follow )
    ? < . r err 0 { ^ ( __e4_stat_err . r err ) } {}
    ? == . r ino 0 { ^ ( __e4_stat_err ( fs_enoent ) ) } {}
    : Ext4Get g ( e4_inode_get v . r ino )
    ? < . g err 0 { ^ ( __e4_stat_err . g err ) } {}
    ^ ( __e4_stat_of v . g n )
}

@ e4fs_fstat i h → E4Stat {
    : *E4File f ( __e4f h )
    ? == # i f 0 { ^ ( __e4_stat_err ( fs_ebadf ) ) } {}
    : *Ext4Vol v ( e4_vol . f vol )
    : Ext4Get g ( e4_inode_get v . f ino )
    ? < . g err 0 { ^ ( __e4_stat_err . g err ) } {}
    ^ ( __e4_stat_of v . g n )
}

@ e4fs_exists i vol s path → b {
    : E4Stat st ( e4fs_stat vol path T )
    ^ == . st err 0
}

@ e4fs_is_dir i vol s path → b {
    : E4Stat st ( e4fs_stat vol path T )
    ? < . st err 0 { ^ F } {}
    ^ == & . st mode ( e4_s_ifmt ) ( e4_s_ifdir )
}

// ── open / close ────────────────────────────────────────────────────

@ e4fs_o_wronly → i { ^ 1 }

@ e4fs_o_rdwr → i { ^ 2 }

@ e4fs_o_creat → i { ^ 64 }

@ e4fs_o_excl → i { ^ 128 }

@ e4fs_o_trunc → i { ^ 512 }

@ e4fs_o_append → i { ^ 1024 }

@ e4fs_o_directory → i { ^ 65536 }

@ e4fs_o_nofollow → i { ^ 131072 }

@ __e4f_wants_write i flags → b { ^ | != 0 & flags 3 != 0 & flags ( e4fs_o_trunc ) }

@ __e4f_attach i vol i ino i flags b dir → i {
    : i h ( __e4f_free )
    ? < h 0 { ^ ( fs_emfile ) } {}
    : *E4File f ( __e4f_slot h )
    = . f used T
    = . f vol vol
    = . f ino ino
    = . f pos 0
    = . f flags flags
    = . f dir dir
    = . f cur @ E4Cursor { 0 0 }
    ^ h
}

@ e4fs_open i vol s path i flags → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    : *Ext4Vol v ( e4_vol vol )
    : b wr ( __e4f_wants_write flags )
    ? && | wr != 0 & flags ( e4fs_o_creat ) ! . v rw { ^ ( fs_erofs ) } {}
    // A handle first: an open refused for want of one must not have
    // created or truncated anything.
    ? < ( __e4f_free ) 0 { ^ ( fs_emfile ) } {}
    : E4Res r ( e4_lookup v path == 0 & flags ( e4fs_o_nofollow ) )
    ? < . r err 0 { ^ . r err } {}
    ? == . r ino 0 {
        ? == 0 & flags ( e4fs_o_creat ) { ^ ( fs_enoent ) } {}
        // What is missing is what the walk did not find: through a
        // dangling symlink, the target's name in the target's directory.
        : ( Vec u ) leaf ( vec_new [u] )
        : ~ i q 0
        ~ < q ( vec_len [u] . v miss ) { ( vec_push [u] leaf ( vec_at [u] . v miss q ) ) = q + q 1 }
        ? == ( vec_len [u] leaf ) 0 { ^ ( fs_einval ) } {}
        : i made ( e4fs_create_in v . r parent leaf ( e4_s_ifreg ) 420 )
        ? < made 0 { ( e4_rollback v ) ^ made } {}
        ^ ( __e4f_attach vol made flags F )
    } {}
    ? && != 0 & flags ( e4fs_o_creat ) != 0 & flags ( e4fs_o_excl ) { ^ ( fs_eexist ) } {}
    : Ext4Get g ( e4_inode_get v . r ino )
    ? < . g err 0 { ^ . g err } {}
    : b isdir ( e4_iis_dir . g n )
    ? && != 0 & flags ( e4fs_o_directory ) ! isdir { ^ ( fs_enotdir ) } {}
    ? && isdir wr { ^ ( fs_eisdir ) } {}
    ? && ! isdir ! ( e4_iis_reg . g n ) {
        ? ( e4_iis_lnk . g n ) { ^ ( fs_eloop ) } {}
        ^ ( fs_eopnotsupp )
    } {}
    ? ! ( e4_inode_readable . g n ) { ^ ( fs_eopnotsupp ) } {}
    ? && wr != 0 & flags ( e4fs_o_trunc ) {
        : i tr ( e4fs_truncate_ino v . r ino 0 )
        ? < tr 0 { ( e4_rollback v ) ^ tr } {}
    } {}
    ^ ( __e4f_attach vol . r ino flags isdir )
}

@ e4fs_close i h → i {
    : *E4File f ( __e4f h )
    ? == # i f 0 { ^ ( fs_ebadf ) } {}
    : *Ext4Vol v ( e4_vol . f vol )
    = . f used F
    // The last handle on a file that was unlinked while open: the inode
    // goes now.
    ? && . v rw ! ( __e4f_open_on . f vol . f ino ) {
        : Ext4Get g ( e4_inode_get v . f ino )
        ? && == . g err 0 && == ( e4_ilinks . g n ) 0 != ( e4_imode . g n ) 0 {
            : i ok ( e4_savepoint v )
            ? < ok 0 { ^ ok } {}
            : i fr ( __e4_free_ino v . g n T )
            ? < fr 0 { ( e4_rollback v ) ^ fr } {}
        } {}
    } {}
    // A file written through this handle is committed when it closes:
    // what a program wrote and closed is what a crash leaves.
    ? . v rw { ^ ( e4_commit v ) } {}
    ^ 0
}

@ e4fs_is_dir_handle i h → b {
    : *E4File f ( __e4f h )
    ? == # i f 0 { ^ F } {}
    ^ . f dir
}

// ── read ────────────────────────────────────────────────────────────

// Read up to `n` bytes of inode `n` from byte `pos` into `dst`. Runs of
// whole blocks go straight from the device into the caller's buffer; the
// edges go through one block of scratch. Holes and unwritten extents
// read as zeros.
@ __e4_read_into * Ext4Vol v Ext4Ino n i pos ( Slice u ) dst → i {
    : i size ( e4_isize n )
    : i want0 ( slice_len [u] dst )
    : i avail - size pos
    : i want ? > want0 avail avail want0
    ? <= want 0 { ^ 0 } {}
    : ~ i done 0
    ~ < done want {
        : i at + pos done
        : i lblk >> at . v bs_log
        : i boff & at - . v bs 1
        : E4Map m ( e4_bmap v n lblk )
        ? < . m err 0 { ^ ? > done 0 done . m err } {}
        : i left - want done
        // Bytes this mapping covers from here.
        : i span - << . m len . v bs_log boff
        : ~ i chunk ? < span left span left
        : ( Slice u ) out ( slice_window [u] dst done chunk )
        ? | == . m pblk 0 . m unwritten {
            : ~ i z 0
            ~ < z chunk { ( slice_put [u] out z # u 0 ) = z + z 1 }
        } {
            ? && && == boff 0 >= chunk . v bs > . m len ( e4_data_run_max ) {
                : i nb >> chunk . v bs_log
                : i bytes << nb . v bs_log
                : ( Slice u ) whole ( slice_window [u] dst done bytes )
                ? ! ( blk_read_raw . v dev ( slice_data [u] whole ) * . m pblk . v spb * nb . v spb ) { ^ ? > done 0 done ( fs_eio ) } {}
                = done + done bytes
                ? == bytes chunk { = chunk 0 } { = chunk - 0 1 }
            } {
                : i room - . v bs boff
                : i got ? < chunk room chunk room
                : i ds ( e4_data_slot v . m pblk )
                ? < ds 0 { ^ ? > done 0 done ( fs_eio ) } {}
                : i _c ( slice_copy [u] ( slice_window [u] dst done got ) ( slice_window [u] ( slice_from_vec [u] . v dbuf ) + * ds . v bs boff got ) )
                = done + done got
                = chunk - 0 1
            }
        }
        ? > chunk 0 { = done + done chunk } {}
    }
    ^ done
}

@ e4fs_read_raw i h * u buf i n → i {
    : *E4File f ( __e4f h )
    ? == # i f 0 { ^ ( fs_ebadf ) } {}
    ? . f dir { ^ ( fs_eisdir ) } {}
    ? < n 0 { ^ ( fs_einval ) } {}
    ? == 1 & . f flags 3 { ^ ( fs_ebadf ) } {}  // O_WRONLY
    : *Ext4Vol v ( e4_vol . f vol )
    : Ext4Get g ( e4_inode_get v . f ino )
    ? < . g err 0 { ^ . g err } {}
    : i got ( __e4_read_into v . g n . f pos ( slice_from_raw [u] buf n ) )
    ? > got 0 { = . f pos + . f pos got } {}
    ^ got
}

@ e4fs_read i h ( Vec u ) out i n → i {
    ? < n 0 { ^ ( fs_einval ) } {}
    : i base ( vec_len [u] out )
    // base + n can wrap; a resize that fails must stop the read, or the
    // read would land past the buffer.
    ? > n - 9223372036854775807 base { ^ ( fs_einval ) } {}
    ? ! ( vec_resize_zeroed [u] out + base n ) { ^ ( fs_enomem ) } {}
    : i got ( e4fs_read_raw h # *u + # i ( vec_data [u] out ) base n )
    : b _t ( vec_set_len [u] out + base ? > got 0 got 0 )
    ^ got
}

// Read at an offset without moving the handle's position (pread).
@ e4fs_pread_raw i h * u buf i n i off → i {
    : *E4File f ( __e4f h )
    ? == # i f 0 { ^ ( fs_ebadf ) } {}
    ? . f dir { ^ ( fs_eisdir ) } {}
    ? | < n 0 < off 0 { ^ ( fs_einval ) } {}
    : *Ext4Vol v ( e4_vol . f vol )
    : Ext4Get g ( e4_inode_get v . f ino )
    ? < . g err 0 { ^ . g err } {}
    ^ ( __e4_read_into v . g n off ( slice_from_raw [u] buf n ) )
}

@ e4fs_seek i h i off i whence → i {
    : *E4File f ( __e4f h )
    ? == # i f 0 { ^ ( fs_ebadf ) } {}
    : ~ i base 0
    ? == whence 1 { = base . f pos } {}
    ? == whence 2 {
        : *Ext4Vol v ( e4_vol . f vol )
        : Ext4Get g ( e4_inode_get v . f ino )
        ? < . g err 0 { ^ . g err } {}
        = base ( e4_isize . g n )
    } {}
    ? | < whence 0 > whence 2 { ^ ( fs_einval ) } {}
    : i np + base off
    ? < np 0 { ^ ( fs_einval ) } {}
    = . f pos np
    ^ np
}

@ e4fs_tell i h → i {
    : *E4File f ( __e4f h )
    ? == # i f 0 { ^ ( fs_ebadf ) } {}
    ^ . f pos
}

@ e4fs_size i h → i {
    : E4Stat st ( e4fs_fstat h )
    ? < . st err 0 { ^ . st err } {}
    ^ . st size
}

// ── directories ─────────────────────────────────────────────────────

// The next name of an open directory into `out` (without `.` and `..`
// when `skip_dots`); its file type, or 0 at the end, or < 0. The type is
// ext4's directory file type (1 regular, 2 directory, 7 symlink, …), or
// the inode's own when the directory does not record one.
@ e4fs_readdir i h String out b skip_dots → i {
    : *E4File f ( __e4f h )
    ? == # i f 0 { ^ ( fs_ebadf ) } {}
    ? ! . f dir { ^ ( fs_enotdir ) } {}
    : *Ext4Vol v ( e4_vol . f vol )
    : Ext4Get g ( e4_inode_get v . f ino )
    ? < . g err 0 { ^ . g err } {}
    : ( Vec i ) ft ( vec_new [i] )
    ~ T {
        : i ino ( e4_dir_next v . g n . f cur out ft )
        ? <= ino 0 { ^ ino } {}
        : i n ( string_len out )
        : ( Slice u ) nb ( string_bytes out )
        : b is_dot && == n 1 == # i ( slice_at [u] nb 0 ) 46
        : b is_dotdot && == n 2 && == # i ( slice_at [u] nb 0 ) 46 == # i ( slice_at [u] nb 1 ) 46
        ? | ! skip_dots ! | is_dot is_dotdot {
            : ~ i t ( _e4_vi ft 0 )
            ? == t 0 {
                : Ext4Get eg ( e4_inode_get v ino )
                ? < . eg err 0 { ^ . eg err } {}
                = t ? ( e4_iis_dir . eg n ) 2 ? ( e4_iis_lnk . eg n ) 7 1
            } {}
            ^ t
        } {}
    }
    ^ 0
}

// ── writing ─────────────────────────────────────────────────────────

@ __e4w_ok * Ext4Vol v → i {
    ? . v dead { ^ ( fs_eio ) } {}
    ? ! . v rw { ^ ( fs_erofs ) } {}
    ^ 0
}

// Commit when the open transaction has grown to half the cache — called
// only at points where the volume is consistent (between operations, or
// between the steps of a long write).
@ __e4w_maybe_commit * Ext4Vol v → i {
    ? < . v ndirty ( e4_dirty_high ) { ^ 0 } {}
    ^ ( e4_commit v )
}

@ __e4_ft_of_mode i mode → i {
    : i f & mode ( e4_s_ifmt )
    ? == f ( e4_s_ifdir ) { ^ ( e4_ft_dir ) } {}
    ? == f ( e4_s_iflnk ) { ^ ( e4_ft_symlink ) } {}
    ? == f ( e4_s_ifreg ) { ^ ( e4_ft_reg ) } {}
    ^ ( e4_ft_unknown )
}

// dir_nlink: a directory with more subdirectories than a 16-bit count
// holds says 1 ("not counted"), and stays 1.
@ __e4_link_more Ext4Ino n → v {
    : i l ( e4_ilinks n )
    ? == l 1 { ? ( e4_iis_dir n ) { ^ } {} } {}
    ? >= + l 1 65000 { ( e4_iput16 n 26 1 ) ^ } {}
    ( e4_iput16 n 26 + l 1 )
}

@ __e4_link_less Ext4Ino n → v {
    : i l ( e4_ilinks n )
    ? && == l 1 ( e4_iis_dir n ) { ^ } {}
    ? > l 0 { ( e4_iput16 n 26 - l 1 ) } {}
}

// Create `leaf` (bytes) in directory `parent`: a regular file, or a
// directory with its `.` and `..`. Returns the new inode number.
@ e4fs_create_in * Ext4Vol v i parent ( Vec u ) leaf i kind i perm → i {
    : i ok ( __e4fs_begin v )
    ? < ok 0 { ^ ok } {}
    : i len ( vec_len [u] leaf )
    ? > len ( e4_name_max ) { ^ ( fs_enametoolong ) } {}
    : Ext4Get pg ( e4_inode_get v parent )
    ? < . pg err 0 { ^ . pg err } {}
    : Ext4Ino pd . pg n
    ? ! ( e4_iis_dir pd ) { ^ ( fs_enotdir ) } {}
    ? ( __e4_is_dots leaf ) { ^ ( fs_eexist ) } {}
    : E4Dent ex ( e4_dir_find v pd leaf 0 len )
    ? < . ex err 0 { ^ . ex err } {}
    ? != . ex ino 0 { ^ ( fs_eexist ) } {}
    : b dir == kind ( e4_s_ifdir )
    : i ino ( e4_ialloc v parent dir )
    ? < ino 0 { ^ ino } {}
    : Ext4Ino n ( e4_inode_fresh v ino | kind & perm 4095 )
    ? dir {
        // One block: `.` (12 bytes) and `..` (the rest), and two links.
        : i iseed ( e4_iseed v ino ( e4_igen n ) )
        : i lb ( _e4_dir_grow v n iseed )
        ? < lb 0 { ^ lb } {}
        : i slot ( e4_dir_block v n 0 )
        ? < slot 0 { ^ slot } {}
        : i limit ? . v csum - . v bs 12 . v bs
        : ( Vec u ) dots ( vec_zeroed [u] 2 )
        : b _a ( vec_set [u] dots 0 # u 46 )
        : b _b ( vec_set [u] dots 1 # u 46 )
        ( _e4_dent_write v slot 0 ino 12 dots 0 1 ( e4_ft_dir ) )
        ( _e4_dent_write v slot 12 parent - limit 12 dots 0 2 ( e4_ft_dir ) )
        ( _e4_leaf_seal v slot iseed )
        ( e4_iput16 n 26 2 )
        ( __e4_link_more pd )
    } {}
    ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
    : i rc ( e4_dir_add v pd leaf 0 len ino ( __e4_ft_of_mode kind ) )
    ? < rc 0 { ^ rc } {}
    ( e4_touch v pd )
    ? ! ( e4_inode_put v pd ) { ^ ( fs_eio ) } {}
    : i c ( e4_commit v )
    ? < c 0 { ^ c } {}
    ^ ino
}

// Zero bytes [from, end of its block) of the block holding byte `from`
// in inode `n` (the tail past a new, shorter end of file), so a later
// extension does not uncover them.

// Set the size of inode `ino` to `len`: blocks past the new end are
// freed (and the tail of the last kept block zeroed); a longer size
// leaves a hole. Committed: freed blocks must reach the medium as free
// before anything may reuse them for data.
@ e4fs_truncate_ino * Ext4Vol v i ino i len → i {
    : i ok ( __e4fs_begin v )
    ? < ok 0 { ^ ok } {}
    ? < len 0 { ^ ( fs_einval ) } {}
    : Ext4Get g ( e4_inode_get v ino )
    ? < . g err 0 { ^ . g err } {}
    : Ext4Ino n . g n
    ? ( e4_iis_dir n ) { ^ ( fs_eisdir ) } {}
    ? ! ( e4_inode_readable n ) { ^ ( fs_eopnotsupp ) } {}
    : i size ( e4_isize n )
    ? < len size {
        : i keep >> + len - . v bs 1 . v bs_log
        // The new size is set BEFORE any block is freed: a long cut commits
        // in steps, and a crash between them is finished at the next mount
        // from i_size — which must already be the size asked for. (The
        // mount's orphan pass zeroes the kept tail too.)
        ( e4_iset_size n len )
        // An inode with no links is on the orphan list already (unlinked
        // while open): it stays there, and is not added a second time.
        : i rc ( e4_ext_truncate v n keep == ( e4_ilinks n ) 0 )
        ? < rc 0 { ^ rc } {}
        // The tail of the last kept block, zeroed only once the cut has
        // succeeded: a cut that fails and is rolled back must leave the
        // file's bytes as they were.
        : i z ( e4_zero_tail v n len )
        ? < z 0 { ^ z } {}
    } {
        // (Converted or not, this operation ends in a commit.)
        : i rc2 ( e4_ensure_extents v n )
        ? < rc2 0 { ^ rc2 } {}
    }
    ( e4_iset_size n len )
    ( e4_touch v n )
    ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
    ^ ( e4_commit v )
}

@ __e4fs_truncate i vol s path i len → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    : *Ext4Vol v ( e4_vol vol )
    : E4Res r ( e4_lookup v path T )
    ? < . r err 0 { ^ . r err } {}
    ? == . r ino 0 { ^ ( fs_enoent ) } {}
    ^ ( e4fs_truncate_ino v . r ino len )
}

@ e4fs_ftruncate i h i len → i {
    : *E4File f ( __e4f h )
    ? == # i f 0 { ^ ( fs_ebadf ) } {}
    ? == 0 & . f flags 3 { ^ ( fs_einval ) } {}  // not open for writing
    ^ ( __e4fs_atomic . f vol ( e4fs_truncate_ino ( e4_vol . f vol ) . f ino len ) )
}

// Write `src` at byte `pos` of inode `n`; bytes written. Blocks are
// allocated as runs; data goes to the device at once (ordered mode: it
// is on the medium before the commit that makes it reachable). However
// it ends — all of it, a prefix (the volume filled up half-way), or
// nothing — the inode is written back with exactly what was accepted: a
// short count the caller is told must be what a later commit publishes.
@ __e4_write_at * Ext4Vol v Ext4Ino n i pos ( Slice u ) src → i {
    : i r ( __e4_write_body v n pos src )
    // Refusals that change nothing (no room, checked before the tree is
    // touched) leave the inode consistent with what was accepted. A
    // failure that may have left the tree half-changed stops the volume
    // (dead: nothing more is committed), so its state is never stored.
    ? . v dead { ^ ? < r 0 r ( fs_eio ) } {}
    ( e4_touch v n )
    ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
    ^ r
}

@ __e4_write_body * Ext4Vol v Ext4Ino n i pos ( Slice u ) src → i {
    : i want ( slice_len [u] src )
    ? > + pos want * 4294967296 . v bs { ^ ( fs_efbig ) } {}
    : i er ( e4_ensure_extents v n )
    ? < er 0 { ^ er } {}
    ? == er 1 {
        ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
        : i ec ( e4_commit v )
        ? < ec 0 { ^ ec } {}
    } {}
    : ~ i done 0
    : ~ i goal 0
    ~ < done want {
        : i at + pos done
        : i lblk >> at . v bs_log
        : i boff & at - . v bs 1
        : E4Map m ( e4_bmap v n lblk )
        ? < . m err 0 { ^ ? > done 0 done . m err } {}
        : i left - want done
        : ~ i pblk . m pblk
        : ~ i run . m len
        : b fresh == pblk 0
        ? fresh {
            // A hole: allocate as much of it as this write covers.
            : i need >> + + boff left - . v bs 1 . v bs_log
            : i cap ? < run need run need
            : i g ? > goal 0 goal ( e4_gd_inode_table v / - . n ino 1 . v ipg )
            : E4Run r ( e4_balloc v g ? > cap 32768 32768 cap )
            ? < . r err 0 { ^ ? > done 0 done . r err } {}
            = pblk . r start
            = run . r n
        } {}
        : i span - << run . v bs_log boff
        : i chunk ? < span left span left
        : i nblk >> + + boff chunk - . v bs 1 . v bs_log
        ( e4_data_forget v pblk nblk )
        // Partial first and last blocks are read, patched and written;
        // a fresh or unwritten block starts from zeros, not from
        // whatever the medium held.
        : b zeroed | fresh . m unwritten
        : ~ i w 0
        : ~ i k 0
        ~ < k nblk {
            : i bstart ? == k 0 boff 0
            : i room - . v bs bstart
            : i take ? < - chunk w room - chunk w room
            ? && == bstart 0 == take . v bs {
                : ( Slice u ) whole ( slice_window [u] src + done w . v bs )
                ? ! ( blk_write_raw . v dev ( slice_data [u] whole ) * + pblk k . v spb . v spb ) { ^ ? > done 0 done ( fs_eio ) } {}
            } {
                ? zeroed {
                    ( _e4_zero . v scratch 0 . v bs )
                } {
                    ? ! ( _e4_dev_read v . v scratch 0 + pblk k 1 ) { ^ ? > done 0 done ( fs_eio ) } {}
                }
                : i _c ( slice_copy [u] ( slice_window [u] ( slice_from_vec [u] . v scratch ) bstart take ) ( slice_window [u] src + done w take ) )
                ? ! ( _e4_dev_write v . v scratch 0 + pblk k 1 ) { ^ ? > done 0 done ( fs_eio ) } {}
            }
            = w + w take
            = k + k 1
        }
        ? fresh {
            : i rc ( e4_ext_insert v n lblk pblk nblk F )
            ? < rc 0 {
                // The run is referenced by nothing: give it back now (it
                // never held anything a commit published, so it may be
                // reused at once).
                : i rb ( e4_bfree v pblk run )
                ? < rb 0 { ^ rb } {}
                ^ ? > done 0 done rc
            } {}
            ( e4_iset_blocks v n + ( e4_iblocks v n ) * nblk . v spb )
            // The run may have been longer than this chunk needed.
            ? > run nblk {
                : i rf ( e4_bfree v + pblk nblk - run nblk )
                ? < rf 0 { ^ rf } {}
            } {}
        } {
            ? . m unwritten {
                : i rc2 ( e4_ext_mark_written v n lblk nblk )
                ? < rc2 0 { ^ ? > done 0 done rc2 } {}
            } {}
        }
        = goal + pblk nblk
        = done + done chunk
        ? > + pos done ( e4_isize n ) { ( e4_iset_size n + pos done ) } {}
        // A long write commits as it goes, each time at a consistent
        // point: the size covers exactly the blocks written so far.
        ? >= . v ndirty ( e4_dirty_high ) {
            ( e4_touch v n )
            ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
            : i cr ( e4_commit v )
            ? < cr 0 { ^ cr } {}
        } {}
    }
    ( e4_touch v n )
    ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
    ^ done
}

@ e4fs_write_raw i h * u buf i n → i {
    : *E4File f ( __e4f h )
    ? == # i f 0 { ^ ( fs_ebadf ) } {}
    ? . f dir { ^ ( fs_eisdir ) } {}
    ? == 0 & . f flags 3 { ^ ( fs_ebadf ) } {}  // O_RDONLY
    ? < n 0 { ^ ( fs_einval ) } {}
    : *Ext4Vol v ( e4_vol . f vol )
    : i ok ( __e4w_ok v )
    ? < ok 0 { ^ ok } {}
    ? == n 0 { ^ 0 } {}
    : Ext4Get g ( e4_inode_get v . f ino )
    ? < . g err 0 { ^ . g err } {}
    ? ! ( e4_inode_readable . g n ) { ^ ( fs_eopnotsupp ) } {}
    ? != 0 & . f flags ( e4fs_o_append ) { = . f pos ( e4_isize . g n ) } {}
    : i got ( __e4_write_at v . g n . f pos ( slice_from_raw [u] buf n ) )
    ? > got 0 { = . f pos + . f pos got } {}
    // A write stops between chunks, each a consistent state, so running
    // out of room needs no undo. Corruption met, or a device that
    // refused, does: the volume stops taking writes, and what is on the
    // medium stays the last commit.
    ? | == got ( fs_ecorrupt ) == got ( fs_eio ) { = . v dead T } {}
    ^ got
}

@ e4fs_write i h ( Vec u ) src i off i n → i {
    ? | | < off 0 < n 0 > n - ( vec_len [u] src ) off { ^ ( fs_einval ) } {}
    : ( Slice u ) w ( slice_window [u] ( slice_from_vec [u] src ) off n )
    ^ ( e4fs_write_raw h ( slice_data [u] w ) n )
}

@ e4fs_fsync i h → i {
    : *E4File f ( __e4f h )
    ? == # i f 0 { ^ ( fs_ebadf ) } {}
    ^ ( e4_commit ( e4_vol . f vol ) )
}

// Drop one link of inode `ino`; at zero links its blocks, xattr block
// and the inode itself are freed.
@ __e4_unlink_ino * Ext4Vol v i ino → i {
    : Ext4Get g ( e4_inode_get v ino )
    ? < . g err 0 { ^ . g err } {}
    : Ext4Ino n . g n
    : b dir ( e4_iis_dir n )
    ? dir { ( e4_iput16 n 26 0 ) } { ( __e4_link_less n ) }
    ? > ( e4_ilinks n ) 0 {
        ( e4_touch v n )
        ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
        ^ 0
    } {}
    // Still open somewhere: the inode lives until its last close, on the
    // orphan list meanwhile (so a crash before that close frees it at the
    // next mount). Linux keeps an open unlinked file the same way.
    ? ( __e4f_open_on . v vid ino ) {
        ( e4_touch v n )
        ( e4_orphan_add v n )
        ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
        ^ 0
    } {}
    ^ ( __e4_free_ino v n F )
}

// As __e4_unlink_ino, but an inode left with no links is only put on the
// orphan list and its number returned (0 when it keeps links): rename
// frees a replaced target AFTER the whole rename has committed — a long
// free commits in steps, and none of them may publish a half-done
// rename (two names on an inode that counts one link).
@ __e4_unlink_later * Ext4Vol v i ino → i {
    : Ext4Get g ( e4_inode_get v ino )
    ? < . g err 0 { ^ . g err } {}
    : Ext4Ino n . g n
    : b dir ( e4_iis_dir n )
    ? dir { ( e4_iput16 n 26 0 ) } { ( __e4_link_less n ) }
    ( e4_touch v n )
    ? > ( e4_ilinks n ) 0 {
        ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
        ^ 0
    } {}
    ( e4_orphan_add v n )
    ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
    ? ( __e4f_open_on . v vid ino ) { ^ 0 } {}  // freed at its last close
    ^ ino
}

// Free a linkless inode: its blocks, its xattr block, the inode itself.
// `listed`: it is on the orphan list (it was unlinked while open) and is
// taken off it here.
@ __e4_free_ino * Ext4Vol v Ext4Ino n b listed → i {
    : i ino . n ino
    : b dir ( e4_iis_dir n )
    // A fast symlink keeps its target in i_block: nothing to free there.
    : b fast_link && ( e4_iis_lnk n ) && < ( e4_isize n ) 60 == 0 & ( e4_iflags n ) ( e4_fl_extents )
    ? ! fast_link {
        : i rc ( e4_ext_truncate v n 0 listed )
        ? < rc 0 { ^ rc } {}
    } {}
    ? listed {
        : i od ( e4_orphan_del v ino )
        ? < od 0 { ^ od } {}
    } {}
    : i xr ( e4_xattr_release v n )
    ? < xr 0 { ^ xr } {}
    ( e4_iset_size n 0 )
    ( e4_iput32 n 20 ( e4_dtime v ) )  // dtime
    ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
    ^ ( e4_ifree v ino dir )
}

// Parent directory and the found record of `path` (not followed).
: E4Where {
    i parent
    E4Dent de
    i err
}

@ __e4_where * Ext4Vol v s path → E4Where {
    : E4Dent none @ E4Dent { 0 0 0 0 0 }
    : E4Res r ( e4_lookup v path F )
    ? < . r err 0 { ^ @ E4Where { 0 none . r err } } {}
    ? == . r ino 0 { ^ @ E4Where { . r parent none ( fs_enoent ) } } {}
    : ( Vec u ) leaf ( vec_new [u] )
    ? ! ( __e4_leaf path leaf ) { ^ @ E4Where { 0 none ( fs_ebusy ) } } {}  // the root
    // `.` and `..` name a directory through another name; removing or
    // renaming one would unhook a record its directory needs (EINVAL, as
    // Linux answers).
    ? ( __e4_is_dots leaf ) { ^ @ E4Where { 0 none ( fs_einval ) } } {}
    : Ext4Get pg ( e4_inode_get v . r parent )
    ? < . pg err 0 { ^ @ E4Where { 0 none . pg err } } {}
    : E4Dent de ( e4_dir_find v . pg n leaf 0 ( vec_len [u] leaf ) )
    ? < . de err 0 { ^ @ E4Where { 0 none . de err } } {}
    ? == . de ino 0 { ^ @ E4Where { 0 none ( fs_enoent ) } } {}
    ^ @ E4Where { . r parent de 0 }
}

@ __e4fs_unlink i vol s path → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    : *Ext4Vol v ( e4_vol vol )
    : i ok ( __e4fs_begin v )
    ? < ok 0 { ^ ok } {}
    : E4Where w ( __e4_where v path )
    ? < . w err 0 { ^ . w err } {}
    : Ext4Get tg ( e4_inode_get v . . w de ino )
    ? < . tg err 0 { ^ . tg err } {}
    ? ( e4_iis_dir . tg n ) { ^ ( fs_eisdir ) } {}
    : Ext4Get pg ( e4_inode_get v . w parent )
    ? < . pg err 0 { ^ . pg err } {}
    : i rc ( e4_dir_remove v . pg n . w de )
    ? < rc 0 { ^ rc } {}
    ( e4_touch v . pg n )
    ? ! ( e4_inode_put v . pg n ) { ^ ( fs_eio ) } {}
    : i rc2 ( __e4_unlink_ino v . . w de ino )
    ? < rc2 0 { ^ rc2 } {}
    ^ ( e4_commit v )
}

@ __e4fs_mkdir i vol s path → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    : *Ext4Vol v ( e4_vol vol )
    : i ok ( __e4fs_begin v )
    ? < ok 0 { ^ ok } {}
    : E4Res r ( e4_lookup v path F )
    ? < . r err 0 { ^ . r err } {}
    ? != . r ino 0 { ^ ( fs_eexist ) } {}
    : ( Vec u ) leaf ( vec_new [u] )
    ? ! ( __e4_leaf path leaf ) { ^ ( fs_eexist ) } {}
    : i made ( e4fs_create_in v . r parent leaf ( e4_s_ifdir ) 493 )
    ^ ? < made 0 made 0
}

@ __e4fs_rmdir i vol s path → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    : *Ext4Vol v ( e4_vol vol )
    : i ok ( __e4fs_begin v )
    ? < ok 0 { ^ ok } {}
    : E4Where w ( __e4_where v path )
    ? < . w err 0 { ^ . w err } {}
    : Ext4Get tg ( e4_inode_get v . . w de ino )
    ? < . tg err 0 { ^ . tg err } {}
    ? ! ( e4_iis_dir . tg n ) { ^ ( fs_enotdir ) } {}
    : i em ( e4_dir_empty v . tg n )
    ? < em 0 { ^ em } {}
    ? == em 0 { ^ ( fs_enotempty ) } {}
    : Ext4Get pg ( e4_inode_get v . w parent )
    ? < . pg err 0 { ^ . pg err } {}
    : i rc ( e4_dir_remove v . pg n . w de )
    ? < rc 0 { ^ rc } {}
    ( __e4_link_less . pg n )
    ( e4_touch v . pg n )
    ? ! ( e4_inode_put v . pg n ) { ^ ( fs_eio ) } {}
    : i rc2 ( __e4_unlink_ino v . . w de ino )
    ? < rc2 0 { ^ rc2 } {}
    ^ ( e4_commit v )
}

// Is `anc` (a directory) `ino` or one of its ancestors? Walks `..` up
// from `ino` to the root; bounded by the inode count.
@ __e4_is_ancestor * Ext4Vol v i anc i ino → i {
    : ~ i cur ino
    : ~ i steps 0
    : ( Vec u ) dd ( vec_zeroed [u] 2 )
    : b _a ( vec_set [u] dd 0 # u 46 )
    : b _b ( vec_set [u] dd 1 # u 46 )
    ~ T {
        ? == cur anc { ^ 1 } {}
        ? == cur ( e4_root_ino ) { ^ 0 } {}
        = steps + steps 1
        ? > steps . v ninodes { ^ ( fs_ecorrupt ) } {}
        : Ext4Get g ( e4_inode_get v cur )
        ? < . g err 0 { ^ . g err } {}
        : E4Dent de ( e4_dir_find v . g n dd 0 2 )
        ? < . de err 0 { ^ . de err } {}
        ? == . de ino 0 { ^ ( fs_ecorrupt ) } {}
        = cur . de ino
    }
    ^ 0
}

@ __e4fs_rename i vol s oldp s newp → i {
    : ~ i later 0  // a replaced target freed after the rename commits
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    : *Ext4Vol v ( e4_vol vol )
    : i ok ( __e4fs_begin v )
    ? < ok 0 { ^ ok } {}
    : E4Where wo ( __e4_where v oldp )
    ? < . wo err 0 { ^ . wo err } {}
    : i ino . . wo de ino
    : Ext4Get og ( e4_inode_get v ino )
    ? < . og err 0 { ^ . og err } {}
    : b isdir ( e4_iis_dir . og n )
    : i ft ( __e4_ft_of_mode ( e4_imode . og n ) )
    : E4Res rn ( e4_lookup v newp F )
    ? < . rn err 0 { ^ . rn err } {}
    : ( Vec u ) leaf ( vec_new [u] )
    ? ! ( __e4_leaf newp leaf ) { ^ ( fs_ebusy ) } {}
    ? ( __e4_is_dots leaf ) { ^ ( fs_einval ) } {}
    : i np . rn parent
    // A directory may not move under itself.
    ? isdir {
        : i an ( __e4_is_ancestor v ino np )
        ? < an 0 { ^ an } {}
        ? == an 1 { ^ ( fs_einval ) } {}
    } {}
    ? != . rn ino 0 {
        ? == . rn ino ino { ^ 0 } {}  // the same file under both names
        : Ext4Get tg ( e4_inode_get v . rn ino )
        ? < . tg err 0 { ^ . tg err } {}
        : b tdir ( e4_iis_dir . tg n )
        ? && isdir ! tdir { ^ ( fs_enotdir ) } {}
        ? && ! isdir tdir { ^ ( fs_eisdir ) } {}
        ? tdir {
            : i em ( e4_dir_empty v . tg n )
            ? < em 0 { ^ em } {}
            ? == em 0 { ^ ( fs_enotempty ) } {}
        } {}
        // Point the new name at the moved inode, then drop the old target.
        : Ext4Get ng ( e4_inode_get v np )
        ? < . ng err 0 { ^ . ng err } {}
        : E4Dent nde ( e4_dir_find v . ng n leaf 0 ( vec_len [u] leaf ) )
        ? | < . nde err 0 == . nde ino 0 { ^ ( fs_ecorrupt ) } {}
        : i rt ( e4_dir_retarget v . ng n nde ino ft )
        ? < rt 0 { ^ rt } {}
        // The new parent loses the replaced directory's `..`; when the
        // moved directory comes from another parent, it gains that one's
        // back — net nothing.
        ? && tdir == np . wo parent { ( __e4_link_less . ng n ) } {}
        ( e4_touch v . ng n )
        ? ! ( e4_inode_put v . ng n ) { ^ ( fs_eio ) } {}
        = later ( __e4_unlink_later v . rn ino )
        ? < later 0 { ^ later } {}
    } {
        : Ext4Get ng2 ( e4_inode_get v np )
        ? < . ng2 err 0 { ^ . ng2 err } {}
        ? ! ( e4_iis_dir . ng2 n ) { ^ ( fs_enotdir ) } {}
        : i ad ( e4_dir_add v . ng2 n leaf 0 ( vec_len [u] leaf ) ino ft )
        ? < ad 0 { ^ ad } {}
        ? && isdir != np . wo parent { ( __e4_link_more . ng2 n ) } {}
        ( e4_touch v . ng2 n )
        ? ! ( e4_inode_put v . ng2 n ) { ^ ( fs_eio ) } {}
    }
    // The old name goes (re-read: the directory may be the one just
    // changed).
    : Ext4Get opg ( e4_inode_get v . wo parent )
    ? < . opg err 0 { ^ . opg err } {}
    : ( Vec u ) oleaf ( vec_new [u] )
    ? ! ( __e4_leaf oldp oleaf ) { ^ ( fs_ebusy ) } {}
    : E4Dent ode ( e4_dir_find v . opg n oleaf 0 ( vec_len [u] oleaf ) )
    ? | < . ode err 0 != . ode ino ino { ^ ( fs_ecorrupt ) } {}
    : i rm ( e4_dir_remove v . opg n ode )
    ? < rm 0 { ^ rm } {}
    ? && isdir != np . wo parent { ( __e4_link_less . opg n ) } {}
    ( e4_touch v . opg n )
    ? ! ( e4_inode_put v . opg n ) { ^ ( fs_eio ) } {}
    // A directory that changed parents has its `..` repointed.
    ? && isdir != np . wo parent {
        : Ext4Get mg ( e4_inode_get v ino )
        ? < . mg err 0 { ^ . mg err } {}
        : ( Vec u ) dd ( vec_zeroed [u] 2 )
        : b _a ( vec_set [u] dd 0 # u 46 )
        : b _b ( vec_set [u] dd 1 # u 46 )
        : E4Dent dde ( e4_dir_find v . mg n dd 0 2 )
        ? | < . dde err 0 == . dde ino 0 { ^ ( fs_ecorrupt ) } {}
        : i rr ( e4_dir_retarget v . mg n dde np ( e4_ft_dir ) )
        ? < rr 0 { ^ rr } {}
    } {}
    : Ext4Get cg ( e4_inode_get v ino )
    ? < . cg err 0 { ^ . cg err } {}
    ( e4_touch v . cg n )
    ? ! ( e4_inode_put v . cg n ) { ^ ( fs_eio ) } {}
    : i cm ( e4_commit v )
    ? < cm 0 { ^ cm } {}
    // The rename is on the medium; now the replaced target goes (it is
    // on the orphan list until it has).
    // A failure there does not undo the rename, which is on the medium:
    // the freeing is rolled back, the target stays on the orphan list for
    // the next mount to finish, and the rename reports success.
    ? > later 0 {
        : Ext4Get tg2 ( e4_inode_get v later )
        ? < . tg2 err 0 { ( e4_rollback v ) ^ 0 } {}
        : i fr ( __e4_free_ino v . tg2 n T )
        ? < fr 0 { ( e4_rollback v ) ^ 0 } {}
        : i c2 ( e4_commit v )
        ? < c2 0 { ( e4_rollback v ) ^ 0 } {}
    } {}
    ^ 0
}

// Run a metadata operation fail-atomically: it started from a committed
// state (__e4fs_begin, called by the operation before it changes
// anything) and, when it fails, everything it changed is thrown away.
@ __e4fs_atomic i vol i rc → i {
    ? < rc 0 { ( e4_rollback ( e4_vol vol ) ) } {}
    ^ rc
}

@ __e4fs_begin * Ext4Vol v → i {
    : i ok ( __e4w_ok v )
    ? < ok 0 { ^ ok } {}
    ^ ( e4_savepoint v )
}

// Set inode `path`'s modification (and access) time; its change time
// becomes the volume's clock. The nanoseconds are kept when the inode
// has room for them (extra_isize).
@ __e4fs_utime i vol s path i mtime i mtime_ns → i {
    : *Ext4Vol v ( e4_vol vol )
    : i ok ( __e4fs_begin v )
    ? < ok 0 { ^ ok } {}
    : E4Res r ( e4_lookup v path T )
    ? < . r err 0 { ^ . r err } {}
    ? == . r ino 0 { ^ ( fs_enoent ) } {}
    : Ext4Get g ( e4_inode_get v . r ino )
    ? < . g err 0 { ^ . g err } {}
    : Ext4Ino n . g n
    ( e4_touch v n )
    ( e4_iput32 n 8 & mtime 4294967295 )
    ( e4_iput32 n 16 & mtime 4294967295 )
    // extra: (nanoseconds << 2) | epoch bits 32-33. Each field only
    // where the inode's extra area reaches it: past it begin in-inode
    // extended attributes.
    : i ex | << & mtime_ns 1073741823 2 & >> mtime 32 3
    ? >= ( e4_iextra n ) 12 { ( e4_iput32 n 136 ex ) } {}
    ? >= ( e4_iextra n ) 16 { ( e4_iput32 n 140 ex ) } {}
    ? ! ( e4_inode_put v n ) { ^ ( fs_eio ) } {}
    ^ ( e4_commit v )
}

@ e4fs_utime i vol s path i mtime i mtime_ns → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    ^ ( __e4fs_atomic vol ( __e4fs_utime vol path mtime mtime_ns ) )
}

// Free blocks / free inodes on volume `vol` (as its superblock counts
// them), or -errno.
@ e4fs_free_blocks i vol → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    ^ ( e4_free_blocks ( e4_vol vol ) )
}

@ e4fs_free_inodes i vol → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    ^ ( e4_free_inodes ( e4_vol vol ) )
}

// Commit everything on volume `vol`.
@ e4fs_sync i vol → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    ^ ( e4_commit ( e4_vol vol ) )
}

@ e4fs_unlink i vol s path → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    ^ ( __e4fs_atomic vol ( __e4fs_unlink vol path ) )
}

@ e4fs_mkdir i vol s path → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    ^ ( __e4fs_atomic vol ( __e4fs_mkdir vol path ) )
}

@ e4fs_rmdir i vol s path → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    ^ ( __e4fs_atomic vol ( __e4fs_rmdir vol path ) )
}

@ e4fs_rename i vol s oldp s newp → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    ^ ( __e4fs_atomic vol ( __e4fs_rename vol oldp newp ) )
}

@ e4fs_truncate i vol s path i len → i {
    ? ! ( e4_vol_live vol ) { ^ ( fs_ebadf ) } {}
    ^ ( __e4fs_atomic vol ( __e4fs_truncate vol path len ) )
}
