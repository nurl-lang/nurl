// stdlib/fs/fsmount.nu — a mount table: volumes (ext4 or FAT) mounted at
// paths, and the POSIX-shaped calls dispatched to whichever volume holds
// a path. This is what the guest's VFS (`unikernel/fs/disk.nu` →
// `unikernel/boot/vfs.c`) calls, and what a host test drives directly.
//
// MOUNTS come from `vfs.fstab` — Unikraft's spelling, which Unikraft
// Cloud writes for every volume an instance is given:
//
//   vfs.fstab="bd0:/www:ext4:0:discard:mkmp"
//
// Each entry is `device:mountpoint:fstype[:flags[:options[:ukopts]]]`
// (lib/vfscore/automount.c), entries separated by spaces (and an
// optional `[ … ]` around the list). `bdN` is the N-th block device.
// `ext4` (and `ext2`/`ext3`, read by the same driver) or `vfat`/`fat`.
// `flags` is a number, bit 0 (MS_RDONLY) meaning read-only. `options`
// are the filesystem's: `discard` is accepted and is a no-op here (the
// device is not asked to trim). `ukopts` are comma-separated: `mkmp`
// asks for the mount point to exist, which it always does here — a
// mount point is a directory of its own, listed in its parent (see
// SYNTHETIC DIRECTORIES).
//
// A VOLUME THAT IS BLANK (its first 64 KiB all zeros — what a fresh
// Unikraft Cloud volume is, state `uninitialized`) is formatted with the
// fstype the entry names before it is mounted. Anything else that does
// not mount is REFUSED, with the reason, never formatted over.
//
// A PATH UNDER A MOUNT POINT BELONGS TO THE VOLUME (as a mount hides what
// is beneath it on Linux): `/www/index.html` with a volume at `/www` is
// the volume's file even if the image's own archive has one. Only a
// volume mounted at `/` stays behind the archive (the archive is part of
// the program; see unikernel/boot/vfs.c).
//
// SYNTHETIC DIRECTORIES. The parents of a mount point that no volume
// holds (`/` for `/www`, `/srv` for `/srv/data`) answer as directories
// listing the next component of each mount point below them, so `ls /`
// shows `www` and `stat("/srv")` is a directory.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/hal/blockdev.nu`
$ `stdlib/fs/fserr.nu`
$ `stdlib/fs/fat.nu`
$ `stdlib/fs/fatfs.nu`
$ `stdlib/fs/fatfmt.nu`
$ `stdlib/fs/ext4fs.nu`
$ `stdlib/fs/ext4fmt.nu`

@ fsm_kind_fat → i { ^ 1 }

@ fsm_kind_ext4 → i { ^ 2 }

@ fsm_max_mounts → i { ^ 8 }

@ fsm_max_open → i { ^ 64 }

// ── the table ───────────────────────────────────────────────────────

: ~ ( Vec String ) g_fsm_path 0  // mount points, no trailing slash ("/" for the root)
: ~ ( Vec i ) g_fsm_kind 0
: ~ ( Vec i ) g_fsm_vol 0  // ext4 volume id (FAT has one global volume)
: ~ ( Vec i ) g_fsm_rw 0
: ~ b g_fsm_made F
: ~ String g_fsm_why 0
// Per handle: (kind, mount, the volume's own handle) — see "handles".
: ~ ( Vec i ) g_fsm_h 0
: ~ ( Vec String ) g_fsm_dirpath 0
// Per handle: a directory entry given back (fsm_unread) because the
// caller had no room for it — 0 none, 1 a file, 2 a directory — and its
// name.
: ~ ( Vec i ) g_fsm_pendk 0
// Per handle on a REAL directory: where its listing is in the mount
// points below it (0 = the directory's own entries are not done yet).
: ~ ( Vec i ) g_fsm_mc 0
// Per handle: a bit per mount whose name below the directory the
// handle's own entries already gave.
: ~ ( Vec i ) g_fsm_mseen 0
: ~ ( Vec String ) g_fsm_pend 0

@ __fsm_init → v {
    ? g_fsm_made { ^ } {}
    = g_fsm_made T
    = g_fsm_path ( vec_new [String] )
    = g_fsm_kind ( vec_new [i] )
    = g_fsm_vol ( vec_new [i] )
    = g_fsm_rw ( vec_new [i] )
    = g_fsm_why ( string_new )
    = g_fsm_h ( vec_zeroed [i] * ( fsm_max_open ) 3 )
    = g_fsm_dirpath ( vec_new [String] )
    = g_fsm_pendk ( vec_zeroed [i] ( fsm_max_open ) )
    = g_fsm_mc ( vec_zeroed [i] ( fsm_max_open ) )
    = g_fsm_mseen ( vec_zeroed [i] ( fsm_max_open ) )
    = g_fsm_pend ( vec_new [String] )
    : ~ i k 0
    ~ < k ( fsm_max_open ) {
        ( vec_push [String] g_fsm_dirpath ( string_new ) )
        ( vec_push [String] g_fsm_pend ( string_new ) )
        = k + k 1
    }
}

@ fsm_count → i { ( __fsm_init ) ^ ( vec_len [String] g_fsm_path ) }

// Why the last mount was refused, for the console.
@ fsm_why → s { ( __fsm_init ) ^ ( string_data g_fsm_why ) }

@ __fsm_fail s a s b i rc → i {
    ( string_clear g_fsm_why )
    ( string_push_str g_fsm_why a )
    ( string_push_str g_fsm_why b )
    ^ rc
}

@ __fsm_vi ( Vec i ) v i k → i { ^ ?? ( vec_get [i] v k ) { T x → x F → 0 } }

// Is the device blank: its first 64 KiB (or all of it) zeros?
@ fsm_device_blank i dev → b {
    : i secs ( blk_sector_count dev )
    ? <= secs 0 { ^ F } {}
    : i n ? < secs 128 secs 128
    : ( Vec u ) b ( vec_zeroed [u] * n 512 )
    ? ! ( blk_read dev b 0 0 n ) { ^ F } {}
    : ~ i k 0
    ~ < k * n 512 {
        ? != # i ( vec_at [u] b k ) 0 { ^ F } {}
        = k + k 1
    }
    ^ T
}

// What the device holds: fsm_kind_ext4, fsm_kind_fat, or 0.
@ fsm_device_kind i dev → i {
    : i secs ( blk_sector_count dev )
    ? < secs 4 { ^ 0 } {}
    : ( Vec u ) b ( vec_zeroed [u] 2048 )
    ? ! ( blk_read dev b 0 0 4 ) { ^ 0 } {}
    ? == | # i ( vec_at [u] b 1080 ) << # i ( vec_at [u] b 1081 ) 8 61267 { ^ ( fsm_kind_ext4 ) } {}
    ? && == # i ( vec_at [u] b 510 ) 85 == # i ( vec_at [u] b 511 ) 170 { ^ ( fsm_kind_fat ) } {}
    ^ 0
}

