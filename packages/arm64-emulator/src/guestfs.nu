// src/guestfs.nu — the guest filesystem: path resolution under a host
// root with read-only confinement, the guest fd table helpers, and the
// Linux struct-stat / dirent64 writers.
//
// CONFINEMENT. A guest absolute path is resolved component by component
// under the host root given with --root. Every prefix is checked with
// fs_lstat, which does NOT follow symlinks: when a component is a
// symlink, its target is read with fs_readlink and reinterpreted as a
// GUEST path (an absolute target restarts from the guest root, a
// relative one from the link's guest directory), so a link can never
// make the walk leave the root — `..` segments are normalized in guest
// space and popping above the guest root is refused (GEscape). The
// host is only ever asked about paths of the form root + normalized
// guest path, and every component below the root has been lstat-checked
// on the way. The root is read-only: nothing here ever writes to the
// host filesystem.
//
// Symlink targets are followed at most 40 times (ELOOP beyond that),
// matching the kernel's bound.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `mem.nu`
$ `machine.nu`

: | GFErr {
    GNoRoot  // no --root configured          → ENOENT
    GNotFound  // a component does not exist    → ENOENT
    GNotDir  // a component is not a directory → ENOTDIR
    GLoop  // more than 40 symlinks         → ELOOP
    GIsDir  // what may only be a directory, where a file is to be made
    GEscape  // `..` above the guest root     → EACCES
    GIo  // a host read/readlink failed   → EIO
    GEfault  // a bad guest buffer            → EFAULT
    GNameTooLong  // a guest path over 4096 bytes → ENAMETOOLONG
    GBad  // a bad dirfd                   → EBADF
    GInvalid  // a bad argument                → EINVAL
}

@ gf_errno GFErr e → i {
    ?? e {
        GNoRoot → { ^ 2 }
        GNotFound → { ^ 2 }
        GNotDir → { ^ 20 }
        GLoop → { ^ 40 }
        GIsDir → { ^ 21 }
        GEscape → { ^ 13 }
        GIo → { ^ 5 }
        GEfault → { ^ 14 }
        GNameTooLong → { ^ 36 }
        GBad → { ^ 9 }
        GInvalid → { ^ 22 }
    }
}

@ gf_err GFErr e → !String GFErr {
    ^ @ !String GFErr { F e }
}

// A resolved path: the host path to operate on and the normalized
// guest absolute path (kept for dir-fd-relative lookups and chdir).
: GFPath {
    String host
    String guest
}

@ gf_is_abs String p → b {
    ^ & > ( string_len p ) 0 == ( string_get p 0 ) 47
}

// host = root + (`/` + cur when cur is non-empty) + `/` + seg.
@ gf_host_join String root String cur String seg → String {
    : String h ( string_clone root )
    ? > ( string_len cur ) 0 {
        ( string_push_char h 47 )
        ( string_push_str h ( string_data cur ) )
    } {}
    ( string_push_char h 47 )
    ( string_push_str h ( string_data seg ) )
    ^ h
}

// host = root + guestdir + (`/` unless guestdir is `/`) + name, for
// guestdir an absolute guest path (used for dir entry lookups).
@ gf_host_join_abs s root String guestdir String name → String {
    : String h ( string_from root )
    ( string_push_str h ( string_data guestdir ) )
    ? != ( string_len guestdir ) 1 { ( string_push_char h 47 ) } {}
    ( string_push_str h ( string_data name ) )
    ^ h
}

// guest = `/` + cur + `/` + seg (cur without a leading slash; empty
// cur means the guest root).
@ gf_guest_join String cur String seg → String {
    : String g ( string_from `/` )
    ? > ( string_len cur ) 0 {
        ( string_push_str g ( string_data cur ) )
        ( string_push_char g 47 )
    } {}
    ( string_push_str g ( string_data seg ) )
    ^ g
}

// cur + `/` + seg for descending one component (cur empty → seg).
@ gf_descend String cur String seg → String {
    ? == ( string_len cur ) 0 { ^ ( string_clone seg ) } {}
    : String c ( string_clone cur )
    ( string_push_char c 47 )
    ( string_push_str c ( string_data seg ) )
    ^ c
}

