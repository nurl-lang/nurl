// unikernel/fs/disk.nu — the guest's volumes, as the VFS in
// `boot/vfs.c` calls them.
//
// This is the disk's counterpart to `net/sockets.nu`: a shim whose only
// job is to answer a set of `nurl_*` symbols the C side declares, over
// layers that were written and tested somewhere the hardware is not.
// Everything here is bookkeeping — the mount table and the filesystems
// are `stdlib/fs/` (fsmount.nu, ext4*.nu, fat*.nu), the devices are
// `drivers/virtioblk.nu`.
//
// WHICH VOLUMES. When the command line carries `vfs.fstab=` (Unikraft
// Cloud writes one per instance with volumes), its entries are mounted
// where they say — ext4 or FAT, on `bd0`, `bd1`, … — and a blank volume
// is formatted with the type its entry names (stdlib/fs/fsmount.nu has
// the format). A volume that will not mount STOPS the program with the
// reason: a guest that went on without its data would serve the wrong
// thing quietly. Without `vfs.fstab`, the first disk is mounted at `/`,
// whatever it holds (ext4 or FAT), and `disk=` says how:
//
//   disk=rw       mount read-write (the default when a device exists)
//   disk=ro       mount read-only — every write is refused with EROFS
//   disk=format   format the device (FAT), then mount read-write. ONLY
//                 when the volume does not mount: a `disk=format` that
//                 reformatted a perfectly good filesystem on every boot
//                 would be a data-loss switch spelled as a convenience
//   disk=off      there is no filesystem, whatever the machine has
//
// WHEN. On the first call that needs a volume, not at boot: a machine
// whose program never opens a file never touches its devices.
//
// The clock comes from `wallclock=`, which the boot code already turns
// into an environment variable — so a file written by a guest that was
// told the time carries that time, and one written by a guest that was
// not carries 0 (ext4) or 1980 (FAT), the honest answers rather than
// plausible ones.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/hal/blockdev.nu`
$ `stdlib/fs/fsmount.nu`

: ~ i g_state 0  // 0 = untried, 1 = mounted, 2 = nothing to mount

// A copy of environment variable `name` ("" when unset): everything after
// works on the owned copy.
@ __env s name → String { ^ ( string_from ( getenv name ) ) }

// The epoch, if the machine was told it. `wallclock=` is seconds; an
// unparseable one is treated as absent rather than as zero, because
// zero is a time (1970) and absent is not.
@ __wallclock → i {
    : String w ( __env `wallclock` )
    : ( Slice u ) b ( string_bytes w )
    : i n ( slice_len [u] b )
    ? == n 0 { ^ 0 } {}
    : ~ i v 0
    : ~ i k 0
    ~ < k n {
        : i c # i ( slice_at [u] b k )
        ? || < c 48 > c 57 { ^ 0 } {}
        = v + * v 10 - c 48
        = k + k 1
    }
    ^ v
}

@ __mode_is String m s want → b { ^ != 0 ( nurl_str_eq ( string_data m ) want ) }

@ __mount_once → b {
    ? == g_state 1 { ^ T } {}
    ? == g_state 2 { ^ F } {}
    = g_state 2
    : String spec ( __env `vfs.fstab` )
    ? > ( string_len spec ) 0 {
        : i rc ( fsm_fstab ( string_data spec ) )
        ? < rc 0 {
            : String why ( string_from `vfs.fstab: ` )
            ( string_push_str why ( fsm_why ) )
            ( panic ( string_data why ) )
        } {}
        ? > ( fsm_count ) 0 { = g_state 1 } {}
    } {
        : String mode ( __env `disk` )
        ? ( __mode_is mode `off` ) { ^ F } {}
        ? ! ( blk_present 0 ) { ^ F } {}
        : b want_rw ! ( __mode_is mode `ro` )
        ? >= ( fsm_mount 0 `/` 0 want_rw F ) 0 { = g_state 1 } {
            // Only now, and only when asked: an unmountable device plus
            // `disk=format` is the one case where writing a filesystem
            // over whatever is there is what the operator meant.
            ? ( __mode_is mode `format` ) {
                ? ( fat_format 0 `NURLDISK` ) {
                    ? >= ( fsm_mount 0 `/` ( fsm_kind_fat ) T F ) 0 { = g_state 1 } {}
                } {}
            } {}
        }
    }
    ? == g_state 1 { ( fsm_set_time ( __wallclock ) ) } {}
    ^ == g_state 1
}

@ nurl_disk_ready → i { ^ ? ( __mount_once ) 1 0 }

// May `path` be written: is its volume mounted read-write?
@ nurl_disk_writable s path → i {
    ? ! ( __mount_once ) { ^ 0 } {}
    ^ ? ( fsm_writable path ) 1 0
}

// Does a volume own `path` ahead of the image's archive (it is under a
// mount point other than `/`)?
@ nurl_disk_owns s path → i {
    ? ! ( __mount_once ) { ^ 0 } {}
    ^ ? ( fsm_owns path ) 1 0
}

@ nurl_disk_open s path i flags → i {
    ? ! ( __mount_once ) { ^ - 0 19 } {}  // ENODEV
    ^ ( fsm_open path flags )
}