// Normalise a mount point: absolute, no `.`/`..` components, no
// repeated or trailing slashes. "" when it is not acceptable.
@ __fsm_norm s p → String {
    : String out ( string_new )
    : ( Slice u ) b ( slice_of_str p )
    : i n ( slice_len [u] b )
    ? | == n 0 != # i ( slice_at [u] b 0 ) 47 { ^ out } {}
    : ~ i k 0
    ~ < k n {
        ~ & < k n == # i ( slice_at [u] b k ) 47 { = k + k 1 }
        ? < k n {
            : ~ i e k
            ~ & < e n != # i ( slice_at [u] b e ) 47 { = e + e 1 }
            : b dot && == - e k 1 == # i ( slice_at [u] b k ) 46
            : b dotdot && == - e k 2 && == # i ( slice_at [u] b k ) 46 == # i ( slice_at [u] b + k 1 ) 46
            ? | dot dotdot { ( string_clear out ) ^ out } {}
            ( string_push_str out `/` )
            ( string_push_window out b k - e k )
            = k e
        } {}
    }
    ? == ( string_len out ) 0 { ( string_push_str out `/` ) } {}
    ^ out
}

// Mount block device `dev` at `path`. `kind` is fsm_kind_ext4 or
// fsm_kind_fat (0: whatever the device holds). A blank device is
// formatted with `kind` first when `format_blank` says so. The mount
// index (>= 0), or -errno with fsm_why set.
@ fsm_mount i dev s path i kind0 b rw b format_blank → i {
    ( __fsm_init )
    : String mp ( __fsm_norm path )
    ? == ( string_len mp ) 0 { ^ ( __fsm_fail `vfs.fstab: the mount point must be an absolute path without . or ..: ` path ( fs_einval ) ) } {}
    ? >= ( vec_len [String] g_fsm_path ) ( fsm_max_mounts ) { ^ ( __fsm_fail `vfs.fstab: too many mounts at ` path ( fs_emfile ) ) } {}
    : ~ i k 0
    ~ < k ( vec_len [String] g_fsm_path ) {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] g_fsm_path k ) ) ( string_data mp ) ) { ^ ( __fsm_fail `vfs.fstab: two volumes at ` path ( fs_ebusy ) ) } {}
        = k + k 1
    }
    ? ! ( blk_present dev ) { ^ ( __fsm_fail `vfs.fstab: no block device for the volume at ` path ( fs_enodev ) ) } {}
    ? | ( e4_dev_mounted dev ) && ( fat_mounted ) == . ( fat_vol ) dev dev { ^ ( __fsm_fail `vfs.fstab: one device mounted twice, at ` path ( fs_ebusy ) ) } {}
    : ~ i kind ( fsm_device_kind dev )
    ? && == kind 0 format_blank {
        ? ( fsm_device_blank dev ) {
            : i want ? == kind0 0 ( fsm_kind_ext4 ) kind0
            ? == want ( fsm_kind_ext4 ) {
                : i fr ( e4_format dev `` )
                ? < fr 0 { ^ ( __fsm_fail `vfs.fstab: formatting the blank volume failed for ` path fr ) } {}
            } {
                ? ! ( fat_format dev `NURLDISK` ) { ^ ( __fsm_fail `vfs.fstab: formatting the blank volume failed for ` path ( fs_eio ) ) } {}
            }
            = kind ( fsm_device_kind dev )
        } {}
    } {}
    ? == kind 0 { ^ ( __fsm_fail `vfs.fstab: the device holds no ext4 or FAT filesystem (and is not blank) for ` path ( fs_einval ) ) } {}
    ? && != kind0 0 != kind kind0 { ^ ( __fsm_fail `vfs.fstab: the device holds a different filesystem than the entry says for ` path ( fs_einval ) ) } {}
    : ~ i vol 0
    ? == kind ( fsm_kind_ext4 ) {
        = vol ( e4_mount dev rw )
        ? < vol 0 { ^ ( __fsm_fail ( e4_mount_why ) `` vol ) } {}
    } {
        // FAT is one global volume (stdlib/fs/fat.nu).
        ? ( fat_mounted ) { ^ ( __fsm_fail `vfs.fstab: only one FAT volume can be mounted, refusing ` path ( fs_ebusy ) ) } {}
        ? ! ( fat_mount dev rw ) { ^ ( __fsm_fail `vfs.fstab: the FAT volume would not mount at ` path ( fs_einval ) ) } {}
    }
    ( vec_push [String] g_fsm_path mp )
    ( vec_push [i] g_fsm_kind kind )
    ( vec_push [i] g_fsm_vol vol )
    ( vec_push [i] g_fsm_rw ? rw 1 0 )
    ( string_clear g_fsm_why )
    ^ - ( vec_len [String] g_fsm_path ) 1
}

@ fsm_set_time i epoch → v {
    ( __fsm_init )
    : ~ i k 0
    ~ < k ( vec_len [i] g_fsm_kind ) {
        ? == ( __fsm_vi g_fsm_kind k ) ( fsm_kind_ext4 ) { ( e4_set_time ( __fsm_vi g_fsm_vol k ) epoch ) } {}
        = k + k 1
    }
    ( fatfs_set_time epoch )
}

// ── vfs.fstab ───────────────────────────────────────────────────────