// Split a guest absolute path into segments, dropping empty and `.`
// segments. `..` stays: what it goes back from may be a link, which only the
// walk can tell.
@ gf_segments String p → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ( string_len p )
    : ~ i i 0
    ~ < i n {
        : ~ i j i
        ~ & < j n != ( string_get p j ) 47 { = j + j 1 }
        ? > j i {
            : String seg ( string_from ( nurl_str_slice ( string_data p ) i - j i ) )
            ? == ( nurl_str_eq ( string_data seg ) `.` ) 0 { ( vec_push [String] out seg ) } {}
        } {}
        = i + j 1
    }
    ^ out
}

// Can this path only name a directory? It ends in `/`, `/.` or `/..`.
@ gf_wants_dir String p → b {
    : i n ( string_len p )
    ? == n 0 { ^ F } {}
    ? == ( string_get p - n 1 ) 47 { ^ T } {}
    : ~ i k - n 1
    ~ & >= k 0 == ( string_get p k ) 46 { = k - k 1 }
    ^ & & >= k 0 == ( string_get p k ) 47 <= - - n 1 k 2
}

// the directory above cur; both without a leading `/`
@ gf_parent String cur → String {
    : ~ i k - ( string_len cur ) 1
    ~ & >= k 0 != ( string_get cur k ) 47 { = k - k 1 }
    ? <= k 0 { ^ ( string_new ) } {}
    ^ ( string_from ( nurl_str_slice ( string_data cur ) 0 k ) )
}

// The base for a symlink restart: the target (absolute, or relative
// to the link's guest directory cur) with the not-yet-walked segments
// from.. appended. Built from borrows only.
@ gf_restart_base String cur String target ( Vec String ) segs i from → String {
    : String base ( string_new )
    ? ( gf_is_abs target ) {
        ( string_push_str base ( string_data target ) )
    } {
        ( string_push_char base 47 )
        ? > ( string_len cur ) 0 {
            ( string_push_str base ( string_data cur ) )
            ( string_push_char base 47 )
        } {}
        ( string_push_str base ( string_data target ) )
    }
    : i n ( vec_len [String] segs )
    : ~ i k from
    ~ < k n {
        ( string_push_char base 47 )
        ( string_push_str base ( string_data ( vec_at [String] segs k ) ) )
        = k + k 1
    }
    ^ base
}

