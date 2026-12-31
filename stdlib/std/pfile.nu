// stdlib/std/pfile.nu — a file read and written at offsets, from any thread.
//
// A `File` (stdlib/std/fs.nu) is a C stream: buffered, one direction per
// handle, and with ONE position that every read and write moves. Two
// threads sharing it — or one thread reading two places in turn — have to
// seek before each access, and a seek another thread makes in between
// lands their read in the wrong place. A database page file, a log, an
// index read by many threads needs the other shape: every access names
// its own offset (pread / pwrite), nothing is buffered behind the
// program's back, and the bytes go straight between the file and the
// program's own memory — a slice of a Vec the caller owns, a page frame,
// a window of a larger buffer — with no allocation per access.
//
//   ( pfile_open path mode )          → !PFile IoErr
//        PFILE_READ   read only; the file must exist
//        PFILE_RW     read and write; the file must exist
//        PFILE_CREATE read and write; created (empty) when absent
//        PFILE_TRUNC  read and write; created, or emptied when present
//        PFILE_WRITE  write only; created (empty) when absent: a file one may
//                     write to but not read will do
//        PFILE_READ_NOWAIT  read only, and the open never waits: a FIFO
//                     with no writer or a device opens at once
//                     (O_NONBLOCK), for a caller that then checks what it
//                     opened (pfile_stat). Reads of a regular file are
//                     not affected.
//        PFILE_READ_DIRECT  read only, past the page cache (O_DIRECT on
//                     Linux and FreeBSD): the disk writes straight into
//                     the caller's memory and nothing is kept — for reads
//                     too large, or too seldom repeated, for a cache to be
//                     worth its copy. The offset, the length and the
//                     memory's address must each be a multiple of
//                     PFILE_DIRECT_ALIGN (a read that reaches the end of
//                     the file comes back short); one that is not may
//                     fail. Where the platform or the file system has no
//                     such reads the handle reads through the cache. The
//                     open waits for no writer, as PFILE_READ_NOWAIT's.
//   ( pfile_read_at f dst off )       → !i IoErr   up to slice_len dst
//                                      bytes into dst; fewer only at the
//                                      end of the file (0 there)
//   ( pfile_read_exact_at f dst off ) → !v IoErr   all of them, or
//                                      UnexpectedEof
//   ( pfile_write_at f src off )      → !v IoErr   all of src, or an error
//   ( pfile_read_vec_at f off n )     → !( Vec u ) IoErr   a fresh Vec of
//                                      up to n bytes
//   ( pfile_read_vec_into f out off n ) → !i IoErr   up to n bytes appended
//                                      to out (its spare capacity)
//   ( pfile_size f )                  → !i IoErr
//   ( pfile_set_len f n )             → !v IoErr   cut (or zero-extend)
//   ( pfile_sync f )                  → !v IoErr   data and metadata on
//                                      the device (fsync)
//   ( pfile_datasync f )              → !v IoErr   the data on the device
//                                      (fdatasync where there is one: the
//                                      write-ahead log's commit barrier)
//   ( pfile_try_lock f )              → !b IoErr   T: this handle now holds
//                                      the file's exclusive lock; F:
//                                      another holder has it (no wait)
//   ( pfile_try_hold path )           → !?PFile IoErr   the file (made
//                                      if missing) held: T (T h) this
//                                      handle holds it, T (F) another
//                                      holder has it (no wait); a hold a
//                                      child keeps on every platform
//   ( pfile_keep_in_children f )      → !b IoErr   T: a child process
//                                      started from now on holds the file,
//                                      and a lock or hold on it, too; F:
//                                      not on this platform
//
// A PFile is a shared handle over one open descriptor: every copy is the
// same file, the last one closes it, and copies may be used from any
// number of threads at once — positional reads and writes never move a
// shared position (on Windows they are ReadFile / WriteFile at an
// offset, stdlib/runtime_core.c). As on POSIX, an open file can be
// renamed or deleted (on Windows it is opened sharing delete): a
// download staged in a held, locked file is moved into place before the
// handle goes. What `pfile_read_at` fills is the slice it is handed, so
// it is a change to that storage: handing it a view a read guard or an
// Arc lends is a compile error (docs/MEMORY.md §6.5), and `pfile_write_at` only reads its slice. There is no early
// close: a descriptor closed while another thread still holds the handle
// could be reused by the next open and read there.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/core/errors.nu`
$ `stdlib/core/marker.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/std/fs.nu`