// Split `spec` into its entries and mount each. The number mounted, or
// -errno at the first entry refused (fsm_why says which and why).
@ fsm_fstab s spec → i {
    ( __fsm_init )
    : ( Slice u ) b ( slice_of_str spec )
    : i n ( slice_len [u] b )
    : ~ i k 0
    : ~ i mounted 0
    ~ < k n {
        // Separators: spaces, the list's brackets, stray quotes.
        ~ & < k n ( __fsm_sep # i ( slice_at [u] b k ) ) { = k + k 1 }
        ? < k n {
            : ~ i e k
            ~ & < e n ! ( __fsm_sep # i ( slice_at [u] b e ) ) { = e + e 1 }
            : String entry ( string_new )
            ( string_push_window entry b k - e k )
            : i rc ( fsm_fstab_entry ( string_data entry ) )
            ? < rc 0 { ^ rc } {}
            = mounted + mounted 1
            = k e
        } {}
    }
    ^ mounted
}

@ __fsm_sep i c → b { ^ | | == c 32 == c 9 | | == c 91 == c 93 == c 34 }

// One `dev:path:fstype[:flags[:opts[:ukopts]]]` entry.
@ fsm_fstab_entry s ent → i {
    : String es ( string_from ent )
    : ( Vec String ) f ( string_split es `:` )
    : i nf ( vec_len [String] f )
    ? < nf 3 { ^ ( __fsm_fail `vfs.fstab: an entry needs device:path:fstype: ` ent ( fs_einval ) ) } {}
    : String devs ( vec_at [String] f 0 )
    : String path ( vec_at [String] f 1 )
    : String fst ( vec_at [String] f 2 )
    // The device: bdN.
    : ( Slice u ) db ( string_bytes devs )
    : i dl ( slice_len [u] db )
    ? | < dl 3 | != # i ( slice_at [u] db 0 ) 98 != # i ( slice_at [u] db 1 ) 100 { ^ ( __fsm_fail `vfs.fstab: the device must be bdN: ` ent ( fs_einval ) ) } {}
    : ~ i dev 0
    : ~ i q 2
    ~ < q dl {
        : i c # i ( slice_at [u] db q )
        ? | < c 48 > c 57 { ^ ( __fsm_fail `vfs.fstab: the device must be bdN: ` ent ( fs_einval ) ) } {}
        = dev + * dev 10 - c 48
        ? > dev 1000 { ^ ( __fsm_fail `vfs.fstab: the device number is out of range: ` ent ( fs_einval ) ) } {}
        = q + q 1
    }
    : s ft ( string_data fst )
    : ~ i kind 0
    ? | | != 0 ( nurl_str_eq ft `ext4` ) != 0 ( nurl_str_eq ft `ext3` ) != 0 ( nurl_str_eq ft `ext2` ) { = kind ( fsm_kind_ext4 ) } {}
    ? | | != 0 ( nurl_str_eq ft `vfat` ) != 0 ( nurl_str_eq ft `fat` ) != 0 ( nurl_str_eq ft `msdos` ) { = kind ( fsm_kind_fat ) } {}
    ? == kind 0 { ^ ( __fsm_fail `vfs.fstab: no driver for this filesystem type (ext4 and vfat are known): ` ent ( fs_eopnotsupp ) ) } {}
    // Flags: a number (strtol, base 0); bit 0 is MS_RDONLY.
    : ~ b ro F
    ? > nf 3 {
        : String fl ( vec_at [String] f 3 )
        ? > ( string_len fl ) 0 {
            : i fv ( __fsm_strtol fl )
            ? < fv 0 { ^ ( __fsm_fail `vfs.fstab: the flags are not a number: ` ent ( fs_einval ) ) } {}
            = ro != 0 & fv 1
        } {}
    } {}
    ^ ( fsm_mount dev ( string_data path ) kind ! ro T )
}

// strtol(s, NULL, 0) for the non-negative numbers fstab flags are:
// decimal, 0x hex or 0 octal. -1 when it is not one.
@ __fsm_strtol String s → i {
    : ( Slice u ) b ( string_bytes s )
    : i n ( slice_len [u] b )
    : ~ i k 0
    : ~ i base 10
    ? && > n 1 == # i ( slice_at [u] b 0 ) 48 {
        ? | == # i ( slice_at [u] b 1 ) 120 == # i ( slice_at [u] b 1 ) 88 { = base 16 = k 2 } { = base 8 = k 1 }
    } {}
    ? >= k n { ^ ? == base 8 0 - 0 1 } {}
    : ~ i v 0
    ~ < k n {
        : i c # i ( slice_at [u] b k )
        : ~ i d - 0 1
        ? && >= c 48 <= c 57 { = d - c 48 } {}
        ? && >= c 97 <= c 102 { = d - c 87 } {}
        ? && >= c 65 <= c 70 { = d - c 55 } {}
        ? | < d 0 >= d base { ^ - 0 1 } {}
        = v + * v base d
        ? > v 4294967295 { ^ - 0 1 } {}
        = k + k 1
    }
    ^ v
}

// ── finding the volume a path is on ─────────────────────────────────

// The mount holding `path` (longest mount point that is `path` or one of
// its ancestors), or -1. Its path inside the volume goes into `rel`.
@ fsm_resolve s path String rel → i {
    // A path spelled with repeated slashes picks its mount by its
    // canonical form, the way the guest's own resolver spells it.
    ? ( __fsm_has_double_slash path ) {
        : String c ( __fsm_norm path )
        ? > ( string_len c ) 0 { ^ ( __fsm_resolve_canon ( string_data c ) rel ) } {}
    } {}
    ^ ( __fsm_resolve_canon path rel )
}

@ __fsm_has_double_slash s path → b {
    : ( Slice u ) b ( slice_of_str path )
    : i n ( slice_len [u] b )
    : ~ i k 1
    ~ < k n {
        ? && == # i ( slice_at [u] b k ) 47 == # i ( slice_at [u] b - k 1 ) 47 { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ __fsm_resolve_canon s path String rel → i {
    ( __fsm_init )
    ( string_clear rel )
    : ( Slice u ) pb ( slice_of_str path )
    : i pn ( slice_len [u] pb )
    : ~ i best - 0 1
    : ~ i blen - 0 1
    : ~ i k 0
    ~ < k ( vec_len [String] g_fsm_path ) {
        : ( Slice u ) mb ( string_bytes ( vec_at [String] g_fsm_path k ) )
        : i mn ( slice_len [u] mb )
        : ~ b hit F
        ? && == mn 1 == # i ( slice_at [u] mb 0 ) 47 {
            = hit T
        } {
            ? && >= pn mn ( slice_bytes_eq ( slice_window [u] pb 0 mn ) mb ) {
                = hit | == pn mn == # i ( slice_at [u] pb mn ) 47
            } {}
        }
        ? && hit > mn blen { = best k = blen mn } {}
        = k + k 1
    }
    ? < best 0 { ^ best } {}
    ? == blen 1 {
        ( string_push_window rel pb 0 pn )
    } {
        ? == pn blen { ( string_push_str rel `/` ) } { ( string_push_window rel pb blen - pn blen ) }
    }
    ? == ( string_len rel ) 0 { ( string_push_str rel `/` ) } {}
    ^ best
}

// Does a volume own `path` over the image's archive? True under any
// mount point but `/`.
@ fsm_owns s path → b {
    : String rel ( string_new )
    : i m ( fsm_resolve path rel )
    ? < m 0 { ^ F } {}
    ^ != ( string_len ( vec_at [String] g_fsm_path m ) ) 1
}

// Is `path` a strict ancestor of some mount point (a synthetic
// directory)?
@ fsm_is_mount_parent s path → b {
    ? ( __fsm_has_double_slash path ) {
        : String c ( __fsm_norm path )
        ? > ( string_len c ) 0 { ^ ( __fsm_is_mount_parent_canon ( string_data c ) ) } {}
    } {}
    ^ ( __fsm_is_mount_parent_canon path )
}

@ __fsm_is_mount_parent_canon s path → b {
    ( __fsm_init )
    : ( Slice u ) pb ( slice_of_str path )
    : ~ i pn ( slice_len [u] pb )
    ? && > pn 1 == # i ( slice_at [u] pb - pn 1 ) 47 { = pn - pn 1 } {}
    : ~ i k 0
    ~ < k ( vec_len [String] g_fsm_path ) {
        : ( Slice u ) mb ( string_bytes ( vec_at [String] g_fsm_path k ) )
        : i mn ( slice_len [u] mb )
        ? && == pn 1 == # i ( slice_at [u] pb 0 ) 47 {
            ? > mn 1 { ^ T } {}
        } {
            ? && > mn pn ( slice_bytes_eq ( slice_window [u] mb 0 pn ) ( slice_window [u] pb 0 pn ) ) {
                ? == # i ( slice_at [u] mb pn ) 47 { ^ T } {}
            } {}
        }
        = k + k 1
    }
    ^ F
}