// Resolve a guest absolute path under the machine's root. follow_final
// says whether a final symlink is followed (open/stat) or returned as
// the link itself (lstat/readlink). Answers the host path and the
// normalized guest path, or the reason resolution failed.
// The segment walk under an arbitrary host root. `allow_missing`
// lets the FINAL component not exist yet (O_CREAT in the writable
// /tmp area); intermediate components must always exist. Symlink
// targets are re-walked in guest space under the SAME area root, so
// a link inside one area can never name a host path outside it.
@ gf_resolve_area inout Machine m String hostroot String abspath b follow_final b allow_missing → !GFPath GFErr {
    ? == ( string_len hostroot ) 0 { ^ @ !GFPath GFErr { F GNoRoot } } {}
    ? ! ( gf_area_same m hostroot ) { ^ @ !GFPath GFErr { F GNotFound } } {}
    : ~ String pending ( string_clone abspath )
    // a path has one allowance, also when gf_clean has walked a part of it
    : ~ i links . m links
    = . m links 0
    = . m links_seen links
    : ~ b going T
    : ~ b linked F
    ~ going {
        : ( Vec String ) segs ( gf_segments pending )
        : b wantdir ( gf_wants_dir pending )
        : i n ( vec_len [String] segs )
        : ~ String cur ( string_from `` )
        : ~ i i 0
        : ~ b walking T
        : ~ b restart F
        ~ & walking < i n {
            : String seg ( vec_at [String] segs i )
            : b last == i - n 1
            ? ( nurl_str_eq ( string_data seg ) `..` ) {
                // out of the area there is no way
                ? == ( string_len cur ) 0 { ^ @ !GFPath GFErr { F GEscape } } {}
                = cur ( gf_parent cur )
                = i + i 1
            } {
                : String host_try ( gf_host_join hostroot cur seg )
                ? ( gf_host_hidden host_try ) { ^ @ !GFPath GFErr { F GNotFound } } {}
                ?? ( fs_lstat ( string_data host_try ) ) {
                    F e → {
                        // the final component may be about to be
                        // created (O_CREAT); anything else is ENOENT
                        ? & & last allow_missing | ! wantdir ! linked {
                            ^ @ !GFPath GFErr { T @ GFPath { host_try ( gf_guest_join cur seg ) } }
                        } {}
                        ^ @ !GFPath GFErr { F ? & last allow_missing GIsDir GNotFound }
                    }
                    T st → {
                        // mounted somewhere else it is the same
                        ? ( gf_dev_hidden m st host_try ) { ^ @ !GFPath GFErr { F GNotFound } } {}
                        ? & ( stat_is_symlink st ) | | ! last follow_final wantdir {
                            = links + links 1
                            = linked last
                            = . m links_seen links
                            ? > links 40 { ^ @ !GFPath GFErr { F GLoop } } {}
                            ?? ( fs_readlink ( string_data host_try ) ) {
                                F e → { ^ @ !GFPath GFErr { F GIo } }
                                T target → {
                                    = pending ( gf_restart_base cur target segs + i 1 )
                                    ? wantdir { ( string_push_char pending 47 ) } {}
                                    = restart T
                                    = walking F
                                }
                            }
                        } {
                            ? & | ! last wantdir ! ( stat_is_dir st ) { ^ @ !GFPath GFErr { F GNotDir } } {}
                            ? last {
                                ^ @ !GFPath GFErr { T @ GFPath { host_try ( gf_guest_join cur seg ) } }
                            } {}
                            = cur ( gf_descend cur seg )
                            = i + i 1
                        }
                    }
                }
            }
        }
        ? ! restart {
            // a directory the walk has been in: the area's root, or what
            // a last `..` went back to
            : String host ( string_clone hostroot )
            ? > ( string_len cur ) 0 {
                ( string_push_char host 47 )
                ( string_push_str host ( string_data cur ) )
            } {}
            ?? ( fs_lstat ( string_data host ) ) {
                F e → { ^ @ !GFPath GFErr { F GNotFound } }
                T st → {
                    ? ! ( stat_is_dir st ) { ^ @ !GFPath GFErr { F GNotDir } } {}
                    : String guest ( string_from `/` )
                    ( string_push_str guest ( string_data cur ) )
                    ^ @ !GFPath GFErr { T @ GFPath { host guest } }
                }
            }
        } {}
    }
    ^ @ !GFPath GFErr { F GLoop }
}

@ gf_resolve inout Machine m String abspath b follow_final → !GFPath GFErr {
    ^ ( gf_resolve_area m . m root abspath follow_final F )
}

// ── the writable /tmp area (the process model) ─────────────────────
// --tmp DIR maps the guest /tmp to a host directory, read-write and
// confined exactly like the root: the same segment walk, the same
// lstat-per-component and symlink checks, `..` normalized in guest
// space. Nothing outside DIR is ever named.

// Is this absolute guest path inside the /tmp area?
@ gf_in_tmp inout Machine m String abs → b {
    ? == ( string_len . m tmp ) 0 { ^ F } {}
    ? ( nurl_str_eq ( string_data abs ) `/tmp` ) { ^ T } {}
    : i n ( string_len abs )
    ? < n 5 { ^ F } {}
    ^ & & & & == ( string_get abs 0 ) 47 == ( string_get abs 1 ) 116 == ( string_get abs 2 ) 109 == ( string_get abs 3 ) 112 == ( string_get abs 4 ) 47
}

// The path inside the area: "/tmp/x" → "/x", "/tmp" → "/".
@ gf_tmp_rel String abs → String {
    : i n ( string_len abs )
    ? == n 4 { ^ ( string_from `/` ) } {}
    ^ ( string_from ( nurl_str_slice ( string_data abs ) 4 - n 4 ) )
}

// ── the writable $HOME area ────────────────────────────────
// --home DIR maps the guest $HOME to a host directory, writable and
// confined exactly like --tmp: the same segment walk, the same
// lstat-per-component and symlink re-walk checks, `..` normalized in
// guest space. The guest home is the CANONICAL path /home/guest (not
// whatever the host env says): when --home is set the initial env
// rewrites HOME to /home/guest (main.nu env_for_guest), so the guest
// view is deterministic and no host path leaks into the guest env.
// The qemu reference runs with HOME=/home/guest to match.

// The canonical guest home path.
@ gf_home_path → String {
    ^ ( string_from `/home/guest` )
}