& `c` @ nurl_pread i32 fd *u buf i n i off → i

& `c` @ nurl_pwrite i32 fd in *u buf i n i off → i

& `c` @ nurl_fd_sync i32 fd → i

& `c` @ nurl_fd_datasync i32 fd → i

& `c` @ nurl_fd_truncate i32 fd i len → i

& `c` @ nurl_fd_try_lock i32 fd → i

// pfile_try_hold's open on Windows, sharing nothing: the descriptor, -2
// when another open of the file is there, -1 on an error; -3 elsewhere
// (stdlib/runtime_core.c).
& `c` @ nurl_fd_open_sole in s path → i32

// The descriptor's handle inherited by children (Windows); -3 elsewhere.
& `c` @ nurl_fd_inherit i32 fd → i

// open(2), and on Windows a CreateFileA that shares the file for delete
// too, so a held file can be renamed or deleted as on POSIX
// (stdlib/runtime_core.c).
& `c` @ nurl_fd_open in s path i32 flags i32 mode → i32

: i PFILE_READ 0
: i PFILE_RW 1
: i PFILE_CREATE 2
: i PFILE_TRUNC 3
: i PFILE_READ_NOWAIT 4
: i PFILE_READ_DIRECT 5
: i PFILE_WRITE 6

// What a direct read's offset, length and address are multiples of: a
// page, which every disk's sector divides.
: i PFILE_DIRECT_ALIGN 4096

// The descriptor: closed by the last owner. `sole`: opened sharing
// nothing (pfile_try_hold on Windows), so a child that inherits it holds
// the hold.
: PFileImpl { i fd b sole }