// ── handles ─────────────────────────────────────────────────────────
//
// Per handle: (kind, mount, the volume's own handle). kind 0 = free,
// 1 = FAT, 2 = ext4, 3 = a synthetic directory (its path in
// g_fsm_dirpath, its cursor in the third word).

@ __fsm_hk i h → i { ^ ( __fsm_vi g_fsm_h * h 3 ) }

@ __fsm_hm i h → i { ^ ( __fsm_vi g_fsm_h + * h 3 1 ) }

@ __fsm_hf i h → i { ^ ( __fsm_vi g_fsm_h + * h 3 2 ) }

@ __fsm_hset i h i k i m i f → v {
    ? == ( __fsm_vi g_fsm_h * h 3 ) 0 {
        : b _p ( vec_set [i] g_fsm_pendk h 0 )
        : b _q ( vec_set [i] g_fsm_mc h 0 )
        : b _r ( vec_set [i] g_fsm_mseen h 0 )
    } {}
    : b _a ( vec_set [i] g_fsm_h * h 3 k )
    : b _b ( vec_set [i] g_fsm_h + * h 3 1 m )
    : b _c ( vec_set [i] g_fsm_h + * h 3 2 f )
}

@ __fsm_hok i h → b {
    ( __fsm_init )
    ? | < h 0 >= h ( fsm_max_open ) { ^ F } {}
    ^ != ( __fsm_hk h ) 0
}

@ __fsm_hnew i k i m i f → i {
    : ~ i h 0
    ~ < h ( fsm_max_open ) {
        ? == ( __fsm_hk h ) 0 { ( __fsm_hset h k m f ) ^ h } {}
        = h + h 1
    }
    ^ - 0 1
}

@ __fsm_is_fat i m → b { ^ == ( __fsm_vi g_fsm_kind m ) ( fsm_kind_fat ) }

@ __fsm_vol i m → i { ^ ( __fsm_vi g_fsm_vol m ) }

// ── the calls ───────────────────────────────────────────────────────

@ fsm_open s path i flags → i {
    ( __fsm_init )
    // A handle of ours first: refusing for want of one after the volume
    // created or truncated the file would leave the change behind.
    : ~ i hfree 0
    ~ & < hfree ( fsm_max_open ) != ( __fsm_hk hfree ) 0 { = hfree + hfree 1 }
    ? >= hfree ( fsm_max_open ) { ^ ( fs_emfile ) } {}
    : String rel ( string_new )
    : i m ( fsm_resolve path rel )
    ? < m 0 {
        ? && != 0 & flags 65536 ( fsm_is_mount_parent path ) { ^ ( fsm_opendir path ) } {}
        ^ ( fs_enoent )
    } {}
    // A mount point's ancestor is a directory, whatever the volume holds
    // under its name: it opens as one, and is never written as a file.
    ? ( fsm_is_mount_parent path ) {
        ? != 0 & flags 579 { ^ ( fs_eisdir ) } {}  // O_WRONLY|O_RDWR|O_CREAT|O_TRUNC
        ^ ( fsm_opendir path )
    } {}
    : ~ i fh 0
    ? ( __fsm_is_fat m ) {
        = fh ( fatfs_open ( string_data rel ) & flags ^^ 65536 4294967295 )
        // fatfs_open has no O_DIRECTORY of its own: ask the handle.
        ? && >= fh 0 != 0 & flags 65536 {
            ? ! ( fatfs_is_dir_handle fh ) { : i _cd ( fatfs_close fh ) ^ ( fs_enotdir ) } {}
        } {}
    } {
        = fh ( e4fs_open ( __fsm_vol m ) ( string_data rel ) flags )
    }
    ? < fh 0 { ^ fh } {}
    : i h ( __fsm_hnew ? ( __fsm_is_fat m ) 1 2 m fh )
    ? < h 0 {
        ? ( __fsm_is_fat m ) { : i _c ( fatfs_close fh ) } { : i _d ( e4fs_close fh ) }
        ^ ( fs_emfile )
    } {}
    // A directory may be listed through this handle: its listing ends
    // with the mount points below `path`.
    ( __fsm_set_dirpath h path )
    ^ h
}

// The path is kept canonical (no repeated or trailing slashes), so the
// mount points below it are found however the caller spelled it.
@ __fsm_set_dirpath i h s path → v {
    : String dp ( vec_at [String] g_fsm_dirpath h )
    ( string_clear dp )
    : String c ( __fsm_norm path )
    ? > ( string_len c ) 0 { ( string_push_str dp ( string_data c ) ) } { ( string_push_str dp path ) }
}

@ __fsm_synthetic_dir s path → i {
    : i h ( __fsm_hnew 3 - 0 1 0 )
    ? < h 0 { ^ ( fs_emfile ) } {}
    ( __fsm_set_dirpath h path )
    ^ h
}