// Is this absolute guest path inside the home area?
@ gf_in_home inout Machine m String abs → b {
    ? == ( string_len . m home ) 0 { ^ F } {}
    : i n ( string_len abs )
    ? == n 11 { ^ != ( nurl_str_eq ( string_data abs ) `/home/guest` ) 0 } {}
    ? <= n 11 { ^ F } {}
    ^ & == ( string_get abs 11 ) 47 != ( nurl_str_eq ( nurl_str_slice ( string_data abs ) 0 11 ) `/home/guest` ) 0
}

// The path inside the area: "/home/guest/x" → "/x", "/home/guest" → "/".
@ gf_home_rel String abs → String {
    : i n ( string_len abs )
    ? == n 11 { ^ ( string_from `/` ) } {}
    ^ ( string_from ( nurl_str_slice ( string_data abs ) 11 - n 11 ) )
}

// Is this absolute guest path inside ANY writable area (/tmp or $HOME)?
@ gf_in_writable inout Machine m String abs → b {
    ^ | ( gf_in_tmp m abs ) ( gf_in_home m abs )
}

// The host root of the writable area containing abs (empty when abs
// is in no writable area).
@ gf_writable_root inout Machine m String abs → String {
    ? ( gf_in_tmp m abs ) { ^ ( string_clone . m tmp ) } {}
    ? ( gf_in_home m abs ) { ^ ( string_clone . m home ) } {}
    ^ ( string_from `` )
}

// The path inside the writable area containing abs (strips the
// area's guest prefix).
@ gf_writable_rel inout Machine m String abs → String {
    ? ( gf_in_tmp m abs ) { ^ ( gf_tmp_rel abs ) } {}
    ^ ( gf_home_rel abs )
}

// the guest path of what an area calls `inner`
@ gf_in_area s area String inner → String {
    : String out ( string_from area )
    ? > ( string_len inner ) 1 { ( string_push_str out ( string_data inner ) ) } {}
    ^ out
}

// the writable area's directory a host path of it lies in
@ gf_host_area Machine m String host → String {
    : b tmp ( gf_host_below host . m tmp )
    : b home ( gf_host_below host . m home )
    // one may lie in the other: the inner one it is
    ? & tmp | ! home > ( string_len . m tmp ) ( string_len . m home ) { ^ ( string_clone . m tmp ) } {}
    ^ ? home ( string_clone . m home ) ( string_new )
}

@ gf_host_below String host String dir → b {
    : i n ( string_len dir )
    ? == n 0 { ^ F } {}
    // the host's own root ends in the separator already
    ? ( nurl_str_eq ( string_data dir ) `/` ) { ^ > ( string_len host ) 1 } {}
    ? <= ( string_len host ) n { ^ F } {}
    ^ & == ( string_get host n ) 47 ( string_starts_with host ( string_data dir ) )
}

// Why the directories the guest is given cannot be used together, empty when
// they can. None may lie in one that can be written, or be one: a program could
// put a link in the place of the inner directory, and the host would follow it
// on the way to every file in there.
@ gf_dirs_clash Machine m → String {
    ? ( gf_inside . m root . m tmp ) { ^ ( string_from `--root lies inside --tmp, where the program could replace it` ) } {}
    ? ( gf_inside . m root . m home ) { ^ ( string_from `--root lies inside --home, where the program could replace it` ) } {}
    ? | ( gf_inside . m tmp . m home ) ( gf_inside . m home . m tmp ) { ^ ( string_from `--tmp and --home lie inside one another, where the program could replace one` ) } {}
    ^ ( string_new )
}

@ gf_inside String inner String outer → b {
    ? | == ( string_len inner ) 0 == ( string_len outer ) 0 { ^ F } {}
    ^ | ( string_eq inner outer ) ( gf_host_below inner outer )
}

// Is the area still the directory that was given, and one a guest may see? The
// host follows links on the way to it. Should a program manage to change that
// way, by a mount that shows one directory in two places, this finds another
// directory there.
@ gf_area_same inout Machine m String hostroot → b {
    : i at ? ( string_eq hostroot . m tmp ) 2 ? ( string_eq hostroot . m home ) 4 0
    ?? ( fs_lstat ( string_data hostroot ) ) {
        F e → { ^ F }
        T st → {
            : GStat g ( gstat_from st )
            : i ino ( vec_at [i] . m areas + at 1 )
            ? & != ino 0 | != ino . g ino != ( vec_at [i] . m areas at ) . g dev { ^ F } {}
            ^ & ! ( gf_host_hidden hostroot ) ! ( gf_dev_hidden m st hostroot )
        }
    }
}

