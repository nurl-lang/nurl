// stdlib/std/fs.nu — non-fatal filesystem API
//
// Wraps the bare `nurl_file_*` runtime calls in the `! T IoErr` discipline
// shared by the rest of the stdlib. Errors are classified via the runtime
// helper `nurl_errno_kind`, which maps the libc errno of the most recent
// failing call to one of the `IoErr` variants.
//
// The handle-based runtime calls (`nurl_file_open`, `nurl_file_write`,
// `nurl_file_close`) are still available raw; this module only adds the
// safe one-shot variants used by application code.
//
//   ( read_file path )           → ! String IoErr   owned String, actual byte length
//   ( write_file path content )  → ! v IoErr        truncates / creates
//   ( write_file_private path content ) → ! v IoErr  replaces `path` atomically
//                                                    with an owner-only (0600) file —
//                                                    for secrets (tokens, keys)
//   ( append_file path content ) → ! v IoErr        opens "a"; creates if missing
//   ( file_exists path )         → b
//   ( file_size path )           → ! i IoErr        bytes; NotFound if stat fails
//   ( file_delete path )         → ! v IoErr        succeeds even when missing
//                                                    (matches Rust's `remove_file`?
//                                                    no — `remove` returns 0 only when
//                                                    the entry was actually unlinked,
//                                                    so we surface ENOENT as NotFound)
//   ( set_permissions path mode ) → ! v IoErr       chmod(2); mode is the octal
//                                                    value as a plain integer
//                                                    (0o600 = 384)
//   ( dir_create path )          → ! v IoErr        mkdir 0755; AlreadyExists if exists
//   ( dir_create_all path )      → ! v IoErr        mkdir -p: every missing parent;
//                                                    an existing directory is not an error
//   ( dir_remove_all path )      → ! v IoErr        recursive rm -rf of a directory tree
//                                                    (also unlinks a plain file / symlink)
//
// Streaming reads — for inputs too large to slurp with read_file:
//   ( file_open path )           → ! File IoErr     open a file for binary reading
//   ( file_read_chunk f n )      → ! ( Vec u ) IoErr  up to n bytes; empty Vec at EOF
//   ( file_eof f )               → b                T once the stream is drained
//   ( file_close f )             → ! v IoErr        close now (optional: the
//                                                    last owner closes it); F when
//                                                    not all that was written
//                                                    reached the file
//
// Examples:
//   : ! String IoErr r ( read_file `data.txt` )
//   ?? r {
//     T s → ( nurl_print ( string_data s ) )
//     F e → ( nurl_eprintln ( io_err_msg # IoErr e ) )
//   }
//
// Ownership: read_file returns an OWNED `String`; the caller is
// responsible for `string_free`-ing it. write_file/append_file BORROW the content string —
// callers may pass `( string_data s )` from an owned String without
// transferring ownership.

$ `stdlib/core/marker.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/errors.nu`
$ `stdlib/std/path.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/ext/env.nu`  // env_temp_dir: where fs_tempfile / fs_tempdir create by default

// errno-kind → IoErr enum value. Order matches `nurl_errno_kind` in
// runtime.c (NotFound=0, PermissionDenied=1, AlreadyExists=2,
// Interrupted=3, UnexpectedEof=4, WriteFailed=5, ReadFailed=6, Other=7).
@ _io_err_of_kind i k → IoErr {
    ? == k 0 { ^ @ IoErr { NotFound } } {}
    ? == k 1 { ^ @ IoErr { PermissionDenied } } {}
    ? == k 2 { ^ @ IoErr { AlreadyExists } } {}
    ? == k 3 { ^ @ IoErr { Interrupted } } {}
    ? == k 4 { ^ @ IoErr { UnexpectedEof } } {}
    ? == k 5 { ^ @ IoErr { WriteFailed } } {}
    ? == k 6 { ^ @ IoErr { ReadFailed } } {}
    ^ @ IoErr { Other }
}

// Text and binary reads share one EOF/error policy. Adopt the Vec control
// block without copying; String retains the actual byte length, including NULs.
@ read_file s path → !String IoErr {
    ?? ( read_file_bytes path ) {
        T bytes → { ^ @ !String IoErr { T @ String { . bytes ctl } } }
        F e → { ^ @ !String IoErr { F e } }
    }
}

// Always opens the file in binary mode (`wb`/`ab`). On POSIX this is a
// no-op; on Windows the C runtime would otherwise translate every `\n`
// in the payload to `\r\n` under the text-mode `w`/`a` flag, which
// corrupts UTF-8 multibyte sequences and shifts byte offsets emitted by
// downstream parsers (notably nurlc — a `→` arrow sitting next to a
// translated newline appears at the wrong column and is rejected as
// "expected type"). Cross-platform NURL programs writing to disk almost
// always want LF preserved exactly as written, so binary is the right
// default. Callers that need CRLF must produce it explicitly in the
// payload.
// Non-fatal write: opens `path` in binary mode (`wb` truncate or `ab`
// append) and writes `content`'s NUL-terminated bytes. Returns 0 on
// success or -1 on any failure (open, partial write, or close); the
// classification routes through `nurl_errno_kind` like every other
// `IoErr` boundary. The body is pure NURL — `fopen` / `fwrite` /
// `fclose` are declared in `nurlc.nu`'s preamble and reach libc directly.
// Out of file descriptors (EMFILE / ENFILE): unreachable Rc cycles may be
// holding some — collect them and say whether to try once more
// (stdlib/runtime_core.c, docs/MEMORY.md §7.7).
& `c` @ nurl_cc_reclaim_fds → i32

// `fopen`, made again when a signal interrupted it (a FIFO's sleeps, a file
// on NFS), and once more when the process had run out of descriptors and
// collecting unreachable cycles freed some.
@ __fs_fopen s path s mode → s {
    : ~ s fp ( fopen path mode )
    ~ & == 0 # i fp == ( nurl_errno_get ) ( posix_const `EINTR` ) { = fp ( fopen path mode ) }
    ? == 0 # i fp { ? != 0 ( nurl_cc_reclaim_fds ) { ^ ( fopen path mode ) } {} } {}
    ^ fp
}

@ __write_file_pure s path s content s mode → i {
    ? || == # i path 0 || == # i content 0 == # i mode 0 { ^ -1 } {}
    : s fp ( __fs_fopen path mode )
    ? == # i fp 0 { ^ -1 } {}
    : i n ( nurl_str_len content )
    ? > n 0 {
        : i got ( fwrite content 1 n fp )
        ? != got n {
            : i32 _cr ( fclose fp )
            ^ -1
        } {}
    } {}
    : i32 cr ( fclose fp )
    ? != cr # i32 0 { ^ -1 } {}
    ^ 0
}

@ write_file s path s content → !v IoErr {
    : i rc ( __write_file_pure path content `wb` )
    ? == rc 0 {
        ^ @ !v IoErr { T 0 }
    } {}
    : IoErr e ( _io_err_of_kind ( errno_kind ) )
    ^ @ !v IoErr { F e }
}

@ append_file s path s content → !v IoErr {
    : i rc ( __write_file_pure path content `ab` )
    ? == rc 0 {
        ^ @ !v IoErr { T 0 }
    } {}
    : IoErr e ( _io_err_of_kind ( errno_kind ) )
    ^ @ !v IoErr { F e }
}

@ file_exists s path → b {
    ^ != 0 ( nurl_file_exists path )
}

// Byte length of a regular file. Implementation: open in binary mode,
// seek to end, query position, close. Avoids the `stat(2)` path
// entirely because `struct stat`'s `st_size` field offset varies by
// platform (Linux x86_64 = 48, macOS = 96, mingw layout different
// again) and porting that offset table buys nothing — SEEK_END is a
// universal POSIX value (2) honoured by every libc stdio we target.
// Directories and other non-regular files yield the same "fopen
// succeeded" outcome as on POSIX (ftell on a directory is
// implementation-defined; the previous stat-based path returned the
// directory's allocation size 4096 — a behavioural difference NURL
// callers should not be relying on).
@ __file_size_pure s path → i {
    ? == # i path 0 { ^ -1 } {}
    : s fp ( __fs_fopen path `rb` )
    ? == # i fp 0 { ^ -1 } {}
    : i32 sr ( fseek fp 0 # i32 2 )
    ? != sr # i32 0 {
        : i32 _u ( fclose fp )
        ^ -1
    } {}
    : i sz ( ftell fp )
    : i32 _cr ( fclose fp )
    ^ sz
}

@ file_size s path → !i IoErr {
    : i n ( __file_size_pure path )
    ? < n 0 {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        ^ @ !i IoErr { F e }
    } {}
    ^ @ !i IoErr { T n }
}

// Best-effort delete. `nurl_file_del` (libc `remove`) doesn't surface
// errno reliably across platforms, so callers wanting to distinguish
// "did not exist" from "still there" should call `file_exists` first.
// Delete a directory entry.
//
// It does NOT pre-check with `file_exists`, and that is the point: that
// check is `access(2)`, which FOLLOWS a symlink, so a link whose target
// is gone answered "not there" and was never unlinked. Every `rm -r`
// over a tree containing a broken symlink then failed at the directory
// itself, with ENOTEMPTY, having reported the wrong reason twice. The
// syscall's own return value knows better than a probe before it.
@ file_delete s path → !v IoErr {
    ? == ( nurl_file_del_rc path ) 0 { ^ @ !v IoErr { T 0 } } {}
    : IoErr e ( _io_err_of_kind ( errno_kind ) )
    ^ @ !v IoErr { F e }
}