@ fsm_opendir s path → i {
    : String rel ( string_new )
    : i m ( fsm_resolve path rel )
    ? < m 0 {
        ? ! ( fsm_is_mount_parent path ) { ^ ( fs_enoent ) } {}
        ^ ( __fsm_synthetic_dir path )
    } {}
    ? ( fsm_is_mount_parent path ) {
        : i bd ( __fsm_backing_dir path )
        ? < bd 0 { ^ bd } {}
        ? == bd 0 { ^ ( __fsm_synthetic_dir path ) } {}
    } {}
    ? ( __fsm_is_fat m ) {
        : i fh ( fatfs_open ( string_data rel ) 0 )
        ? < fh 0 { ^ fh } {}
        ? ! ( fatfs_is_dir_handle fh ) { : i _c ( fatfs_close fh ) ^ ( fs_enotdir ) } {}
        : i h1 ( __fsm_hnew 1 m fh )
        ? < h1 0 { : i _c2 ( fatfs_close fh ) ^ ( fs_emfile ) } {}
        ( __fsm_set_dirpath h1 path )
        ^ h1
    } {}
    : i eh ( e4fs_open ( __fsm_vol m ) ( string_data rel ) ( e4fs_o_directory ) )

    ? < eh 0 { ^ eh } {}
    : i h2 ( __fsm_hnew 2 m eh )
    ? < h2 0 { : i _c3 ( e4fs_close eh ) ^ ( fs_emfile ) } {}
    ( __fsm_set_dirpath h2 path )
    ^ h2
}

@ fsm_close i h → i {
    ? ! ( __fsm_hok h ) { ^ ( fs_ebadf ) } {}
    : i k ( __fsm_hk h )
    : i f ( __fsm_hf h )
    ( __fsm_hset h 0 0 0 )
    ? == k 1 { ^ ( fatfs_close f ) } {}
    ? == k 2 { ^ ( e4fs_close f ) } {}
    ^ 0
}

@ fsm_read_raw i h * u buf i n → i {
    ? ! ( __fsm_hok h ) { ^ ( fs_ebadf ) } {}
    : i k ( __fsm_hk h )
    ? == k 1 { ^ ( fatfs_read_raw ( __fsm_hf h ) buf n ) } {}
    ? == k 2 { ^ ( e4fs_read_raw ( __fsm_hf h ) buf n ) } {}
    ^ ( fs_eisdir )
}

@ fsm_write_raw i h * u buf i n → i {
    ? ! ( __fsm_hok h ) { ^ ( fs_ebadf ) } {}
    : i k ( __fsm_hk h )
    ? == k 1 { ^ ( fatfs_write_raw ( __fsm_hf h ) buf n ) } {}
    ? == k 2 { ^ ( e4fs_write_raw ( __fsm_hf h ) buf n ) } {}
    ^ ( fs_eisdir )
}

@ fsm_seek i h i off i whence → i {
    ? ! ( __fsm_hok h ) { ^ ( fs_ebadf ) } {}
    : i k ( __fsm_hk h )
    ? == k 1 { ^ ( fatfs_seek ( __fsm_hf h ) off whence ) } {}
    ? == k 2 { ^ ( e4fs_seek ( __fsm_hf h ) off whence ) } {}
    ^ ( fs_eisdir )
}

@ fsm_size i h → i {
    ? ! ( __fsm_hok h ) { ^ ( fs_ebadf ) } {}
    : i k ( __fsm_hk h )
    ? == k 1 { ^ ( fatfs_size ( __fsm_hf h ) ) } {}
    ? == k 2 { ^ ( e4fs_size ( __fsm_hf h ) ) } {}
    ^ 0
}

@ fsm_fsync i h → i {
    ? ! ( __fsm_hok h ) { ^ ( fs_ebadf ) } {}
    : i k ( __fsm_hk h )
    ? == k 1 { ^ ( fatfs_fsync ( __fsm_hf h ) ) } {}
    ? == k 2 { ^ ( e4fs_fsync ( __fsm_hf h ) ) } {}
    ^ 0
}

@ fsm_ftruncate i h i len → i {
    ? ! ( __fsm_hok h ) { ^ ( fs_ebadf ) } {}
    : i k ( __fsm_hk h )
    ? == k 1 { ^ ( fatfs_ftruncate ( __fsm_hf h ) len ) } {}
    ? == k 2 { ^ ( e4fs_ftruncate ( __fsm_hf h ) len ) } {}
    ^ ( fs_eisdir )
}

// Everything on every volume to the medium.
@ fsm_sync → i {
    ( __fsm_init )
    : ~ i rc 0
    : ~ i k 0
    ~ < k ( vec_len [i] g_fsm_kind ) {
        : ~ i r 0
        ? ( __fsm_is_fat k ) { = r ( fatfs_sync ) } { = r ( e4fs_sync ( __fsm_vol k ) ) }
        ? < r 0 { = rc r } {}
        = k + k 1
    }
    ^ rc
}

// Unmount everything (ext4 volumes are left clean: no recovery flag).
@ fsm_unmount_all → i {
    ( __fsm_init )
    : ~ i rc 0
    // Open FAT files are closed while their volume still exists: the FAT
    // file table outlives the mount, and a handle this table forgets
    // could never be closed again.
    : ~ i h 0
    ~ < h ( fsm_max_open ) {
        ? == ( __fsm_hk h ) 1 { : i _c ( fatfs_close ( __fsm_hf h ) ) } {}
        = h + h 1
    }
    : ~ i k 0
    ~ < k ( vec_len [i] g_fsm_kind ) {
        ? ( __fsm_is_fat k ) {
            ( fat_unmount )
        } {
            ( e4fs_forget_vol ( __fsm_vol k ) )
            : i r ( e4_unmount ( __fsm_vol k ) )
            ? < r 0 { = rc r } {}
        }
        = k + k 1
    }
    ( vec_clear [String] g_fsm_path )
    ( vec_clear [i] g_fsm_kind )
    ( vec_clear [i] g_fsm_vol )
    ( vec_clear [i] g_fsm_rw )
    = k 0
    ~ < k ( fsm_max_open ) { ( __fsm_hset k 0 0 0 ) = k + k 1 }
    ^ rc
}

// ── stat ────────────────────────────────────────────────────────────
//
// fsm_stat looks a path up once and keeps the answer; fsm_stat_field
// reads it — so the C caller asks for several fields without a lookup
// each. Kinds: 0 none, 1 file, 2 directory, 3 symlink.

: ~ ( Vec i ) g_fsm_st 0
: ~ b g_fsm_st_made F

@ fsm_st_kind → i { ^ 0 }

@ fsm_st_size → i { ^ 1 }

@ fsm_st_mtime → i { ^ 2 }

@ fsm_st_mtime_ns → i { ^ 3 }

@ fsm_st_mode → i { ^ 4 }

@ fsm_st_ino → i { ^ 5 }

@ fsm_st_nlink → i { ^ 6 }