// A filesystem that has neither blocks nor inodes to count holds no files but
// shows the kernel's state: /proc, wherever it is mounted, /sys and the like.
// Asked once for every device.
@ gf_dev_hidden inout Machine m FileStat st String host → b {
    : GStat g ( gstat_from st )
    : ~ i k 0
    ~ < k ( vec_len [i] . m devices ) {
        ? == ( vec_at [i] . m devices k ) . g dev { ^ == ( vec_at [i] . m devices + k 1 ) 1 } {}
        = k + k 2
    }
    // a link is on the device of its directory, but statfs would follow it
    ? ( stat_is_symlink st ) { ^ F } {}
    : b hidden ?? ( fs_statfs ( string_data host ) ) {
        F e → F
        T s → & == . s blocks 0 == . s files 0
    }
    ( vec_push [i] . m devices . g dev )
    ( vec_push [i] . m devices ? hidden 1 0 )
    ^ hidden
}

// What the kernel shows of the running processes, this emulator with its
// environment and memory among them, is not there for a guest, whatever
// directory it was given.
@ gf_host_hidden String host → b {
    : ~ i k 0
    ~ & < k ( string_len host ) == ( string_get host k ) 47 { = k + k 1 }
    : String rest ( string_from ( nurl_str_slice ( string_data host ) k - ( string_len host ) k ) )
    ^ | ( string_eq rest ( string_from `proc` ) ) ( string_starts_with rest `proc/` )
}

// What a host path is called in the read-only root, empty when it is not there:
// the root may hold a directory that can be written, which has two names then.
@ gf_in_root inout Machine m String host → String {
    ? ! ( gf_host_below host . m root ) { ^ ( string_new ) } {}
    : i n ? ( nurl_str_eq ( string_data . m root ) `/` ) 0 ( string_len . m root )
    : String name ( string_from ( nurl_str_slice ( string_data host ) n - ( string_len host ) n ) )
    // a writable area lies over that name: it means another directory
    ? ( gf_in_writable m name ) { ^ ( string_new ) } {}
    ^ name
}

// The area-aware resolver: guest /tmp (when --tmp is set) and guest
// $HOME /home/guest (when --home is set) resolve under their host
// dirs, everything else under .m root. The returned GFPath's guest
// field is always the full guest path.
@ gf_resolve_any inout Machine m String abs b follow_final → !GFPath GFErr {
    ? ( gf_in_tmp m abs ) {
        ?? ( gf_resolve_area m . m tmp ( gf_tmp_rel abs ) follow_final F ) {
            F e → { ^ @ !GFPath GFErr { F e } }
            T g → {
                : ~ GFPath g2 g
                = . g2 guest ( gf_in_area `/tmp` . g guest )
                ^ @ !GFPath GFErr { T g2 }
            }
        }
    } {
        ? ( gf_in_home m abs ) {
            ?? ( gf_resolve_area m . m home ( gf_home_rel abs ) follow_final F ) {
                F e → { ^ @ !GFPath GFErr { F e } }
                T g → {
                    : ~ GFPath g2 g
                    = . g2 guest ( gf_in_area `/home/guest` . g guest )
                    ^ @ !GFPath GFErr { T g2 }
                }
            }
        } {
            ^ ( gf_resolve m abs follow_final )
        }
    }
    ^ @ !GFPath GFErr { F GLoop }
}

// Make a guest path absolute against the machine's cwd.
@ gf_absolute inout Machine m String path → String {
    ? ( gf_is_abs path ) { ^ ( string_clone path ) } {}
    : String out ( string_clone . m cwd )
    ? != ( string_len . m cwd ) 1 { ( string_push_char out 47 ) } {}
    ( string_push_str out ( string_data path ) )
    ^ out
}

// The absolute guest path for `path` relative to dirfd: absolute
// paths pass through, AT_FDCWD (-100) uses the cwd, any other dirfd
// must be an open directory whose guest path is the base.
@ gf_dir_base inout Machine m i dirfd String path → !String GFErr {
    ?? ( gf_dir_base_raw m dirfd path ) {
        F e → { ^ @ !String GFErr { F e } }
        T abs → { ^ @ !String GFErr { T ( gf_clean m abs ) } }
    }
}

