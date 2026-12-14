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
$ `stdlib/fs/ext4dir.nu`
$ `stdlib/fs/ext4.nu`
$ `stdlib/fs/ext4alloc.nu`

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
    ? ! ( __e4_dev_read v b 0 . m pblk 1 ) { ^ ( fs_eio ) } {}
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
                ? last { ^ @ E4Res { 0 cur 0 } } {}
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
                : i dn + ( __e4_vi depth 0 ) 1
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

@ e4_lookup * Ext4Vol v s path b follow → E4Res {
    : ( Vec u ) pb ( __e4_path_bytes path )
    : ( Vec i ) depth ( vec_zeroed [i] 1 )
    ^ ( __e4_walk v pb ( e4_root_ino ) follow depth )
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
    : E4Res r ( e4_lookup v path == 0 & flags ( e4fs_o_nofollow ) )
    ? < . r err 0 { ^ . r err } {}
    ? == . r ino 0 {
        ? == 0 & flags ( e4fs_o_creat ) { ^ ( fs_enoent ) } {}
        : ( Vec u ) leaf ( vec_new [u] )
        ? ! ( __e4_leaf path leaf ) { ^ ( fs_einval ) } {}
        : i made ( e4fs_create_in v . r parent leaf ( e4_s_ifreg ) 420 )
        ? < made 0 { ^ made } {}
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
        ? < tr 0 { ^ tr } {}
    } {}
    ^ ( __e4f_attach vol . r ino flags isdir )
}

@ e4fs_close i h → i {
    : *E4File f ( __e4f h )
    ? == # i f 0 { ^ ( fs_ebadf ) } {}
    : *Ext4Vol v ( e4_vol . f vol )
    = . f used F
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
            ? && == boff 0 >= chunk . v bs {
                : i nb >> chunk . v bs_log
                : i bytes << nb . v bs_log
                : ( Slice u ) whole ( slice_window [u] dst done bytes )
                ? ! ( blk_read_raw . v dev ( slice_data [u] whole ) * . m pblk . v spb * nb . v spb ) { ^ ? > done 0 done ( fs_eio ) } {}
                = done + done bytes
                ? == bytes chunk { = chunk 0 } { = chunk - 0 1 }
            } {
                : i room - . v bs boff
                : i got ? < chunk room chunk room
                ? ! ( __e4_dev_read v . v scratch 0 . m pblk 1 ) { ^ ? > done 0 done ( fs_eio ) } {}
                : i _c ( slice_copy [u] ( slice_window [u] dst done got ) ( slice_window [u] ( slice_from_vec [u] . v scratch ) boff got ) )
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
    : b _r ( vec_resize_zeroed [u] out + base n )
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
            : ~ i t ( __e4_vi ft 0 )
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