// The device a stat's answer is on: the mount's index + 2 (the image's
// archive is device 1), so two volumes' roots — the same inode number,
// 2 — are told apart.
@ fsm_st_dev → i { ^ 7 }

// The change time (seconds): a utime sets the modification time back
// without touching it.
@ fsm_st_ctime → i { ^ 8 }

@ __fsm_st_set i k i x → v {
    ? ! g_fsm_st_made { = g_fsm_st ( vec_zeroed [i] 9 ) = g_fsm_st_made T } {}
    : b _s ( vec_set [i] g_fsm_st k x )
}

@ fsm_stat_field i k → i {
    ? ! g_fsm_st_made { ^ 0 } {}
    ^ ( __fsm_vi g_fsm_st k )
}

@ __fsm_st_e4 E4Stat st → i {
    : i fmt & . st mode ( e4_s_ifmt )
    : i kind ? == fmt ( e4_s_ifdir ) 2 ? == fmt ( e4_s_iflnk ) 3 1
    ( __fsm_st_set 0 kind )
    ( __fsm_st_set 1 . st size )
    ( __fsm_st_set 2 . st mtime )
    ( __fsm_st_set 3 . st mtime_ns )
    ( __fsm_st_set 4 . st mode )
    ( __fsm_st_set 5 . st ino )
    ( __fsm_st_set 6 . st nlink )
    ( __fsm_st_set 8 . st ctime )
    ^ kind
}

@ __fsm_st_clear → v {
    ? ! g_fsm_st_made { = g_fsm_st ( vec_zeroed [i] 9 ) = g_fsm_st_made T ^ } {}
    : ~ i k 0
    ~ < k 9 { : b _s ( vec_set [i] g_fsm_st k 0 ) = k + k 1 }
}

// Stat `path` (following symlinks); its kind, 0 when absent, or -errno.
@ __fsm_st_synthetic → i {
    // Nothing of a hidden backing entry (its inode, size, times) is kept:
    // a synthetic directory has no identity of its own (inode 0).
    ( __fsm_st_clear )
    ( __fsm_st_set 0 2 )
    ( __fsm_st_set 4 16877 )
    ( __fsm_st_set 6 2 )
    ^ 2
}

@ fsm_stat s path → i { ^ ( __fsm_stat path T ) }

// The same, but a symlink in the last place answers for itself.
@ fsm_lstat s path → i { ^ ( __fsm_stat path F ) }

@ __fsm_stat s path b follow → i {
    // A mount point's ancestor is a directory: the volume's own directory
    // when it has one under that name, a synthetic one otherwise.
    ? ( fsm_is_mount_parent path ) {
        : i bd ( __fsm_backing_dir path )
        ? < bd 0 { ^ bd } {}
        ? == bd 0 { ^ ( __fsm_st_synthetic ) } {}
    } {}
    ( __fsm_st_clear )
    : String rel ( string_new )
    : i m ( fsm_resolve path rel )
    ? < m 0 {
        ? ( fsm_is_mount_parent path ) { ^ ( __fsm_st_synthetic ) } {}
        ^ 0
    } {}
    ? ( __fsm_is_fat m ) {
        : s rp ( string_data rel )
        ? ! ( fatfs_exists rp ) { ^ 0 } {}
        : b d ( fatfs_is_dir rp )
        ( __fsm_st_set 0 ? d 2 1 )
        ( __fsm_st_set 1 ? d 0 ( fatfs_stat_size rp ) )
        ( __fsm_st_set 5 ( fatfs_stat_id rp ) )
        ( __fsm_st_set 4 ? d 16749 33060 )  // 040555 / 0100444: FAT has no permissions
        ( __fsm_st_set 6 1 )
        ( __fsm_st_set 7 + m 2 )
        ^ ? d 2 1
    } {}
    : E4Stat st ( e4fs_stat ( __fsm_vol m ) ( string_data rel ) follow )
    ? == . st err ( fs_enoent ) {
        // A mount point's ancestor the volume above it lacks (a volume at
        // `/` without `srv`, another at `/srv/data`) is still there.
        ? ( fsm_is_mount_parent path ) { ^ ( __fsm_st_synthetic ) } {}
        ^ 0
    } {}
    ? < . st err 0 { ^ . st err } {}
    ( __fsm_st_set 7 + m 2 )
    ^ ( __fsm_st_e4 st )
}

@ fsm_fstat i h → i {
    ( __fsm_st_clear )
    ? ! ( __fsm_hok h ) { ^ ( fs_ebadf ) } {}
    : i k ( __fsm_hk h )
    ? == k 3 { ( __fsm_st_set 0 2 ) ( __fsm_st_set 4 16877 ) ( __fsm_st_set 6 2 ) ^ 2 } {}
    ? == k 1 {
        : b d ( fatfs_is_dir_handle ( __fsm_hf h ) )
        ( __fsm_st_set 0 ? d 2 1 )
        ( __fsm_st_set 1 ? d 0 ( fatfs_size ( __fsm_hf h ) ) )
        ( __fsm_st_set 5 ( fatfs_handle_id ( __fsm_hf h ) ) )
        ( __fsm_st_set 4 ? d 16749 33060 )
        ( __fsm_st_set 6 1 )
        ( __fsm_st_set 7 + ( __fsm_hm h ) 2 )
        ^ ? d 2 1
    } {}
    : E4Stat st ( e4fs_fstat ( __fsm_hf h ) )
    ? < . st err 0 { ^ . st err } {}
    ( __fsm_st_set 7 + ( __fsm_hm h ) 2 )
    ^ ( __fsm_st_e4 st )
}

// May `path` be written: its volume mounted read-write (a FAT volume,
// as fat_writable says)? Synthetic directories are not writable.
@ fsm_writable s path → b {
    : String rel ( string_new )
    : i m ( fsm_resolve path rel )
    ? < m 0 { ^ F } {}
    ? && ( fsm_is_mount_parent path ) != ( __fsm_backing_dir path ) 1 { ^ F } {}
    ? ( __fsm_is_fat m ) { ^ ( fat_writable ) } {}
    ^ ( e4_writable ( __fsm_vol m ) )
}

// ── names ───────────────────────────────────────────────────────────

@ __fsm_rel_call s path String rel → i {
    : i m ( fsm_resolve path rel )
    ? < m 0 { ^ ? ( fsm_is_mount_parent path ) ( fs_erofs ) ( fs_enoent ) } {}
    ^ m
}