// The same path without empty and `.` parts, so that its beginning tells which
// area it lies in. Where `..` goes back to in the root area is looked up, for
// it may lead to another; inside a writable one it is left to the walk, which
// refuses to leave.
@ gf_clean inout Machine m String abs → String {
    : ( Vec String ) segs ( gf_segments abs )
    : ~ i links 0
    : i n ( vec_len [String] segs )
    : ~ String out ( string_new )
    : ~ i k 0
    ~ < k n {
        : String seg ( vec_at [String] segs k )
        : ~ b back & == ( nurl_str_eq ( string_data seg ) `..` ) 1 > ( string_len out ) 0
        ? & back ! ( gf_in_writable m out ) {
            = . m links links
            ?? ( gf_resolve_any m out T ) {
                F e → { = back F }
                T g → {
                    = links . m links_seen
                    : String inner ( string_from ( nurl_str_slice ( string_data . g guest ) 1 - ( string_len . g guest ) 1 ) )
                    : String up ( gf_parent inner )
                    = out ( string_new )
                    ? > ( string_len up ) 0 {
                        ( string_push_char out 47 )
                        ( string_push_str out ( string_data up ) )
                    } {}
                    // only a directory has a parent
                    ? ! ( host_is_dir . g host ) { = back F = out ( string_clone . g guest ) } {}
                    // and the root has none
                    ? == ( string_len inner ) 0 { = back F } {}
                }
            }
        } { = back F }
        ? ! back {
            ( string_push_char out 47 )
            ( string_push_str out ( string_data seg ) )
        } {}
        = k + k 1
    }
    ? | == ( string_len out ) 0 ( gf_wants_dir abs ) { ( string_push_char out 47 ) } {}
    = . m links links
    ^ out
}

@ host_is_dir String host → b {
    ^ ?? ( fs_lstat ( string_data host ) ) { T st → ( stat_is_dir st ) F e → F }
}

@ gf_dir_base_raw inout Machine m i dirfd String path → !String GFErr {
    // no name is no file; AT_EMPTY_PATH is for the callers that know it
    ? == ( string_len path ) 0 { ^ @ !String GFErr { F GNotFound } } {}
    ? ( gf_is_abs path ) { ^ @ !String GFErr { T ( string_clone path ) } } {}
    // the directory it is relative to has been removed
    ? & == dirfd -100 == ( string_len . m cwd ) 0 { ^ @ !String GFErr { F GNotFound } } {}
    ? == dirfd -100 { ^ @ !String GFErr { T ( gf_absolute m path ) } } {}
    ?? ( vec_get [GuestFd] . m fds dirfd ) {
        F → { ^ @ !String GFErr { F GBad } }
        T f → {
            ? != . f kind 2 { ^ @ !String GFErr { F GNotDir } } {}
            ? == ( string_len . f path ) 0 { ^ @ !String GFErr { F GNotFound } } {}
            : String out ( string_clone . f path )
            ? != ( string_len . f path ) 1 { ( string_push_char out 47 ) } {}
            ( string_push_str out ( string_data path ) )
            ^ @ !String GFErr { T out }
        }
    }
}

// Read a NUL-terminated string from guest memory (at most max bytes).
@ gf_read_str inout Machine m i addr i max → !String GFErr {
    : String out ( string_new )
    : ~ i k 0
    ~ < k max {
        ? ! ( mem_ok . m mem + addr k 1 ) { ^ @ !String GFErr { F GEfault } } {}
        : i c ( mem_r8 . m mem + addr k )
        ? == c 0 { ^ @ !String GFErr { T out } } {}
        ( string_push_char out c )
        = k + k 1
    }
    ^ @ !String GFErr { F GNameTooLong }
}

// ── the guest fd table ────────────────────────────────────────────

// How many descriptors a process can have, as the usual RLIMIT_NOFILE.
: i FD_LIMIT 1024

// The lowest free fd ≥ min, growing the table as needed; -1 when all are used.
@ gf_fd_alloc_from inout Machine m i min → i {
    : i n ( vec_len [GuestFd] . m fds )
    : ~ i k min
    ~ < k n {
        ?? ( vec_get [GuestFd] . m fds k ) {
            T f → { ? == . f kind 0 { ^ k } {} }
            F → {}
        }
        = k + k 1
    }
    ? >= k FD_LIMIT { ^ -1 } {}
    ~ <= ( vec_len [GuestFd] . m fds ) k {
        ( vec_push [GuestFd] . m fds ( guest_fd_new ) )
    }
    ^ k
}