@ dir_create s path → !v IoErr {
    : i rc ( nurl_dir_create path )
    ? == rc 0 {
        ^ @ !v IoErr { T 0 }
    } {}
    : IoErr e ( _io_err_of_kind ( errno_kind ) )
    ^ @ !v IoErr { F e }
}

& `c` @ chmod in s path i32 mode → i32

// POSIX chmod(2). `mode` is the permission word as a plain integer, so
// the familiar octal literals are written out in decimal: 0o600 = 384,
// 0o644 = 420, 0o700 = 448, 0o755 = 493.
//
// This is what a program writes a private key with. write_file creates
// at 0666 & ~umask, which on a default umask leaves a key readable by
// every account on the host; there is no create-with-mode variant here
// because fopen has no such argument, so the sequence is write then
// tighten. The window between the two is why the caller should also be
// creating the file in a directory that is not world-readable.
//
// On Windows the CRT honours only the owner-write bit and ignores the
// rest — treat a success there as "read-only flag set", not as POSIX
// permissions.
@ set_permissions s path i mode → !v IoErr {
    ? == # i path 0 { ^ @ !v IoErr { F @ IoErr { NotFound } } } {}
    : i32 rc ( chmod path # i32 mode )
    ? == # i rc 0 {
        ^ @ !v IoErr { T 0 }
    } {}
    : IoErr e ( _io_err_of_kind ( errno_kind ) )
    ^ @ !v IoErr { F e }
}

// ── stat(2) ─────────────────────────────────────────────────────────
//
// Everything a listing, a copy that preserves metadata, or a `find`
// predicate needs to know about an entry, in one call.
//
// `struct stat` is not a portable layout, so the runtime reads it and
// hands back sixteen int64 slots in an order the whole toolchain agrees
// on (`nurl_stat_into`, stdlib/runtime_core.c). This module mirrors
// those slots as `FileStat` and never touches the C struct itself.
//
//   ( fs_stat path )    → !FileStat IoErr   follows symlinks
//   ( fs_lstat path )   → !FileStat IoErr   the link itself
//   ( fs_fstat fd )     → !FileStat IoErr   an already-open descriptor
//
// A field the platform does not carry reads 0 rather than a made-up
// value: Windows has no st_blocks and no user database, and the
// unikernel has neither plus no nanosecond timestamps.

& `c` @ nurl_stat_into in s path inout FileStat out → i

& `c` @ nurl_lstat_into in s path inout FileStat out → i

& `c` @ nurl_fstat_into i fd inout FileStat out → i

& `c` @ nurl_stat_kind i mode → i

& `c` @ nurl_utimes_set in s path i atime i ansec i mtime i mnsec i follow → i

& `c` @ nurl_owner_set in s path i uid i gid i follow → i

& `c` @ nurl_acl_copy in s from in s to → i

& `c` @ nurl_umask_set i mask → i

& `c` @ nurl_user_name i uid → sink s

& `c` @ nurl_group_name i gid → sink s

: FileStat {
    i mode  // raw st_mode: permission bits AND type bits
    i size
    i mtime  // seconds since the epoch
    i mtime_ns
    i uid
    i gid
    i nlink
    i ino
    i dev
    i rdev
    i blocks  // 512-byte units, 0 where unsupported
    i blksize
    i atime
    i atime_ns
    i ctime
    i ctime_ns
}

// What `stat_kind` answers. The S_IF* bits are not portable values, so
// the runtime classifies and these name the answer.
: i FS_KIND_UNKNOWN 0
: i FS_KIND_FILE 1
: i FS_KIND_DIR 2
: i FS_KIND_SYMLINK 3
: i FS_KIND_CHARDEV 4
: i FS_KIND_BLOCKDEV 5
: i FS_KIND_FIFO 6
: i FS_KIND_SOCKET 7

// A zeroed FileStat for the runtime to fill through `inout` (its 16
// words in the order the runtime writes them).
@ _fs_stat_zero → FileStat {
    ^ @ FileStat { 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 }
}

@ __fs_stat_at s path i follow → !FileStat IoErr {
    ? == # i path 0 { ^ @ !FileStat IoErr { F @ IoErr { NotFound } } } {}
    : ~ FileStat st ( _fs_stat_zero )
    : i rc ? != follow 0 ( nurl_stat_into path st ) ( nurl_lstat_into path st )
    ? != rc 0 {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        ^ @ !FileStat IoErr { F e }
    } {}
    ^ @ !FileStat IoErr { T st }
}

// Metadata for `path`, following a final symlink.
@ fs_stat s path → !FileStat IoErr { ^ ( __fs_stat_at path 1 ) }

// Metadata for the symlink itself. This is the one to use when walking
// a tree: `fs_stat` on a dangling link is an error, and on a link to a
// directory it says "directory", which is how a recursive delete follows
// a link out of the tree it was given.
@ fs_lstat s path → !FileStat IoErr { ^ ( __fs_stat_at path 0 ) }

@ fs_fstat i fd → !FileStat IoErr {
    : ~ FileStat st ( _fs_stat_zero )
    : i rc ( nurl_fstat_into fd st )
    ? != rc 0 {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        ^ @ !FileStat IoErr { F e }
    } {}
    ^ @ !FileStat IoErr { T st }
}

// ── Filesystem statistics ───────────────────────────────────────────
//
// How big is the filesystem holding this path, and how much of it is
// free — `df`'s question, and a writer's before it starts.
//
// Sizes are in `frsize` units (the fragment size), which is what POSIX
// specifies and what makes `blocks * frsize` the byte total. A platform
// with no statvfs answers an error rather than zeroes: an empty disk and
// an unanswerable question are different, and a caller that treats the
// second as the first refuses to write for no reason.

& `c` @ nurl_statfs_into in s path inout FsStat out → i

: FsStat {
    i bsize  // preferred I/O size
    i frsize  // fragment size — the unit `blocks` counts
    i blocks
    i bfree  // free to root
    i bavail  // free to an unprivileged writer
    i files  // inodes
    i ffree
    i favail
    i flag
    i namemax
}

@ fs_statfs s path → !FsStat IoErr {
    ? == # i path 0 { ^ @ !FsStat IoErr { F @ IoErr { NotFound } } } {}
    : ~ FsStat st @ FsStat { 0 0 0 0 0 0 0 0 0 0 }
    ? != 0 ( nurl_statfs_into path st ) {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        ^ @ !FsStat IoErr { F e }
    } {}
    ^ @ !FsStat IoErr { T st }
}

// ── Interpreting a FileStat ─────────────────────────────────────────

@ stat_kind FileStat st → i { ^ ( nurl_stat_kind . st mode ) }

@ stat_is_file FileStat st → b { ^ == ( stat_kind st ) FS_KIND_FILE }

@ stat_is_dir FileStat st → b { ^ == ( stat_kind st ) FS_KIND_DIR }

@ stat_is_symlink FileStat st → b { ^ == ( stat_kind st ) FS_KIND_SYMLINK }

// Whether both are of one file, whatever the names they were asked for by. F
// where the file system numbers no files.
@ stat_same FileStat a FileStat b → b { ^ & & == . a dev . b dev == . a ino . b ino != . a ino 0 }

// The permission bits alone — 0777 plus setuid / setgid / sticky (07777).
@ stat_mode_bits FileStat st → i { ^ & . st mode 4095 }

@ __fs_rwx String out i bits i setid i setid_char → v {
    ( string_push_char out ? != 0 & bits 4 114 45 )
    ( string_push_char out ? != 0 & bits 2 119 45 )
    ? != setid 0 {
        ( string_push_char out ? != 0 & bits 1 setid_char - setid_char 32 )
    } {
        ( string_push_char out ? != 0 & bits 1 120 45 )
    }
}

// The ten-character listing form: `drwxr-xr-x`, `-rw-r--r--`,
// `lrwxrwxrwx`. setuid / setgid / sticky replace the matching execute
// character with `s` / `s` / `t`, upper-cased when the execute bit
// itself is clear — the convention every `ls` follows.
@ stat_mode_string FileStat st → String {
    : String out ( string_with_cap 12 )
    : i k ( stat_kind st )
    ( string_push_char out ? == k FS_KIND_DIR 100
    ? == k FS_KIND_SYMLINK 108
    ? == k FS_KIND_CHARDEV 99
    ? == k FS_KIND_BLOCKDEV 98
    ? == k FS_KIND_FIFO 112
    ? == k FS_KIND_SOCKET 115 45 )
    : i m ( stat_mode_bits st )
    ( __fs_rwx out & >> m 6 7 & m 2048 115 )
    ( __fs_rwx out & >> m 3 7 & m 1024 115 )
    ( __fs_rwx out & m 7 & m 512 116 )
    ^ out
}

// ── Timestamps ──────────────────────────────────────────────────────

// Set access + modification times. Nanoseconds are honoured where the
// platform has utimensat(2). `follow` = F acts on a symlink itself.
@ fs_set_times s path i atime i atime_ns i mtime i mtime_ns b follow → !v IoErr {
    : i rc ( nurl_utimes_set path atime atime_ns mtime mtime_ns ? follow 1 0 )
    ? == rc 0 { ^ @ !v IoErr { T 0 } } {}
    : IoErr e ( _io_err_of_kind ( errno_kind ) )
    ^ @ !v IoErr { F e }
}