// Is the mount point's ancestor `path` a real directory of the volume
// above it — not a synthetic one standing over a missing name, a file or
// a symlink? Asked of the volume itself, the last name not followed (a
// symlink there is hidden like a file, its target never opened).
// 1 when it is, 0 when it is not (missing, a file, a symlink), or the
// volume's error (EIO, ECORRUPT…) — which is not taken for "missing".
@ __fsm_backing_dir s path → i {
    : String rel ( string_new )
    : i m ( fsm_resolve path rel )
    ? < m 0 { ^ 0 } {}
    ? ( __fsm_is_fat m ) { ^ ? ( fatfs_is_dir ( string_data rel ) ) 1 0 } {}
    : E4Stat st ( e4fs_stat ( __fsm_vol m ) ( string_data rel ) F )
    ? | == . st err ( fs_enoent ) == . st err ( fs_enotdir ) { ^ 0 } {}
    ? < . st err 0 { ^ . st err } {}
    ^ ? == & . st mode ( e4_s_ifmt ) ( e4_s_ifdir ) 1 0
}

// A file operation on a mount point's ancestor: it is a directory (EISDIR)
// — the volume's own file hidden under its name is not touched.
@ __fsm_file_op_guard s path → i {
    ? ( fsm_is_mount_parent path ) { ^ ( fs_eisdir ) } {}
    ^ 0
}

@ fsm_unlink s path → i {
    : i g ( __fsm_file_op_guard path )
    ? < g 0 { ^ g } {}
    : String rel ( string_new )
    : i m ( __fsm_rel_call path rel )
    ? < m 0 { ^ m } {}
    ? ( __fsm_is_fat m ) { ^ ( fatfs_unlink ( string_data rel ) ) } {}
    ^ ( e4fs_unlink ( __fsm_vol m ) ( string_data rel ) )
}

@ fsm_mkdir s path → i {
    : String rel ( string_new )
    : i m ( __fsm_rel_call path rel )
    ? < m 0 { ^ m } {}
    ? ( __fsm_is_fat m ) { ^ ( fatfs_mkdir ( string_data rel ) ) } {}
    ^ ( e4fs_mkdir ( __fsm_vol m ) ( string_data rel ) )
}

@ fsm_rmdir s path → i {
    : String rel ( string_new )
    : i m ( __fsm_rel_call path rel )
    ? < m 0 { ^ m } {}
    // A mount point is not removed through the volume it holds; a
    // directory with a mount point below it is not empty, whatever its
    // volume holds.
    ? != 0 ( nurl_str_eq ( string_data rel ) `/` ) { ^ ( fs_ebusy ) } {}
    ? ( fsm_is_mount_parent path ) { ^ ( fs_enotempty ) } {}
    ? ( __fsm_is_fat m ) { ^ ( fatfs_rmdir ( string_data rel ) ) } {}
    ^ ( e4fs_rmdir ( __fsm_vol m ) ( string_data rel ) )
}

@ fsm_truncate s path i len → i {
    : i g ( __fsm_file_op_guard path )
    ? < g 0 { ^ g } {}
    : String rel ( string_new )
    : i m ( __fsm_rel_call path rel )
    ? < m 0 { ^ m } {}
    ? ( __fsm_is_fat m ) { ^ ( fatfs_truncate ( string_data rel ) len ) } {}
    ^ ( e4fs_truncate ( __fsm_vol m ) ( string_data rel ) len )
}

// Set the modification time (and the change time, to the volume's
// clock). ext4 only: FAT keeps local times this layer does not write.
@ fsm_utime s path i mtime i mtime_ns → i {
    // A synthetic directory keeps no times: only a real one is changed.
    ? ( fsm_is_mount_parent path ) {
        : i bd ( __fsm_backing_dir path )
        ? < bd 0 { ^ bd } {}
        ? == bd 0 { ^ ( fs_erofs ) } {}
    } {}
    : String rel ( string_new )
    : i m ( __fsm_rel_call path rel )
    ? < m 0 { ^ m } {}
    ? ( __fsm_is_fat m ) { ^ ( fs_eopnotsupp ) } {}
    ^ ( e4fs_utime ( __fsm_vol m ) ( string_data rel ) mtime mtime_ns )
}

// A rename stays inside one volume (EXDEV otherwise, as on Linux).
@ fsm_rename s a s b → i {
    : String ra ( string_new )
    : String rb ( string_new )
    : i ma ( __fsm_rel_call a ra )
    ? < ma 0 { ^ ma } {}
    : i mb ( __fsm_rel_call b rb )
    ? < mb 0 { ^ mb } {}
    ? != ma mb { ^ ( fs_exdev ) } {}
    // A directory with mount points below it neither moves (they would
    // be left behind) nor is replaced (it is not empty). The source is
    // classified as itself (a symlink is not followed); a rename of an
    // object onto itself stays the no-op it is.
    : b pa ( fsm_is_mount_parent a )
    : b pb ( fsm_is_mount_parent b )
    ? | pa pb {
        : i sa ( fsm_lstat a )
        ? < sa 0 { ^ sa } {}
        ? == sa 0 { ^ ( fs_enoent ) } {}
        : i ka ( fsm_stat_field ( fsm_st_kind ) )
        : i da ( fsm_stat_field ( fsm_st_dev ) )
        : i ia ( fsm_stat_field ( fsm_st_ino ) )
        : String na ( __fsm_norm a )
        : String nb ( __fsm_norm b )
        ? != 0 ( nurl_str_eq ( string_data na ) ( string_data nb ) ) { ^ 0 } {}
        : i sb ( fsm_lstat b )
        ? < sb 0 { ^ sb } {}
        ? && > sb 0 && != ia 0 && == ia ( fsm_stat_field ( fsm_st_ino ) ) == da ( fsm_stat_field ( fsm_st_dev ) ) { ^ 0 } {}
        ? pa { ^ ( fs_ebusy ) } {}
        ^ ? == ka 2 ( fs_enotempty ) ( fs_eisdir )
    } {}
    ? ( __fsm_is_fat ma ) { ^ ( fatfs_rename ( string_data ra ) ( string_data rb ) ) } {}
    ^ ( e4fs_rename ( __fsm_vol ma ) ( string_data ra ) ( string_data rb ) )
}

// ── listing ─────────────────────────────────────────────────────────

: ~ i g_fsm_last_dir 0

// The next name of directory handle `h` into `out` (without `.`/`..`):
// 1, 0 at the end, or -errno. fsm_dirent_is_dir says whether it named a
// directory.
// Give the entry fsm_readdir just returned back to handle `h`: the next
// fsm_readdir returns it again. For a caller whose buffer had no room
// for it — skipping it would lose a name from the listing.
@ fsm_unread i h String name b is_dir → v {
    ? ! ( __fsm_hok h ) { ^ } {}
    : String pd ( vec_at [String] g_fsm_pend h )
    ( string_clear pd )
    ( string_push_str pd ( string_data name ) )
    : b _k ( vec_set [i] g_fsm_pendk h ? is_dir 2 1 )
}