// SAFETY: requires that `buf` has room for `n` bytes.
raw @ nurl_disk_read i h * u buf i n → i { ^ ( fsm_read_raw h buf n ) }

// SAFETY: requires that `buf` holds `n` bytes.
raw @ nurl_disk_write i h * u buf i n → i { ^ ( fsm_write_raw h buf n ) }

@ nurl_disk_lseek i h i off i whence → i { ^ ( fsm_seek h off whence ) }

@ nurl_disk_close i h → i { ^ ( fsm_close h ) }

@ nurl_disk_size i h → i { ^ ( fsm_size h ) }

@ nurl_disk_fsync i h → i { ^ ( fsm_fsync h ) }

@ nurl_disk_sync → i {
    ? != g_state 1 { ^ 0 } {}
    ^ ( fsm_sync )
}

// stat: the kind of `path` (0 none, 1 file, 2 directory, 3 symlink) or
// -errno; nurl_disk_stat_field then reads the size (1), mtime (2),
// mtime nanoseconds (3), mode (4), inode (5), links (6).
@ nurl_disk_stat s path → i {
    ? ! ( __mount_once ) { ^ 0 } {}
    ^ ( fsm_stat path )
}

@ nurl_disk_fstat i h → i { ^ ( fsm_fstat h ) }

// lstat: as nurl_disk_stat, but a symlink answers for itself.
@ nurl_disk_lstat s path → i {
    ? ! ( __mount_once ) { ^ 0 } {}
    ^ ( fsm_lstat path )
}

@ nurl_disk_utime s path i mtime i mtime_ns → i {
    ? ! ( __mount_once ) { ^ - 0 19 } {}
    ^ ( fsm_utime path mtime mtime_ns )
}

@ nurl_disk_stat_field i k → i { ^ ( fsm_stat_field k ) }

@ nurl_disk_exists s path → i {
    ? ! ( __mount_once ) { ^ 0 } {}
    ^ ? > ( fsm_stat path ) 0 1 0
}

@ nurl_disk_is_dir s path → i {
    ? ! ( __mount_once ) { ^ 0 } {}
    ^ ? == ( fsm_stat path ) 2 1 0
}

@ nurl_disk_stat_size s path → i {
    ? ! ( __mount_once ) { ^ - 0 19 } {}
    : i k ( fsm_stat path )
    ? < k 0 { ^ k } {}
    ? == k 0 { ^ - 0 2 } {}
    ^ ( fsm_stat_field ( fsm_st_size ) )
}

@ nurl_disk_unlink s path → i {
    ? ! ( __mount_once ) { ^ - 0 19 } {}
    ^ ( fsm_unlink path )
}

@ nurl_disk_rename s a s b → i {
    ? ! ( __mount_once ) { ^ - 0 19 } {}
    ^ ( fsm_rename a b )
}

@ nurl_disk_mkdir s path → i {
    ? ! ( __mount_once ) { ^ - 0 19 } {}
    ^ ( fsm_mkdir path )
}

@ nurl_disk_rmdir s path → i {
    ? ! ( __mount_once ) { ^ - 0 19 } {}
    ^ ( fsm_rmdir path )
}

@ nurl_disk_truncate s path i len → i {
    ? ! ( __mount_once ) { ^ - 0 19 } {}
    ^ ( fsm_truncate path len )
}

@ nurl_disk_ftruncate i h i len → i { ^ ( fsm_ftruncate h len ) }

// ── directory reading ───────────────────────────────────────────────
//
// `getdents64` in the guest is built out of these two: a handle opened
// on a directory, then one name at a time. The name is copied into the
// caller's buffer rather than returned as a string, because the caller
// is C and an owned `s` crossing that boundary is a leak nobody frees.

@ nurl_disk_opendir s path → i {
    ? ! ( __mount_once ) { ^ - 0 19 } {}
    ^ ( fsm_opendir path )
}

// Why the last nurl_disk_readdir_name that answered -2 did.
: ~ i g_dir_errno 0

@ nurl_disk_dir_errno → i { ^ g_dir_errno }

// The next entry's name into `buf` (at most `cap` bytes including the
// terminator). Returns the name's length, 0 at the end of the
// directory, -1 when the name did not fit — which is a refusal, not a
// truncated name a caller would then look up and fail to find; the
// entry stays pending for the next call — and -2 when the directory
// could not be read (nurl_disk_dir_errno says why), which is not its
// end.
// SAFETY: requires that `buf` has room for `cap` bytes.
raw @ nurl_disk_readdir_name i h s buf i cap → i {
    : String nm ( string_new )
    : i r ( fsm_readdir h nm )
    ? < r 0 { = g_dir_errno - 0 r ^ - 0 2 } {}
    ? == r 0 { ^ 0 } {}
    : i n ( string_len nm )
    ? >= n cap {
        ( fsm_unread h nm ( fsm_dirent_is_dir ) )
        ^ - 0 1
    } {}
    ( nurl_memcpy buf ( string_data nm ) n )
    ( nurl_memset # s + # i buf n 0 1 )
    ^ n
}

@ nurl_disk_dirent_is_dir → i { ^ ? ( fsm_dirent_is_dir ) 1 0 }

@ nurl_disk_closedir i h → i { ^ ( fsm_close h ) }