// ── Whose a file is, and what others may do with a new one ──────────

// The owner and the group of `path`, with `follow` of what a link leads to, else of
// the link itself; -1 leaves one of the two as it is (chown(2), lchown(2)). To give a
// file away takes root's rights; the group may be any that the caller is in. On
// Windows an error, always.
@ fs_set_owner s path i uid i gid b follow → !v IoErr {
    ? == ( nurl_owner_set path uid gid ? follow 1 0 ) 0 { ^ @ !v IoErr { T 0 } } {}
    ^ @ !v IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
}

// What `from` lets others do beyond its permission bits, for `to`: its access control
// list, a directory's default one too. On Linux and on Windows, where that list is all
// there is; elsewhere nothing is copied, and a list that `from` has is not said.
// On Linux, where `from` has none, `to` has none after this, and that matters for a
// file that is to take the place of `from`: made in a directory with a default list,
// it has got that one, and set_permissions gives it effect. So this first, then the
// permission bits. An error where `from` has a list and the file system of `to` knows
// none, or where one of the two is not there.
@ fs_copy_acl s from s to → !v IoErr {
    ? == ( nurl_acl_copy from to ) 0 { ^ @ !v IoErr { T 0 } } {}
    ^ @ !v IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
}

// The permission bits that a file or a directory made from here on does not get,
// whatever it is made with; the ones from before come back (umask(2)). It is the
// process's, all threads have the same. On Windows nothing changes, and it is 0.
@ fs_umask i mask → i { ^ ( nurl_umask_set mask ) }

// ── The user database ───────────────────────────────────────────────
//
// The name behind a uid / gid, or None where the platform has no user
// database (Windows, the unikernel) or the id is unknown. A caller that
// gets None prints the number, which is what `ls -l` does on an NFS
// mount whose ids do not resolve.

@ fs_user_name i uid → ?String {
    : s raw ( nurl_user_name uid )
    ? == # i raw 0 { ^ @ ?String { F # String 0 } } {}
    ^ @ ?String { T ( string_adopt raw ) }
}

@ fs_group_name i gid → ?String {
    : s raw ( nurl_group_name gid )
    ? == # i raw 0 { ^ @ ?String { F # String 0 } } {}
    ^ @ ?String { T ( string_adopt raw ) }
}

// POSIX symlink(2) — `target` is what the link points TO (stored
// verbatim in the symlink), `linkpath` is the new symlink entry to
// create. Returns 0 on success, -1 on failure with errno set.
// On Windows this is CreateSymbolicLinkA, which needs Developer Mode or
// `SeCreateSymbolicLinkPrivilege`; without either the call fails
// (EACCES).
& `c` @ symlink in s target in s linkpath → i32

& `c` @ nurl_hard_link in s target in s linkpath → i32

// A hard link: `linkpath` names the same file `target` does (link(2);
// CreateHardLinkA on Windows). Of a symlink it is another name of the symlink.
@ fs_link s target s linkpath → !v IoErr {
    : i32 rc ( nurl_hard_link target linkpath )
    ? == rc 0 {
        ^ @ !v IoErr { T 0 }
    } {}
    : IoErr e ( _io_err_of_kind ( errno_kind ) )
    ^ @ !v IoErr { F e }
}

// Create a symbolic link at `linkpath` pointing to `target`. Returns
// IoErr {AlreadyExists} if the entry already exists (errno = EEXIST),
// {PermissionDenied} on EACCES, {Other} for everything else.
@ fs_symlink s target s linkpath → !v IoErr {
    : i32 rc ( symlink target linkpath )
    ? == rc 0 {
        ^ @ !v IoErr { T 0 }
    } {}
    : IoErr e ( _io_err_of_kind ( errno_kind ) )
    ^ @ !v IoErr { F e }
}

// POSIX readlink(2) — writes the symlink's target into `buf` (NOT
// NUL-terminated) and returns the byte count, or -1 with errno set
// (EINVAL when `path` is not a symlink). `bufsiz` caps the write.
& `c` @ readlink in s path *u buf i bufsiz → i

// Read the target a symbolic link points to, as an owned String.
// Returns IoErr {Other} when `path` is not a symlink (errno = EINVAL),
// {NotFound} when it doesn't exist, etc. The target is captured into a
// zero-filled PATH_MAX buffer so the returned String is always NUL-
// terminated; targets longer than 4095 bytes (above the Linux symlink
// ceiling) are truncated.
@ fs_readlink s path → !String IoErr {
    : i cap 4096
    : ( Vec u ) buf ( vec_zeroed [u] + cap 1 )
    : i n ( readlink path # *u ( vec_data [u] buf ) cap )
    ? < n 0 {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        ^ @ !String IoErr { F e }
    } {}
    ^ @ !String IoErr { T ( string_from_bytes # *u ( vec_data [u] buf ) n ) }
}

// Remove an empty directory. Returns NotFound when missing, Other when
// the directory is non-empty (errno = ENOTEMPTY) — the errno-kind table
// folds the latter into Other rather than introducing a new variant.
@ dir_remove s path → !v IoErr {
    : i rc ( nurl_dir_remove path )
    ? == rc 0 {
        ^ @ !v IoErr { T 0 }
    } {}
    : IoErr e ( _io_err_of_kind ( errno_kind ) )
    ^ @ !v IoErr { F e }
}

// POSIX dir-list helpers — pure-NURL drivers over opendir/readdir/closedir.
// PURIFY §13 batch 3 (2026-05-24): replaced the C-side iterator with a
// loop in NURL that filters "." / ".." and copies each name into an
// owned String. The `d_name` field offset within `struct dirent` varies
// by platform (Linux glibc = 19, macOS = 21), so a 1-line C accessor
// (`nurl_dirent_name` in runtime.c) bridges it without porting the
// offset table into NURL.
@ __dir_list_pure_posix s path → !( Vec String ) IoErr {
    : s d ( opendir path )
    ? == # i d 0 {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        ^ @ !( Vec String ) IoErr { F e }
    } {}
    : ( Vec String ) out ( vec_new [String] )
    : ~ b going T
    ~ going {
        : s de ( readdir d )
        ? == # i de 0 {
            = going F
        } {
            : s name ( nurl_dirent_name de )
            ? != # i name 0 {
                : i c0 ( nurl_str_get name 0 )
                : i n ( nurl_str_len name )
                : ~ b skip F
                ? == c0 46 {
                    ? == n 1 { = skip T } {
                        ? & == n 2 == ( nurl_str_at name n 1 ) 46 { = skip T } {}
                    }
                } {}
                ? ! skip {
                    ( vec_push [String] out ( string_from name ) )
                } {}
            } {}
        }
    }
    : i32 _c ( closedir d )
    ^ @ !( Vec String ) IoErr { T out }
}

// List directory entries (excluding "." and "..") as owned Strings.
// The returned Vec is owned: free the elements first via vec_free_with
// + string_free, then drop the Vec itself. Order is platform-defined
// (POSIX returns the on-disk order; Windows returns FindFirstFile order).
// Callers that want a stable order should sort_by cmp_string afterwards.
@ dir_list s path → !( Vec String ) IoErr {
    // POSIX: drive opendir/readdir/closedir in pure NURL via
    // `__dir_list_pure_posix`. Win32 / WASI route through the runtime's
    // `nurl_dir_list_*` opaque-handle trio (FindFirstFile state cache).
    // The predicate is a CAPABILITY question answered by the runtime, not
    // a constant lookup standing in for one. `posix_const \`O_RDONLY\` != -1`
    // used to be the test, and it stopped meaning "POSIX dirent works
    // here" the moment `O_RDONLY` was published on Windows too — where
    // it is needed, because the flag values differ from POSIX and a
    // caller cannot spell them as literals. Every Windows directory
    // listing then took this branch into runtime_core.c's own ENOSYS
    // stubs and reported an i/o error.
    ? ( posix_have_dirent ) {
        ^ ( __dir_list_pure_posix path )
    } {}
    : i h ( nurl_dir_list_open path )
    ? == h 0 {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        ^ @ !( Vec String ) IoErr { F e }
    } {}
    : ( Vec String ) out ( vec_new [String] )
    : ~ b going T
    ~ going {
        : s raw ( nurl_dir_list_next h )
        : i p # i raw
        ? == p 0 {
            = going F
        } {
            ( vec_push [String] out ( string_adopt raw ) )
        }
    }
    ( nurl_dir_list_close h )
    ^ @ !( Vec String ) IoErr { T out }
}

// ── Binary I/O ──────────────────────────────────────────────────────
//
// Read and write opaque byte buffers (`( Vec u )`). NUL bytes are kept
// verbatim — these are the right primitives for images, archives, msgpack
// and any other non-text payload. For UTF-8 text use read_file/write_file.
//
// Memory model: read_file_bytes returns an owned Vec[u], dropped by its
// owner. The buffer has a spare NUL terminator while Vec length retains
// every input byte.
// write_file_bytes BORROWS its byte buffer.

// Buffered stdio bridge: retries interrupted reads, distinguishes I/O errors
// from EOF, and preserves a prefix already read before an interruption.
& `c` @ nurl_stream_read *u stream *u dst i room → i