@ fsm_readdir i h String out → i {
    ( string_clear out )
    ? ! ( __fsm_hok h ) { ^ ( fs_ebadf ) } {}
    : i pk ( __fsm_vi g_fsm_pendk h )
    ? != pk 0 {
        ( string_push_str out ( string_data ( vec_at [String] g_fsm_pend h ) ) )
        : b _k ( vec_set [i] g_fsm_pendk h 0 )
        = g_fsm_last_dir ? == pk 2 1 0
        ^ 1
    } {}
    : i k ( __fsm_hk h )
    ? == k 1 {
        // A FAT FILE handle has no entries — and no mount points below it.
        ? ! ( fatfs_is_dir_handle ( __fsm_hf h ) ) { ^ ( fs_enotdir ) } {}
        ~ T {
            : i attr ( fatfs_readdir_attr ( __fsm_hf h ) out )
            ? < attr 0 { ^ ( __fsm_more_mounts h out ) } {}
            : s nm ( string_data out )
            ? && == 0 ( nurl_str_eq nm `.` ) == 0 ( nurl_str_eq nm `..` ) {
                = g_fsm_last_dir ? != 0 & attr ( fat_attr_dir ) 1 0
                ( __fsm_note_entry h nm )
                ^ 1
            } {}
        }
    } {}
    ? == k 2 {
        : i t ( e4fs_readdir ( __fsm_hf h ) out T )
        ? < t 0 { ^ t } {}
        ? == t 0 { ^ ( __fsm_more_mounts h out ) } {}
        = g_fsm_last_dir ? == t 2 1 0
        ( __fsm_note_entry h ( string_data out ) )
        ^ 1
    } {}
    // A synthetic directory: the next component of each mount point
    // below it, each once.
    : String dp ( vec_at [String] g_fsm_dirpath h )
    : i idx ( __fsm_next_child ( string_data dp ) ( __fsm_hf h ) out )
    ? < idx 0 { ( __fsm_hset h 3 - 0 1 ( vec_len [String] g_fsm_path ) ) ^ 0 } {}
    ( __fsm_hset h 3 - 0 1 + idx 1 )
    = g_fsm_last_dir 1
    ^ 1
}

// An entry of a real directory that names a mount point (or a directory
// leading to one) below it is that mount's directory, whatever the volume
// holds under the name: it is reported as a directory, and the mounts
// that give the name are recorded as listed, so the mount scan at the end
// does not give it a second time. Decided by what THIS handle returned,
// not by a fresh lookup of its path, which a rename may have changed.
@ __fsm_note_entry i h s nm → v {
    : i nm_mounts ( vec_len [String] g_fsm_path )
    ? <= nm_mounts 1 { ^ } {}
    : String dp ( vec_at [String] g_fsm_dirpath h )
    : ~ i j 0
    : String c ( string_new )
    ~ < j nm_mounts {
        ( string_clear c )
        ? ( __fsm_child ( string_data dp ) ( vec_at [String] g_fsm_path j ) c ) {
            ? != 0 ( nurl_str_eq ( string_data c ) nm ) {
                : b _s ( vec_set [i] g_fsm_mseen h | ( __fsm_vi g_fsm_mseen h ) << 1 j )
                = g_fsm_last_dir 1
            } {}
        } {}
        = j + j 1
    }
}

// A real directory's own entries are done: the mount points right below
// it follow, those its entries did not already give.
@ __fsm_more_mounts i h String out → i {
    ( string_clear out )
    : String dp ( vec_at [String] g_fsm_dirpath h )
    : ~ i from ( __fsm_vi g_fsm_mc h )
    ~ T {
        : i idx ( __fsm_next_child ( string_data dp ) from out )
        ? < idx 0 {
            : b _e ( vec_set [i] g_fsm_mc h ( vec_len [String] g_fsm_path ) )
            ^ 0
        } {}
        = from + idx 1
        : b _c ( vec_set [i] g_fsm_mc h from )
        ? == 0 & ( __fsm_vi g_fsm_mseen h ) << 1 idx {
            = g_fsm_last_dir 1
            ^ 1
        } {}
    }
    ^ 0
}

// The name of the next mount point right below directory `dp`, from
// mount `from` on, skipping names an earlier mount point already gave:
// its index, the name in `out`; -1 when there is none.
@ __fsm_next_child s dp i from String out → i {
    : ~ i cur from
    ~ < cur ( vec_len [String] g_fsm_path ) {
        ( string_clear out )
        ? ( __fsm_child dp ( vec_at [String] g_fsm_path cur ) out ) {
            : ~ b dup F
            : ~ i j 0
            ~ < j cur {
                : String n2 ( string_new )
                ? ( __fsm_child dp ( vec_at [String] g_fsm_path j ) n2 ) {
                    ? != 0 ( nurl_str_eq ( string_data n2 ) ( string_data out ) ) { = dup T } {}
                } {}
                = j + j 1
            }
            ? ! dup { ^ cur } {}
        } {}
        = cur + cur 1
    }
    ( string_clear out )
    ^ - 0 1
}

// The component of mount point `mp` right below directory `dir`, if
// `mp` is below it.
@ __fsm_child s dir String mp String out → b {
    ( string_clear out )
    : ( Slice u ) db ( slice_of_str dir )
    : ~ i dn ( slice_len [u] db )
    ? && > dn 1 == # i ( slice_at [u] db - dn 1 ) 47 { = dn - dn 1 } {}
    : ( Slice u ) mb ( string_bytes mp )
    : i mn ( slice_len [u] mb )
    : ~ i start 0
    ? && == dn 1 == # i ( slice_at [u] db 0 ) 47 {
        ? <= mn 1 { ^ F } {}
        = start 1
    } {
        ? <= mn dn { ^ F } {}
        ? ! ( slice_bytes_eq ( slice_window [u] mb 0 dn ) ( slice_window [u] db 0 dn ) ) { ^ F } {}
        ? != # i ( slice_at [u] mb dn ) 47 { ^ F } {}
        = start + dn 1
    }
    : ~ i e start
    ~ & < e mn != # i ( slice_at [u] mb e ) 47 { = e + e 1 }
    ? == e start { ^ F } {}
    ( string_push_window out mb start - e start )
    ^ T
}

@ fsm_dirent_is_dir → b { ^ != g_fsm_last_dir 0 }