% Drop PFileImpl {
    @ drop PFileImpl x → v { ? >= . x fd 0 { : i32 _c ( close # i32 . x fd ) } {} }
}

: PFile { ( Shared PFileImpl ) ctl }

// Its drop closes a descriptor (stdlib/core/marker.nu).
% Resource PFile {}

// SAFETY: neither field changes once the file is open, and the descriptor is
// closed by the last owner alone. Every call names its own offset, so the kernel
// orders them. Not derived: the descriptor lies behind an address.
% Sync PFile {}

@ PFile_share PFile f → PFile { ^ @ PFile { ( shared_clone [PFileImpl] . f ctl ) } }

@ PFile_drop sink PFile f → v {}

@ __pfile_fd PFile f → i32 { ^ # i32 . ( shared_ptr [PFileImpl] . f ctl ) fd }

// The descriptor, for the stdlib's own transport layer (std/net.nu's
// tcp_sendfile hands it to sendfile(2)); the handle keeps it open.
@ _pfile_fd PFile f → i { ^ # i ( __pfile_fd f ) }

@ __pfile_err → IoErr { ^ ( _io_err_of_kind ( errno_kind ) ) }

@ pfile_open s path i mode → !PFile IoErr {
    : i rd ( posix_const `O_RDONLY` )
    : i rw ( posix_const `O_RDWR` )
    : i cr ( posix_const `O_CREAT` )
    : i tr ( posix_const `O_TRUNC` )
    : b ro | | == mode PFILE_READ == mode PFILE_READ_NOWAIT == mode PFILE_READ_DIRECT
    : ~ i flags ? ro rd ? == mode PFILE_WRITE ( posix_const `O_WRONLY` ) rw
    ? | == mode PFILE_READ_NOWAIT == mode PFILE_READ_DIRECT {
        // (-1 where there is no such flag: Windows and WASI never wait
        // on an open of a FIFO)
        : i nb ( posix_const `O_NONBLOCK` )
        ? > nb 0 { = flags | flags nb } {}
    } {}
    ? | == mode PFILE_WRITE | == mode PFILE_CREATE == mode PFILE_TRUNC { = flags | flags cr } {}
    ? == mode PFILE_TRUNC { = flags | flags tr } {}
    // (No text mode: a byte read is the byte on the disk, on Windows too.)
    : i bin ( posix_const `O_BINARY` )
    ? > bin 0 { = flags | flags bin } {}
    // Closed on exec: a child process never holds the file, nor a lock
    // taken on it (pfile_try_lock), past the handle's owner.
    : i cx ( posix_const `O_CLOEXEC` )
    ? > cx 0 { = flags | flags cx } {}
    // (a file system without direct reads refuses the flag)
    : i dr ? == mode PFILE_READ_DIRECT ( posix_const `O_DIRECT` ) -1
    : i32 fdd ? > dr 0 ( nurl_fd_open path # i32 | flags dr # i32 420 ) # i32 -1
    : i32 fd0 ? >= # i fdd 0 fdd ( nurl_fd_open path # i32 flags # i32 420 )
    ? < # i fd0 0 { ^ @ !PFile IoErr { F ( __pfile_err ) } } {}
    // Never 0, 1 or 2 (POSIX): a process started with a standard stream
    // closed gets the file there, and a child's standard streams are put
    // there (std/process dup2s its pipes over 0, 1 and 2), which would
    // close the file in a child that is to hold it, and a lock taken on
    // it (pfile_keep_in_children). It moves to the lowest free descriptor
    // from 3, still closed on exec; the open file, and so a lock, is the
    // same. (On Windows a child's streams are handles given to it, not
    // descriptors written over.)
    : ~ i fd # i fd0
    : i dupc ( posix_const `F_DUPFD_CLOEXEC` )
    ? & <= fd 2 != dupc -1 {
        : i moved ( fcntl fd dupc 3 )
        ? < moved 0 {
            : IoErr e ( __pfile_err )
            : i32 _c ( close # i32 fd )
            ^ @ !PFile IoErr { F e }
        } {}
        : i32 _c2 ( close # i32 fd )
        = fd moved
    } {}
    ^ @ !PFile IoErr { T @ PFile { ( shared_new [PFileImpl] @ PFileImpl { fd F } ) } }
}

// SAFETY: the kernel writes p[got .. n) of the view, never more than is left
// of it, and the view is borrowed for the call. A negative `off`, or one past
// what a file can have, is the kernel's to refuse; a view of nothing asks it for
// nothing.
unsafe @ pfile_read_at PFile f ( Slice u ) dst i off → !i IoErr {
    : i n ( slice_len [u] dst )
    : *u p ( slice_data [u] dst )
    : ~ i got 0
    // A short read before the end is retried (a pipe, a signal): fewer
    // bytes than asked come back only at the end of the file.
    ~ < got n {
        : i r ( nurl_pread ( __pfile_fd f ) # *u + # i p got - n got + off got )
        ? < r 0 { ^ @ !i IoErr { F ( __pfile_err ) } } {}
        ? == r 0 { break } {}
        = got + got r
    }
    ^ @ !i IoErr { T got }
}

@ pfile_read_exact_at PFile f ( Slice u ) dst i off → !v IoErr {
    : i got \ ( pfile_read_at f dst off )
    ? < got ( slice_len [u] dst ) { ^ @ !v IoErr { F @ IoErr { UnexpectedEof } } } {}
    ^ @ !v IoErr { T 0 }
}

// SAFETY: as pfile_read_at, reading the view.
unsafe @ pfile_write_at PFile f ( Slice u ) src i off → !v IoErr {
    : i n ( slice_len [u] src )
    : *u p ( slice_data [u] src )
    : ~ i put 0
    ~ < put n {
        : i w ( nurl_pwrite ( __pfile_fd f ) # *u + # i p put - n put + off put )
        ? <= w 0 { ^ @ !v IoErr { F ? == w 0 @ IoErr { WriteFailed } ( __pfile_err ) } } {}
        = put + put w
    }
    ^ @ !v IoErr { T 0 }
}

@ pfile_read_vec_at PFile f i off i n → !( Vec u ) IoErr {
    : ( Vec u ) out ( vec_zeroed [u] n )
    : i got \ ( pfile_read_at f ( slice_from_vec [u] out ) off )
    : b _t ( vec_truncate [u] out got )
    ^ @ !( Vec u ) IoErr { T out }
}

// Up to `n` bytes at `off` appended to `out` — read straight into its
// spare capacity, so a caller streaming a file through one buffer
// allocates once. Ok(how many: fewer than `n` only at the end of the
// file, 0 there).
@ pfile_read_vec_into PFile f ( Vec u ) out i off i n → !i IoErr {
    ? <= n 0 { ^ @ !i IoErr { T 0 } } {}
    ( vec_reserve [u] out n )
    : i len ( vec_len [u] out )
    : *u p ( vec_data [u] out )
    : ~ i got 0
    ~ < got n {
        : i r ( nurl_pread ( __pfile_fd f ) # *u + # i p + len got - n got + off got )
        ? < r 0 { ^ @ !i IoErr { F ( __pfile_err ) } } {}
        ? == r 0 { break } {}
        = got + got r
    }
    : b _l ( vec_set_len [u] out + len got )
    ^ @ !i IoErr { T got }
}

// The open file's metadata, read from its descriptor: what was opened,
// even if the path names another file by now (a deploy that renamed a
// new one over it).
@ pfile_stat PFile f → !FileStat IoErr { ^ ( fs_fstat # i ( __pfile_fd f ) ) }

@ pfile_size PFile f → !i IoErr {
    : FileStat st \ ( fs_fstat # i ( __pfile_fd f ) )
    ^ @ !i IoErr { T . st size }
}

@ pfile_set_len PFile f i n → !v IoErr {
    ? == 0 ( nurl_fd_truncate ( __pfile_fd f ) n ) { ^ @ !v IoErr { T 0 } } {}
    ^ @ !v IoErr { F ( __pfile_err ) }
}

@ pfile_sync PFile f → !v IoErr {
    ? == 0 ( nurl_fd_sync ( __pfile_fd f ) ) { ^ @ !v IoErr { T 0 } } {}
    ^ @ !v IoErr { F ( __pfile_err ) }
}

@ pfile_datasync PFile f → !v IoErr {
    ? == 0 ( nurl_fd_datasync ( __pfile_fd f ) ) { ^ @ !v IoErr { T 0 } } {}
    ^ @ !v IoErr { F ( __pfile_err ) }
}

// The file's exclusive lock, taken without waiting: T when this handle
// now holds it, F when another holder has it. It is how a program keeps a
// second one off files only one may write — a database directory's. The
// lock belongs to the open descriptor: it goes when the last copy of the
// handle does, and the kernel lets go of it when the process dies, killed
// or not, so a crash leaves no stale lock behind (a lock FILE, created
// and deleted, would). Two opens of one file are two holders, inside one
// process too — on a host: on the unikernel the guest is the only
// program, and every lock is granted (unikernel/boot/vfs.c). Take it
// once per handle: asked again, a handle that holds it is answered T on
// POSIX and F on Windows, whose byte-range locks do not stack.
@ pfile_try_lock PFile f → !b IoErr {
    : i r ( nurl_fd_try_lock ( __pfile_fd f ) )
    ? == r 0 { ^ @ !b IoErr { T T } } {}
    ? == r 1 { ^ @ !b IoErr { T F } } {}
    ^ @ !b IoErr { F ( __pfile_err ) }
}

// The file at `path` held, without waiting: made if missing (opened to
// read where this process may not write it), T (T h) when the handle `h`
// now holds it, T (F) when another holder has it, F e when the file
// cannot be opened or held. A hold is pfile_try_lock's lock where that is
// the open file's (POSIX: flock(2) on the descriptor). On Windows, where
// a LockFileEx lock goes with the process that took it, the file is
// opened sharing nothing instead: no other open of it succeeds while any
// handle to this one lives. Either way the hold is the open file's, so
// pfile_keep_in_children hands it to children on every platform: a hold
// kept around a child's run lasts until the child (and every child it
// handed it on to) ends, even when this process is killed first. Where
// the file cannot be created it is opened to read, and the error given
// is the create's.
@ pfile_try_hold s path → !?PFile IoErr {
    : i32 w ( nurl_fd_open_sole path )
    ? == # i w -2 { ^ @ !?PFile IoErr { T @ ?PFile { F } } } {}
    ? >= # i w 0 { ^ @ !?PFile IoErr { T @ ?PFile { T @ PFile { ( shared_new [PFileImpl] @ PFileImpl { # i w T } ) } } } } {}
    ? != # i w -3 { ^ @ !?PFile IoErr { F ( __pfile_err ) } } {}
    : !PFile IoErr lo ?? ( pfile_open path PFILE_CREATE ) {
        T h → @ !PFile IoErr { T h }
        F e → {
            ?? ( pfile_open path PFILE_READ ) {
                T h → @ !PFile IoErr { T h }
                F _ → @ !PFile IoErr { F e }
            }
        }
    }
    ?? lo {
        F e → { ^ @ !?PFile IoErr { F e } }
        T f → {
            ?? ( pfile_try_lock f ) {
                T got → {
                    ? got { ^ @ !?PFile IoErr { T @ ?PFile { T f } } } {}
                    ^ @ !?PFile IoErr { T @ ?PFile { F } }
                }
                F e → { ^ @ !?PFile IoErr { F e } }
            }
        }
    }
}

// The file held by every child process started from now on (std/process
// forks and execs; the child keeps each descriptor exec does not close),
// and with it the lock this handle took (pfile_try_lock): an flock
// belongs to the open file, not to a process, and is let go when its last
// holder closes it or ends. A lock held around a child's run so lasts as
// long as the child, even when the process that took it is killed first.
// Every child started while the handle lives holds it, from any thread.
// T on POSIX (the descriptor is no longer closed on exec), and on Windows
// for a hold (pfile_try_hold: its handle is inherited, the runtime's
// CreateProcess passing a child every inheritable handle); F where a child
// cannot hold it (Windows: a LockFileEx lock, pfile_try_lock's, goes with
// the process that took it; WASI: no processes), the handle as it was.
@ pfile_keep_in_children PFile f → !b IoErr {
    : i getfd ( posix_const `F_GETFD` )
    ? == getfd -1 {
        ? ! . ( shared_ptr [PFileImpl] . f ctl ) sole { ^ @ !b IoErr { T F } } {}
        : i r ( nurl_fd_inherit ( __pfile_fd f ) )
        ? == r 0 { ^ @ !b IoErr { T T } } {}
        ? == r -3 { ^ @ !b IoErr { T F } } {}
        ^ @ !b IoErr { F ( __pfile_err ) }
    } {}
    : i fd # i ( __pfile_fd f )
    : i fl ( fcntl fd getfd 0 )
    ? == fl -1 { ^ @ !b IoErr { F ( __pfile_err ) } } {}
    : i cx ( posix_const `FD_CLOEXEC` )
    ? == -1 ( fcntl fd ( posix_const `F_SETFD` ) - fl & fl cx ) { ^ @ !b IoErr { F ( __pfile_err ) } } {}
    ^ @ !b IoErr { T T }
}