& `c` @ fileno *u stream → i32

// File size is only a capacity hint from the opened regular file. Pipes,
// procfs, growing files and short reads all use the same EOF-driven reader.
@ read_file_bytes s path → !( Vec u ) IoErr {
    ? == # i path 0 { ^ @ !( Vec u ) IoErr { F @ IoErr { Other } } } {}
    : s f # s ( __fs_fopen path `rb` )
    ? == # i f 0 {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        ^ @ !( Vec u ) IoErr { F e }
    } {}
    : ~ i hint 4096
    ?? ( fs_fstat # i ( fileno f ) ) {
        T st → { ? & ( stat_is_file st ) > . st size 0 { = hint . st size } {} }
        F _ → {}
    }
    : !( Vec u ) IoErr result ( read_to_end \ * u dst i room → i { ^ ( nurl_stream_read f dst room ) } hint )
    : i32 closed ( fclose f )
    : IoErr close_error ( _io_err_of_kind ( errno_kind ) )
    ?? result {
        F e → { ^ @ !( Vec u ) IoErr { F e } }
        T bytes → {
            ? != closed # i32 0 {
                ^ @ !( Vec u ) IoErr { F close_error }
            } {}
            ^ @ !( Vec u ) IoErr { T bytes }
        }
    }
}

// All of `v` to the open file descriptor `fd` (1 = standard output) — a
// short write is continued — with nothing added: how many bytes went, or
// -1 when a write failed.
@ fd_write_all i fd ( Vec u ) v → i { ^ ( __fd_write_all fd v ) }

// SAFETY: the bytes written are p[off .. n) of `v`, which is borrowed for the
// call; the runtime takes any `fd`, and one that names nothing open is an
// error.
unsafe @ __fd_write_all i fd ( Vec u ) v → i {
    : i n ( vec_len [u] v )
    : *u p ( vec_data [u] v )
    : ~ i off 0
    ~ < off n {
        : i k ( nurl_fd_write # i32 fd # *u + # i p off - n off )
        ? <= k 0 { ^ -1 } {}
        = off + off k
    }
    ^ off
}

@ write_file_bytes s path ( Vec u ) v → !v IoErr {
    ^ ( __write_bytes path v `wb` )
}

@ append_file_bytes s path ( Vec u ) v → !v IoErr {
    ^ ( __write_bytes path v `ab` )
}

@ __write_bytes s path ( Vec u ) v s mode → !v IoErr {
    : s f # s ( __fs_fopen path mode )
    ? == # i f 0 {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        ^ @ !v IoErr { F e }
    } {}
    : i n ( vec_len [u] v )
    ? > n 0 {
        : *u data ( vec_data [u] v )
        : i got ( fwrite # s data 1 n f )
        ? != got n {
            : i32 _ ( fclose f )
            : IoErr e ( _io_err_of_kind ( errno_kind ) )
            ^ @ !v IoErr { F e }
        } {}
    } {}
    : i32 rc ( fclose f )
    ? != rc # i32 0 {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        ^ @ !v IoErr { F e }
    } {}
    ^ @ !v IoErr { T 0 }
}

// ── Recursive directory operations ──────────────────────────────────
//
// dir_create_all is mkdir -p; dir_remove_all is rm -rf. Both compose the
// single-level primitives above. dir_remove_all classifies every entry
// with `nurl_path_type`, which uses lstat — a symbolic link is unlinked,
// never followed, so the walk can never escape the tree it was handed.

// libc unlink(2): removes a file or symlink entry; 0 on success, -1 with
// errno set. Used for non-directory entries during recursive removal —
// nurl_file_del discards its return code, and file_delete's stat-based
// existence probe would mis-report a dangling symlink as NotFound.
& `c` @ unlink in s path → i32

// Runtime filesystem helpers (resolved from runtime.o; libc is always
// linked). nurl_path_type: 0 missing, 1 file, 2 dir, 3 symlink, 4 other.
& `c` @ nurl_path_type in s path → i

// The same classification FOLLOWING symlinks (stat, not lstat), so a link
// to a directory answers 2 and can be descended. glob(3) resolves links in
// intermediate path components, so the glob helpers below use this one;
// dir_remove_all deliberately keeps the unlinked answer above.
& `c` @ nurl_path_type_follow in s path → i

// ── nurl_file_* via libc stdio ─────────────────────────────────────
// fopen / fclose / fputs / fwrite / fputc / fread / feof come from
// the nurlc preamble (globally declared). Handles are *v throughout.

// fopen wrapper. Returns NULL handle on failure (NURL callers check
// via `# i h == 0`).
@ nurl_file_open s path s mode → *v {
    : s h # s ( __fs_fopen path mode )
    ^ # *v h
}