@ gf_fd_alloc inout Machine m → i {
    ^ ( gf_fd_alloc_from m 0 )
}

// ── struct stat (asm-generic layout, 128 bytes) ───────────────────

// The guest st_mode: the type bits from the host file's kind plus the
// host permission bits.
@ gf_mode FileStat st → i {
    : i k ( stat_kind st )
    : ~ i type 0
    ? == k FS_KIND_FILE { = type 32768 } {}
    ? == k FS_KIND_DIR { = type 16384 } {}
    ? == k FS_KIND_SYMLINK { = type 40960 } {}
    ? == k FS_KIND_FIFO { = type 4096 } {}
    ? == k FS_KIND_CHARDEV { = type 8192 } {}
    ? == k FS_KIND_BLOCKDEV { = type 24576 } {}
    ? == k FS_KIND_SOCKET { = type 49152 } {}
    ^ | type ( stat_mode_bits st )
}

@ gstat_from FileStat st → GStat {
    ^ @ GStat {
        . st dev
        . st ino
        ( gf_mode st )
        . st nlink
        . st uid
        . st gid
        . st rdev
        . st size
        ? > . st blksize 0 . st blksize 4096
        . st blocks
        . st atime
        . st atime_ns
        . st mtime
        . st mtime_ns
        . st ctime
        . st ctime_ns
    }
}

// Write the 128-byte asm-generic struct stat at addr.
@ gf_write_stat inout Mem mem i addr GStat g → v {
    ( mem_w64 mem addr . g dev )
    ( mem_w64 mem + addr 8 . g ino )
    ( mem_w32 mem + addr 16 . g mode )
    ( mem_w32 mem + addr 20 . g nlink )
    ( mem_w32 mem + addr 24 . g uid )
    ( mem_w32 mem + addr 28 . g gid )
    ( mem_w64 mem + addr 32 . g rdev )
    ( mem_w64 mem + addr 40 0 )
    ( mem_w64 mem + addr 48 . g size )
    ( mem_w32 mem + addr 56 . g blksize )
    ( mem_w32 mem + addr 60 0 )
    ( mem_w64 mem + addr 64 . g blocks )
    ( mem_w64 mem + addr 72 . g atime )
    ( mem_w64 mem + addr 80 . g atime_ns )
    ( mem_w64 mem + addr 88 . g mtime )
    ( mem_w64 mem + addr 96 . g mtime_ns )
    ( mem_w64 mem + addr 104 . g ctime )
    ( mem_w64 mem + addr 112 . g ctime_ns )
    ( mem_w32 mem + addr 120 0 )
    ( mem_w32 mem + addr 124 0 )
}

// ── linux_dirent64 ────────────────────────────────────────────────

// reclen = align8(19 + name length + 1 NUL).
@ gf_dirent_len String name → i {
    ^ & + ( string_len name ) 27 ~ 7
}

@ gf_write_dirent inout Mem mem i addr i ino i off i dtype String name → v {
    ( mem_w64 mem addr ino )
    ( mem_w64 mem + addr 8 off )
    ( mem_w16 mem + addr 16 ( gf_dirent_len name ) )
    ( mem_w8 mem + addr 18 dtype )
    : i n ( string_len name )
    : ~ i k 0
    ~ < k n {
        ( mem_w8 mem + + addr 19 k # u ( string_get name k ) )
        = k + k 1
    }
    ( mem_w8 mem + + addr 19 n 0 )
}

// The k-th NUL-terminated name in the fd_names arena at off.
@ gf_name_at inout Machine m i off i k → String {
    : i n ( vec_len [u] . m fd_names )
    : ~ i p off
    : ~ i i 0
    ~ < i k {
        ~ & < p n != ( vec_at [u] . m fd_names p ) 0 { = p + p 1 }
        = p + p 1
        = i + i 1
    }
    : String name ( string_new )
    ~ & < p n != ( vec_at [u] . m fd_names p ) 0 {
        ( string_push_char name # i ( vec_at [u] . m fd_names p ) )
        = p + p 1
    }
    ^ name
}