// fclose: 0 when all that was written reached the file, -1 when a write of
// it failed, the last one here or an earlier one (nurl_file_write* cannot
// say so: libc keeps the stream's mark). 0 for a null handle.
@ nurl_file_close * v h → i {
    ? == 0 # i h { ^ 0 } {}
    : b lost != 0 # i ( ferror # *u h )
    : i32 rc ( fclose # s h )
    ^ ? | lost != 0 # i rc -1 0
}

// fputs the NUL-terminated `str` to `h`. NULL-safe on both args.
@ nurl_file_write * v h s str → v {
    ? & != 0 # i h != 0 # i str {
        : i32 _ ( fputs str # s h )
    } {}
}

// fwrite `len` bytes from `p` to `h`. NULL-safe; len<=0 is a no-op.
@ nurl_file_write_range * v h s p i len → v {
    ? & & != 0 # i h != 0 # i p > len 0 {
        : i _ ( fwrite p 1 len # s h )
    } {}
}

// fputc one byte. NULL-safe.
@ nurl_file_write_byte * v h i c → v {
    ? != 0 # i h { : i32 _ ( fputc # i32 c # s h ) } {}
}

@ nurl_file_eof * v h → i {
    ? == # i h 0 { ^ 1 } {}
    ^ ? != 0 # i ( feof # s h ) 1 0
}

// `file_read_chunk` below calls fread(buf, 1, n, h) directly into a
// Vec[u]'s data buffer; ferror gates the read-error path.
& `c` @ ferror *u h → i32

// ── probe + mutation ───────────────────────────────────────────────
// access(2) / remove(3) / mkdir(2) / rmdir(2) wrappers. `access`
// uses F_OK (0) for "does this path exist at all". `mkdir` mode is
// 0755 (decimal 493).

& `c` @ remove in s path → i32

& `c` @ mkdir in s path i32 mode → i32

& `c` @ rmdir in s path → i32

@ nurl_file_exists s path → i {
    ? == # i path 0 { ^ 0 } {}
    : i32 rc ( access path # i32 0 )
    ^ ? == # i rc 0 1 0
}

@ nurl_file_del s path → v {
    ? != 0 # i path { : i32 _ ( remove path ) } {}
}

// remove(2)'s own answer: 0 on success, -1 with errno set. The `v`
// spelling above predates the C-runtime purge and is kept because the
// compiler's preamble still declares that symbol; new code wants the
// status, so `file_delete` can report WHY a delete failed instead of
// guessing.
@ nurl_file_del_rc s path → i {
    ? == 0 # i path { ^ -1 } {}
    : i32 rc ( remove path )
    ^ ? == # i rc 0 0 -1
}

// 0777, not 0755: mkdir(2) subtracts the process umask, and that is
// where the answer belongs. Hard-coding 0755 silently overrode a umask
// of 002 — the group-writable setup every shared build directory uses —
// and produced directories a colleague could not write into.
@ nurl_dir_create s path → i {
    ? == # i path 0 { ^ -1 } {}
    : i32 rc ( mkdir path # i32 511 )
    ^ ? == # i rc 0 0 -1
}

@ nurl_dir_remove s path → i {
    ? == # i path 0 { ^ -1 } {}
    : i32 rc ( rmdir path )
    ^ ? == # i rc 0 0 -1
}

// mkdir one path component, treating an already-existing directory as
// success — the whole point of mkdir -p. errno-kind 2 is AlreadyExists.
@ __dir_create_step s p → !v IoErr {
    : i rc ( nurl_dir_create p )
    ? == rc 0 { ^ @ !v IoErr { T 0 } } {}
    : i k ( errno_kind )
    ? == k 2 { ^ @ !v IoErr { T 0 } } {}
    // mkdir can refuse an EXISTING directory with something other than
    // EEXIST: Windows answers "C:" and other roots with EACCES, and
    // dir_create_all walks an absolute path's every prefix — so without
    // this, creating ANY absolute path on Windows aborted at its first
    // component. If the path opens as a directory, it exists; that is
    // what mkdir -p semantics promise, whatever errno the refusal wore.
    : i dh ( nurl_dir_list_open p )
    ? != dh 0 {
        ( nurl_dir_list_close dh )
        ^ @ !v IoErr { T 0 }
    } {}
    ^ @ !v IoErr { F ( _io_err_of_kind k ) }
}

// Create `path` and every missing parent directory. An existing leaf or
// parent is not an error.
//
// Only the FINAL component decides the verdict: an intermediate prefix
// that can neither be created nor opened is not fatal on its own,
// because a genuinely missing parent makes the next step fail anyway.
// That is what makes this work under a capability filesystem — on WASI
// an absolute path's outer prefixes ("/", "/tmp") live outside every
// preopen, so mkdir answers ENOENT and opendir cannot prove they exist,
// even though the leaf's parent is perfectly reachable. Aborting at the
// first refusal meant `dir_create_all` could not create ANY absolute
// path on wasm. The first intermediate error is kept and reported if the
// final step fails too, since it is the one closer to the real cause
// (an EACCES ancestor beats the leaf's derived ENOENT).
@ dir_create_all s path → !v IoErr {
    : i n ( nurl_str_len path )
    ? == n 0 { ^ @ !v IoErr { F @ IoErr { NotFound } } } {}
    : *u pb # *u path
    : String prefix ( string_new )
    : ~ b have_first F
    : ~ IoErr first @ IoErr { Other }
    : ~ i idx 0
    ~ < idx n {
        : i c & # i . pb idx 255
        ? | == c 47 == c 92 {
            // A separator: create everything accumulated so far. Skip a
            // leading or doubled separator (empty prefix → nothing yet).
            ? > ( string_len prefix ) 0 {
                ?? ( __dir_create_step ( string_data prefix ) ) {
                    T → {}
                    F e → { ? have_first {} { = first e = have_first T } }
                }
            } {}
        } {}
        ( string_push_char prefix c )
        = idx + idx 1
    }
    // Final component (the path itself, with no trailing separator).
    : !v IoErr last ( __dir_create_step ( string_data prefix ) )
    ?? last {
        T → { ^ @ !v IoErr { T 0 } }
        F e → { ^ @ !v IoErr { F ? have_first first e } }
    }
}

// unlink a non-directory entry, mapping errno to IoErr. A Windows link to a
// directory is removed as a directory; what it leads to is not touched.
@ __unlink_entry s p → !v IoErr {
    : i32 rc ( unlink p )
    ? == rc 0 { ^ @ !v IoErr { T 0 } } {}
    : i kind ( errno_kind )
    ? & > ( posix_const `O_BINARY` ) 0 == 3 ( nurl_path_type p ) { ^ ( dir_remove p ) } {}
    ^ @ !v IoErr { F ( _io_err_of_kind kind ) }
}

// Recursively remove a directory and everything beneath it. Handed a
// plain file or a symlink, it unlinks that entry directly (rm -rf
// parity). Returns NotFound when `path` does not exist. On the first
// failure the walk stops and surfaces that error — entries already
// removed stay removed (best-effort, like rm -rf).
@ dir_remove_all s path → !v IoErr {
    : i t ( nurl_path_type path )
    ? == t 0 { ^ @ !v IoErr { F @ IoErr { NotFound } } } {}
    ? != t 2 { ^ ( __unlink_entry path ) } {}
    : !( Vec String ) IoErr lst ( dir_list path )
    ?? lst {
        F e → { ^ @ !v IoErr { F e } }
        T entries → {
            : i cnt ( vec_len [String] entries )
            : ~ i idx 0
            ~ < idx cnt {
                ?? ( vec_get [String] entries idx ) {
                    T name → {
                        : String full ( path_join path ( string_data name ) )
                        : s fp ( string_data full )
                        : !v IoErr r ? == 2 ( nurl_path_type fp ) { ( dir_remove_all fp ) } { ( __unlink_entry fp ) }
                        ?? r {
                            T → {}
                            F e → {
                                ^ @ !v IoErr { F e }
                            }
                        }
                    }
                    F → {}
                }
                = idx + idx 1
            }
        }
    }
    // The directory is empty now — remove the directory itself.
    ^ ( dir_remove path )
}

// ── Handle-based streaming reads ────────────────────────────────────
//
// file_open + file_read_chunk read a file in fixed-size pieces, so an
// input far larger than RAM is processed without ever being fully
// resident. For line-oriented streaming use stdlib/std/bufio.nu, which
// adds a refill buffer and a memchr line scanner on top of the same
// FILE* handle; this layer is the raw binary primitive.
//
// File is a handle on a libc FILE* in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same open file, and the last owner closes it —
// file_close closes it now (a later operation on any copy is an error,
// a later close a no-op). file_open opens "rb". `@ File { ( shared_null [FileImpl] ) }` is the
// null File (no file).

: FileImpl { * v fp }  // the FILE*, 0 once closed

% Drop FileImpl {
    @ drop FileImpl f → v {
        ? != 0 # i . f fp { ( nurl_file_close . f fp ) } {}
    }
}

: File { ( Shared FileImpl ) ctl }

// Its drop closes something the outside world sees (stdlib/core/marker.nu).
% Resource File {}

@ File_share File h → File { ^ @ File { ( shared_clone [FileImpl] . h ctl ) } }

@ File_drop sink File h → v {}

// The FILE* behind `f`, lent (0 for a null or closed File).
@ file_raw File f → s {
    ? == 0 # i . f ctl { ^ # s 0 } {}
    ^ # s . ( shared_ptr [FileImpl] . f ctl ) fp
}

// Whether `f` still has its stream: F for a null File and after
// file_close (on any copy).
@ file_is_open File f → b { ^ != 0 # i ( file_raw f ) }

// The null File: no stream (file_is_open F; every operation on it is an
// error, closing it a no-op). A placeholder for a File opened later.
@ file_none → File { ^ @ File { ( shared_null [FileImpl] ) } }

// Take over an open FILE* (0 gives the null File): the File's last owner
// closes it.
@ file_from_raw s fp → File {
    ? == 0 # i fp { ^ @ File { ( shared_null [FileImpl] ) } } {}
    ^ @ File { ( shared_new [FileImpl] @ FileImpl { # *v fp } ) }
}

@ file_open s path → !File IoErr {
    : *v h ( nurl_file_open path `rb` )
    ? == 0 # i h {
        ^ @ !File IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
    } {}
    : s rawp # s h
    ^ @ !File IoErr { T ( file_from_raw rawp ) }
}

// Read up to `n` bytes from the handle into an owned Vec[u]. A returned
// Vec shorter than `n` (down to empty) signals end of file — pair with
// file_eof for an explicit check. The caller owns the Vec (vec_free [u]).
@ file_read_chunk File f i n → !( Vec u ) IoErr {
    ? <= n 0 { ^ @ !( Vec u ) IoErr { T ( vec_new [u] ) } } {}
    : s hp ( file_raw f )
    ? == 0 # i hp {
        ^ @ !( Vec u ) IoErr { F @ IoErr { Other } }
    } {}
    : ( Vec u ) out ( vec_with_cap [u] n )
    : *u dst ( vec_data [u] out )
    : i got ( nurl_stream_read hp dst n )
    ? < got 0 {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        ^ @ !( Vec u ) IoErr { F e }
    } {}
    : b _ok ( vec_set_len [u] out got )
    ^ @ !( Vec u ) IoErr { T out }
}

@ file_eof File f → b {
    : s hp ( file_raw f )
    ^ != 0 ( nurl_file_eof # *v hp )
}

// Close the file now (optional: the last owner closes it). Every copy of
// `f` sees it closed. file_write_chunk leaves what it writes in a buffer, so
// a full disk may show here first: a file whose bytes matter is closed (or
// flushed) and the answer looked at. T for one that is closed already.
@ file_close File f → !v IoErr {
    ? == 0 # i . f ctl { ^ @ !v IoErr { T 0 } } {}
    : *FileImpl p ( shared_ptr [FileImpl] . f ctl )
    ? == 0 # i . p fp { ^ @ !v IoErr { T 0 } } {}
    : i rc ( nurl_file_close . p fp )
    = . p fp # *v 0
    ? == 0 rc { ^ @ !v IoErr { T 0 } } {}
    ^ @ !v IoErr { F @ IoErr { WriteFailed } }
}

// ── Handle-based streaming writes + seeking ─────────────────────────
//
// The write-side dual of file_open/file_read_chunk: create (or append
// to) a file and emit it in pieces, so an output far larger than RAM —
// a model download, a log, an export — is written without ever being
// fully resident. The same File handle then seeks and tells, which is
// what a resumed download (HTTP Range) or a random-access reader needs.
//
//   ( file_create path )          → !File IoErr    "wb": truncate + write
//   ( file_append path )          → !File IoErr    "ab": append
//   ( file_write_chunk f v )      → !v IoErr       binary-safe, all-or-error
//   ( file_flush f )              → !v IoErr       push libc buffers to the OS
//   ( file_seek f off whence )    → !i IoErr       → new absolute offset
//   ( file_tell f )               → !i IoErr
//   ( file_read_at f off n )      → !( Vec u ) IoErr   seek SET + read
//
// Whence values (universal POSIX): FS_SEEK_SET / FS_SEEK_CUR / FS_SEEK_END.
// Handles from file_open seek too — mixed read/write handles are not
// offered (libc requires an intervening seek between r/w on "r+" streams;
// open one handle per direction instead).

: i FS_SEEK_SET 0
: i FS_SEEK_CUR 1
: i FS_SEEK_END 2

& `c` @ fflush *u h → i32

@ __file_open_mode s path s mode → !File IoErr {
    : *v h ( nurl_file_open path mode )
    ? == 0 # i h {
        ^ @ !File IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
    } {}
    : s rawp # s h
    ^ @ !File IoErr { T ( file_from_raw rawp ) }
}

// Create (truncate) `path` for writing. Binary mode — see the CRLF
// rationale on __write_file_pure.
@ file_create s path → !File IoErr {
    ^ ( __file_open_mode path `wb` )
}

// Open `path` for appending; created if absent. Every write lands at
// the end regardless of seeks (POSIX "a" semantics).
@ file_append s path → !File IoErr {
    ^ ( __file_open_mode path `ab` )
}

// Write the whole Vec (binary-safe: NULs included). A short write is
// an error, never silent truncation.
@ file_write_chunk File f ( Vec u ) data → !v IoErr {
    : s hp ( file_raw f )
    ? == 0 # i hp { ^ @ !v IoErr { F @ IoErr { Other } } } {}
    : i n ( vec_len [u] data )
    ? <= n 0 { ^ @ !v IoErr { T 0 } } {}
    : i wrote ( fwrite # s ( vec_data [u] data ) 1 n hp )
    ? == wrote n { ^ @ !v IoErr { T 0 } } {}
    ^ @ !v IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
}

@ file_flush File f → !v IoErr {
    : s hp ( file_raw f )
    ? == 0 # i hp { ^ @ !v IoErr { F @ IoErr { Other } } } {}
    ? == 0 # i ( fflush hp ) { ^ @ !v IoErr { T 0 } } {}
    ^ @ !v IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
}

// Runtime durability barriers (see nurl_file_sync / nurl_dir_sync in
// stdlib/runtime_core.c — one shim because the call is fsync(2) on unix
// and _commit on Windows). Both return 0 on success, -1 on failure.
& `c` @ nurl_file_sync *v h → i

& `c` @ nurl_dir_sync in s path → i

& `c` @ nurl_file_truncate in s path i len → i

// Flush AND fsync: return only once the bytes are on the storage device.
//
// file_flush pushes libc's buffer into the kernel, which survives the
// process dying but not the machine dying — the page cache is still
// volatile. Anything that has to survive power loss in a known state
// (a write-ahead log before acknowledging a write, a data file before a
// manifest is allowed to name it) needs this instead. It costs a device
// round-trip, so it is a deliberate call, not the default on every write.
@ file_sync File f → !v IoErr {
    : s hp ( file_raw f )
    ? == 0 # i hp { ^ @ !v IoErr { F @ IoErr { Other } } } {}
    ? == 0 ( nurl_file_sync # *v hp ) { ^ @ !v IoErr { T 0 } } {}
    ^ @ !v IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
}

// Cut `path` down to `len` bytes (or extend it with zeros). The
// operation an append-only file cannot do without: after a crash,
// recovery keeps the records up to the last intact one and the file has
// to END there — otherwise the torn bytes stay at the tail forever and
// every later append hides behind them. Not available on WASI.
@ file_truncate s path i len → !v IoErr {
    ? == 0 ( nurl_file_truncate path len ) { ^ @ !v IoErr { T 0 } } {}
    ^ @ !v IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
}

// fsync a directory — what makes a rename durable. A file's contents and
// the directory entry naming it are separate writes: fsync the file, and
// a crash can still leave the bytes on disk with no name reaching them.
// Call this on the parent directory after an atomic publish-by-rename.
// A no-op on Windows and WASI, which expose no directory handle.
@ dir_sync s path → !v IoErr {
    ? == 0 ( nurl_dir_sync path ) { ^ @ !v IoErr { T 0 } } {}
    ^ @ !v IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
}

// Seek to `off` relative to `whence`; returns the new ABSOLUTE offset
// (so `( file_seek f 0 FS_SEEK_END )` doubles as "how big is this").
@ file_seek File f i off i whence → !i IoErr {
    : s hp ( file_raw f )
    ? == 0 # i hp { ^ @ !i IoErr { F @ IoErr { Other } } } {}
    ? == 0 # i ( fseek hp off # i32 whence ) {} {
        ^ @ !i IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
    }
    : i posn ( ftell hp )
    ? >= posn 0 { ^ @ !i IoErr { T posn } } {}
    ^ @ !i IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
}

@ file_tell File f → !i IoErr {
    : s hp ( file_raw f )
    ? == 0 # i hp { ^ @ !i IoErr { F @ IoErr { Other } } } {}
    : i posn ( ftell hp )
    ? >= posn 0 { ^ @ !i IoErr { T posn } } {}
    ^ @ !i IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
}

// Random-access read: up to `n` bytes at absolute offset `off`.
@ file_read_at File f i off i n → !( Vec u ) IoErr {
    : !i IoErr sr ( file_seek f off FS_SEEK_SET )
    ?? sr {
        T _ → {}
        F e → { ^ @ !( Vec u ) IoErr { F e } }
    }
    ^ ( file_read_chunk f n )
}

// ── Rename / copy / tempfile (B6) ──────────────────────────────────

// The runtime maps POSIX rename and Windows replace-in-place to one atomic
// publication boundary. It never unlinks the old destination before success.
& `c` @ nurl_fs_rename in s oldp in s newp → i32

& `c` @ nurl_fs_tempdir *u template → i32

// libc mkstemp(3): the template's trailing "XXXXXX" is replaced in
// place with a unique suffix; creates the file 0600 and returns an
// open fd (or -1). We close the fd and hand back the path — callers
// write through the normal write_file* helpers.
& `c` @ mkstemp *u template → i32

// Rename / move `from` to `to`, atomically replacing an existing file on
// the same filesystem. Cross-device and platform sharing restrictions fail
// without removing `to`; callers may retain or remove their staged source.
@ fs_rename s from s to → !v IoErr {
    ? == # i32 0 ( nurl_fs_rename from to ) { ^ @ !v IoErr { T 0 } } {}
    ^ @ !v IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
}

// Copy `src` to `dst` (truncating / creating `dst`). Streams in 64 KiB
// chunks through libc stdio so arbitrarily large files copy in bounded
// memory — never slurps the whole file. Does NOT preserve mode/mtime
// (a plain content copy); layer chmod on top if needed. `dst` is emptied for
// what can be copied only: a directory as `src` is an error, and so is the file
// itself, by whatever name (a hard link, a symlink): AlreadyExists.
@ fs_copy_file s src s dst → !v IoErr {
    : FileStat st \ ( fs_stat src )
    ? ( stat_is_dir st ) { ^ @ !v IoErr { F @ IoErr { Other } } } {}
    ? && ( stat_is_file st ) ?? ( fs_stat dst ) { T there → ( stat_same st there ) F _ → F } { ^ @ !v IoErr { F @ IoErr { AlreadyExists } } } {}
    : s rf # s ( __fs_fopen src `rb` )
    ? == # i rf 0 { ^ @ !v IoErr { F ( _io_err_of_kind ( errno_kind ) ) } } {}
    : s wf # s ( __fs_fopen dst `wb` )
    ? == # i wf 0 {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        : i32 _rc ( fclose rf )
        ^ @ !v IoErr { F e }
    } {}
    : i chunk 65536
    : ( Vec u ) buf ( vec_with_cap [u] chunk )
    : *u dp ( vec_data [u] buf )
    : ~ b ok T
    : ~ IoErr error @ IoErr { ReadFailed }
    : ~ b going T
    ~ & going ok {
        : i got ( fread # s dp 1 chunk rf )
        ? != # i32 0 ( ferror rf ) { = ok F } {}
        ? & ok > got 0 {
            : i put ( fwrite # s dp 1 got wf )
            ? != put got { = ok F = error @ IoErr { WriteFailed } } {}
        } {}
        ? < got chunk { = going F } {}
    }
    // fclose flushes buffered writes; success from fwrite alone does not
    // mean a complete copy (e.g. a full device can fail only at close).
    : i32 wc ( fclose wf )
    ? & ok != wc # i32 0 { = ok F = error @ IoErr { WriteFailed } } {}
    : i32 rc ( fclose rf )
    ? & ok != rc # i32 0 { = ok F = error @ IoErr { ReadFailed } } {}
    ? ok { ^ @ !v IoErr { T 0 } }
    { ^ @ !v IoErr { F error } }
}

// Where fs_tempfile and fs_tempdir create: `dir`, or, when it is empty,
// the platform's temp directory (env_temp_dir), as Go's os.MkdirTemp("",
// p) and Python's tempfile.mkstemp() do. Pass `.` for the current
// directory. (An empty `dir` used to mean the current directory: scratch
// files landed in a checkout, a home directory, or a service's
// C:\Windows\System32, agora #322.)
@ __fs_temp_parent s dir → String {
    ? == 0 ( nurl_str_len dir ) { ^ ( env_temp_dir ) } {}
    ^ ( string_from dir )
}

// Create a fresh, uniquely-named empty file under `dir` whose name
// begins with `prefix`, and return its path (owned String). `dir` "" is
// the platform's temp directory (env_temp_dir); `.` is the current
// directory. The file exists (0600) and is empty on return; the caller
// writes through write_file / append_file. Uses mkstemp, so the name
// cannot collide with a concurrent caller.
@ fs_tempfile s dir s prefix → !String IoErr {
    : String d ( __fs_temp_parent dir )
    : String tmpl ( string_with_cap + + ( string_len d ) ( nurl_str_len prefix ) 10 )
    ( string_push_str tmpl ( string_data d ) )
    // No second separator after a root `dir`: `//tmp.XXXXXX` is a
    // different path on some systems and an unopenable one on a
    // filesystem driver that walks components itself.
    ? ! ( string_ends_with tmpl `/` ) { ( string_push_char tmpl 47 ) } {}
    ( string_push_str tmpl prefix )
    ( string_push_str tmpl `XXXXXX` )
    : i32 fd ( mkstemp ( string_data tmpl ) )
    ? < # i fd 0 {
        ^ @ !String IoErr { F ( _io_err_of_kind ( errno_kind ) ) }
    } {}
    : i _c ( close # i fd )
    ^ @ !String IoErr { T tmpl }  // mkstemp filled XXXXXX in place
}

// Replace `path` with `content` as a file only its owner can read, for
// secrets (a registry token, a private key). The content goes into a fresh
// mkstemp file beside `path` — created 0600, so there is no moment when it
// is readable by others, as there is between write_file and a following
// chmod — and is then renamed over `path` (atomic on POSIX; MoveFileEx
// REPLACE_EXISTING on Windows, where the file takes the directory's ACL —
// under the user profile, owner-only). A reader sees the old file or the
// new one, never a torn write. On failure the staged file is removed and
// `path` is untouched.
@ write_file_private s path s content → !v IoErr {
    : String dir ( path_dirname path )
    : String base ( path_basename path )
    ( string_push_str base `.` )
    : String tmp ?? ( fs_tempfile ( string_data dir ) ( string_data base ) ) {
        T t → t
        F e → { ^ @ !v IoErr { F e } }
    }
    ?? ( write_file ( string_data tmp ) content ) {
        T _ → {}
        F e → {
            : !v IoErr _d ( file_delete ( string_data tmp ) )
            ^ @ !v IoErr { F e }
        }
    }
    ?? ( fs_rename ( string_data tmp ) path ) {
        T _ → {}
        F e → {
            : !v IoErr _d2 ( file_delete ( string_data tmp ) )
            ^ @ !v IoErr { F e }
        }
    }
    ^ @ !v IoErr { T 0 }
}

// Exclusively create a uniquely named directory under `dir` ("" is the
// platform's temp directory, env_temp_dir; `.` the current directory).
// It is its owner's alone from the start: mode 0700 on POSIX; on Windows an
// ACL that admits the current user and SYSTEM and inherits nothing, which what
// is made in it gets too.
// The owned path is returned only after creation succeeds. No temporary
// file is unlinked to make room, so another process cannot claim the path
// between allocation and mkdir. Remove the tree with dir_remove_all.
@ fs_tempdir s dir s prefix → !String IoErr {
    : String d ( __fs_temp_parent dir )
    : String tmpl ( string_with_cap + + ( string_len d ) ( nurl_str_len prefix ) 10 )
    ( string_push_str tmpl ( string_data d ) )
    ? ! ( string_ends_with tmpl `/` ) { ( string_push_char tmpl 47 ) } {}
    ( string_push_str tmpl prefix )
    ( string_push_str tmpl `XXXXXX` )
    ? != # i32 0 ( nurl_fs_tempdir ( string_data tmpl ) ) {
        : IoErr e ( _io_err_of_kind ( errno_kind ) )
        ^ @ !String IoErr { F e }
    } {}
    ^ @ !String IoErr { T tmpl }
}

// ── Glob (B7) ──────────────────────────────────────────────────────
//
// fs_glob expands a shell-style path pattern against the filesystem:
//   *        any run of characters within one path segment (not '/')
//   ?        exactly one character (not '/')
//   [abc]    a character class; [a-z] ranges; [!...] / [^...] negation
//   **       (as a whole segment) zero or more directory levels
//
// A leading-dot name is matched only by a pattern segment that itself
// starts with '.' (the usual "glob hides dotfiles" rule). The pattern
// may be absolute ("/etc/*.conf") or relative ("src/**/*.nu"); relative
// results keep the pattern's own leading form. Returns an OWNED
// Vec[String] of matching paths, unsorted (sort_by cmp_string for a
// stable order). A pattern with no metacharacters yields the path iff
// it exists.

// Match one path SEGMENT `name` against glob segment `pat` (no '/').
@ __fnmatch_seg s pat s name → b {
    : i pn ( nurl_str_len pat )
    : i nn ( nurl_str_len name )
    // Dotfile rule: '*'/'?'/'[' never match a leading '.'.
    ? & > nn 0 == ( nurl_str_at name nn 0 ) 46 {
        ? & > pn 0 != ( nurl_str_at pat pn 0 ) 46 { ^ F } {}
    } {}
    ^ ( __fnmatch pat pn name nn )
}

// ── Matching a name against a pattern ───────────────────────────────
//
// The matcher `fs_glob` drives, on its own — because the question "does
// this name match `*.log`?" comes up without a directory to walk, and
// re-implementing `*` / `?` / `[a-z]` per caller is how two of them end
// up disagreeing about `[!x]`.
//
// Two rules, and the difference matters:
//
//   ( fs_match `*.log` name )       fnmatch(3): `*` matches ANY name,
//                                   including one starting with a dot.
//                                   This is `find -name`'s rule.
//   ( fs_match_glob `*.log` name )  the shell's rule: `*`, `?` and `[`
//                                   never match a leading `.`, so a
//                                   pattern must spell the dot to see a
//                                   hidden file. This is what `fs_glob`
//                                   uses per path segment.
//
// Neither treats `/` specially — they match one NAME, not a path. A
// pattern with no metacharacter is a plain equality test.

@ fs_match s pattern s name → b {
    ^ ( __fnmatch pattern ( nurl_str_len pattern ) name ( nurl_str_len name ) )
}

@ fs_match_glob s pattern s name → b {
    ^ ( __fnmatch_seg pattern name )
}

// The whole of `name` against the whole of `pat`. Between two stars stands a
// run of bytes, and of all the places it fits, the first leaves the most to
// what follows: a mismatch goes back to the last star, never to one before
// it. At most a pass over the run for each byte of the name, whatever the
// number of stars.
@ __fnmatch s pat i pn s name i nn → b {
    : ~ i p 0
    : ~ i k 0
    : ~ i star -1  // where the last star's run begins in `pat`
    : ~ i from 0  // …and where it is tried in `name`
    ~ T {
        ? & < p pn == ( nurl_str_at pat pn p ) 42 {
            ~ & < p pn == ( nurl_str_at pat pn p ) 42 { = p + p 1 }
            ? >= p pn { ^ T } {}  // trailing '*' matches the rest
            = star p
            = from k
        } {
            : i next ? | >= p pn >= k nn -1 ( __fnmatch_one pat p pn ( nurl_str_at name nn k ) )
            ? >= next 0 {
                = p next
                = k + k 1
            } {
                // (The name used up with some of the run left: from any later
                // place there is less of it still.)
                ? >= k nn { ^ >= p pn } {}
                ? < star 0 { ^ F } {}
                = from + from 1
                = p star
                = k from
            }
        }
    }
    ^ F
}

// Byte `c` against what stands at pat[p], no star: the index after it on a
// match, -1 otherwise.
@ __fnmatch_one s pat i p i pn i c → i {
    : i pc ( nurl_str_at pat pn p )
    ? == pc 63 { ^ + p 1 } {}
    ? == pc 91 {
        : ~ b hit F
        : i e ( __fnmatch_class pat + p 1 pn c hit )
        ^ ? hit e -1
    } {}
    ^ ? == pc c + p 1 -1
}

// A '[...]' class beginning at pat[start] (just past the '['), asked for byte
// `c`: `hit` says whether it holds. The index just past the closing ']', or
// -1 where there is none; such a pattern matches nothing.
@ __fnmatch_class s pat i start i pn i c inout b hit → i {
    : ~ i p start
    : ~ b neg F
    ? & < p pn | == ( nurl_str_at pat pn p ) 33 == ( nurl_str_at pat pn p ) 94 {
        = neg T = p + p 1
    } {}
    : ~ b in_it F
    : ~ i first p
    ~ & < p pn ! & > p first == ( nurl_str_at pat pn p ) 93 {
        : i lo ( nurl_str_at pat pn p )
        // range "a-z" when a '-' with a following non-']' char
        ? & & < + p 2 pn == ( nurl_str_at pat pn + p 1 ) 45 != ( nurl_str_at pat pn + p 2 ) 93 {
            : i hi ( nurl_str_at pat pn + p 2 )
            ? & >= c lo <= c hi { = in_it T } {}
            = p + p 3
        } {
            ? == c lo { = in_it T } {}
            = p + p 1
        }
    }
    ? & < p pn == ( nurl_str_at pat pn p ) 93 {} { ^ -1 }  // unterminated class
    = hit ? neg ! in_it in_it
    ^ + p 1
}

// ── How much of a text a pattern takes ──────────────────────────────
//
// The length of the beginning of `text` that `pattern` matches, by
// `fs_match`'s rules: the shortest such beginning or the longest, -1 when
// there is none. A shell's `${x#p}` and `${x##p}` cut that much off.
@ fs_match_prefix s pattern s text b longest → i {
    : i pn ( nurl_str_len pattern )
    : i nn ( nurl_str_len text )
    : ( Vec i ) runs ( __glob_runs pattern pn )
    : i last - / ( vec_len [i] runs ) 3 1
    ? < last 0 { ^ -1 } {}
    // The first run stands at the beginning; each one between two stars at the
    // first place it fits after the one before; the last says how far it goes.
    : ~ i at_ ( vec_at [i] runs 2 )
    ? | > at_ nn < ( __glob_place pattern pn runs 0 text 0 at_ F ) 0 { ^ -1 } {}
    : ~ i r 1
    ~ <= r last {
        : i j ( __glob_place pattern pn runs r text at_ nn & longest == r last )
        ? < j 0 { ^ -1 } {}
        = at_ + j ( vec_at [i] runs + * r 3 2 )
        = r + r 1
    }
    ^ at_
}

// The same of the end of `text`: `${x%p}` and `${x%%p}`.
@ fs_match_suffix s pattern s text b longest → i {
    : i pn ( nurl_str_len pattern )
    : i nn ( nurl_str_len text )
    : ( Vec i ) runs ( __glob_runs pattern pn )
    : i last - / ( vec_len [i] runs ) 3 1
    ? < last 0 { ^ -1 } {}
    : ~ i at_ - nn ( vec_at [i] runs + * last 3 2 )
    ? | < at_ 0 < ( __glob_place pattern pn runs last text at_ nn F ) 0 { ^ -1 } {}
    : ~ i r - last 1
    ~ >= r 0 {
        : i j ( __glob_place pattern pn runs r text 0 at_ ! & longest == r 0 )
        ? < j 0 { ^ -1 } {}
        = at_ j
        = r - r 1
    }
    ^ - nn at_
}

// The runs of `pat` between its stars: for each its beginning, its end and
// how many bytes it matches. Always one more than there are stars side by
// side; none for a pattern with a class that does not end.
@ __glob_runs s pat i pn → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ~ i p 0
    : ~ i from 0
    : ~ i n 0
    : ~ b _hit F
    ~ < p pn {
        : i c ( nurl_str_at pat pn p )
        ? == c 42 {
            ( vec_push [i] out from ) ( vec_push [i] out p ) ( vec_push [i] out n )
            ~ & < p pn == ( nurl_str_at pat pn p ) 42 { = p + p 1 }
            = from p
            = n 0
        } {
            = p ? == c 91 ( __fnmatch_class pat + p 1 pn 0 _hit ) + p 1
            ? < p 0 { ( vec_clear [i] out ) ^ out } {}
            = n + n 1
        }
    }
    ( vec_push [i] out from ) ( vec_push [i] out pn ) ( vec_push [i] out n )
    ^ out
}

// The first place in text[lo..hi) where run `r` fits, or the last; -1: none.
@ __glob_place s pat i pn ( Vec i ) runs i r s text i lo i hi b from_end → i {
    : i a ( vec_at [i] runs * r 3 )
    : i b_ ( vec_at [i] runs + * r 3 1 )
    : i top - hi ( vec_at [i] runs + * r 3 2 )
    : i nn ( nurl_str_len text )
    : ~ i j ? from_end top lo
    ~ & >= j lo <= j top {
        : ~ i p a
        : ~ i k j
        ~ & >= p 0 < p b_ {
            = p ( __fnmatch_one pat p pn ( nurl_str_at text nn k ) )
            = k + k 1
        }
        ? >= p 0 { ^ j } {}
        = j ? from_end - j 1 + j 1
    }
    ^ -1
}

// True iff `seg` contains a glob metacharacter (* ? [).
@ __glob_has_meta s seg → b {
    : i n ( nurl_str_len seg )
    : ~ i k 0
    ~ < k n {
        : i c ( nurl_str_at seg n k )
        ? | | == c 42 == c 63 == c 91 { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Join `base` + '/' + `name` (base "" → just name; base "/" → "/name").
@ _glob_join s base s name → String {
    : i bn ( nurl_str_len base )
    : String out ( string_with_cap + + bn ( nurl_str_len name ) 2 )
    ? > bn 0 {
        ( string_push_str out base )
        ? != ( nurl_str_at base bn - bn 1 ) 47 { ( string_push_char out 47 ) } {}
    } {}
    ( string_push_str out name )
    ^ out
}

// Append every entry of directory `base` whose name matches `seg` to
// `acc`, as joined paths. `base` "" means the current directory. When
// `dirs_only` is true, keep only entries that are themselves
// directories (used for intermediate path segments).
@ __glob_expand_seg ( Vec String ) acc s base s seg b dirs_only → v {
    : s listdir ? == 0 ( nurl_str_len base ) `.` base
    : !( Vec String ) IoErr lr ( dir_list listdir )
    ?? lr {
        T entries → {
            : i ne ( vec_len [String] entries )
            : ~ i k 0
            ~ < k ne {
                : ?String eo ( vec_get [String] entries k )
                ?? eo {
                    T name → {
                        ? ( __fnmatch_seg seg ( string_data name ) ) {
                            : String full ( _glob_join base ( string_data name ) )
                            ? dirs_only {
                                ? == 2 ( nurl_path_type_follow ( string_data full ) )
                                { ( vec_push [String] acc full ) }
                                {}
                            } {
                                ( vec_push [String] acc full )
                            }
                        } {}
                    }
                    F _ → {}
                }
                = k + k 1
            }
        }
        F _ → {}  // unreadable dir → no matches from it
    }
}

// Collect `base` itself plus every descendant directory of `base`
// (recursive), for '**'. Pushes owned paths into `acc`.
@ __glob_walk_dirs ( Vec String ) acc s base → v {
    : s self ? == 0 ( nurl_str_len base ) `.` base
    ( vec_push [String] acc ( string_from base ) )
    : !( Vec String ) IoErr lr ( dir_list self )
    ?? lr {
        T entries → {
            : i ne ( vec_len [String] entries )
            : ~ i k 0
            ~ < k ne {
                : ?String eo ( vec_get [String] entries k )
                ?? eo {
                    T name → {
                        // '**' does not descend into dotfile dirs.
                        ? != ( nurl_str_get ( string_data name ) 0 ) 46 {
                            : String full ( _glob_join base ( string_data name ) )
                            ? == 2 ( nurl_path_type_follow ( string_data full ) )
                            { ( __glob_walk_dirs acc ( string_data full ) ) } {}
                        } {}
                    }
                    F _ → {}
                }
                = k + k 1
            }
        }
        F _ → {}
    }
}

// Split `pattern` into '/'-separated segments (owned Strings). A leading
// '/' yields a leading empty segment so the driver can seed an absolute
// base. Trailing/duplicate slashes collapse to empty segments which the
// driver skips.
@ __glob_split s pattern → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ( nurl_str_len pattern )
    : ~ i start 0
    : ~ i k 0
    ~ <= k n {
        ? | == k n == ( nurl_str_at pattern n k ) 47 {
            : String seg ( string_with_cap + - k start 1 )
            : ~ i j start
            ~ < j k { ( string_push_char seg ( nurl_str_at pattern n j ) ) = j + j 1 }
            ( vec_push [String] out seg )
            = start + k 1
        } {}
        = k + k 1
    }
    ^ out
}

@ fs_glob s pattern → !( Vec String ) IoErr {
    : ( Vec String ) segs ( __glob_split pattern )
    : i nseg ( vec_len [String] segs )
    // Frontier of currently-matched base paths. Seed: "" (relative) or
    // "/" when the pattern is absolute (first segment empty).
    : ~ ( Vec String ) frontier ( vec_new [String] )
    : ~ i first_seg 0
    : b absolute ? > nseg 0 {
        : ?String s0 ( vec_get [String] segs 0 )
        ?? s0 { T s → == 0 ( nurl_str_len ( string_data s ) ) F _ → F }
    } F
    ? absolute {
        ( vec_push [String] frontier ( string_from `/` ) )
        = first_seg 1
    } {
        ( vec_push [String] frontier ( string_from `` ) )
    }
    : ~ i si first_seg
    ~ < si nseg {
        : ?String seo ( vec_get [String] segs si )
        : s seg ?? seo { T s → ( string_data s ) F _ → `` }
        : b is_last == si - nseg 1
        // skip empty segments (collapsed slashes)
        ? == 0 ( nurl_str_len seg ) { = si + si 1 } {
            : ( Vec String ) next ( vec_new [String] )
            : i nf ( vec_len [String] frontier )
            : ~ i fi 0
            ~ < fi nf {
                : ?String bo ( vec_get [String] frontier fi )
                : s base ?? bo { T b → ( string_data b ) F _ → `` }
                ? & == ( nurl_str_get seg 0 ) 42 & == ( nurl_str_get seg 1 ) 42 == ( nurl_str_len seg ) 2 {
                    // '**' — base + all descendant dirs
                    ( __glob_walk_dirs next base )
                } {
                    ? ( __glob_has_meta seg ) {
                        ( __glob_expand_seg next base seg ! is_last )
                    } {
                        // literal segment: extend if the path exists.
                        // The two tests ask different questions, so they
                        // use different classifiers. A FINAL segment only
                        // has to exist as an entry — unlinked, so a
                        // dangling symlink still matches, as glob(3) has
                        // it. An INTERMEDIATE segment has to be something
                        // we can descend, which follows links.
                        : String full ( _glob_join base seg )
                        : i ty ( nurl_path_type ( string_data full ) )
                        : i tyf ( nurl_path_type_follow ( string_data full ) )
                        ? | & is_last > ty 0 & ! is_last == tyf 2
                        { ( vec_push [String] next full ) }
                        {}
                    }
                }
                = fi + fi 1
            }
            = frontier next
            = si + si 1
        }
    }
    ^ @ !( Vec String ) IoErr { T frontier }
}
