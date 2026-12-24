// src/linux_file.nu — descriptors: the standard streams, and files under
// the directories the process was given, for reading only.

$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/fs.nu`
$ `proc.nu`

// One call moves at most this many bytes, so a guest's length never becomes
// a host allocation of that size.
: i IO_CHUNK 1048576

@ fd_kind Proc p i fd → i {
    ? | < fd 0 >= fd ( vec_len [GFile] . p files ) { ^ FD_FREE } {}
    ^ . ( vec_at [GFile] . p files fd ) kind
}

@ file_open_at Proc p i fd → b { ^ == ( fd_kind p fd ) FD_FILE }

@ sys_write Proc p i fd i buf i n → i {
    : i kind ( fd_kind p fd )
    ? & != kind FD_OUT != kind FD_ERR { ^ - 0 EBADF } {}
    ? ! ( user_range p buf n ) { ^ - 0 EFAULT } {}
    ? == n 0 { ^ 0 } {}
    // up to where the program may read, a short write
    : i k ( mem_reach . p m buf ? > n IO_CHUNK IO_CHUNK n PG_R )
    : ( Vec u ) bytes ( vec_new [u] )
    ? | == k 0 ! ( mem_read . p m buf k bytes ) { ^ - 0 EFAULT } {}
    // a short write is an answer; more than there was is none
    : ( @ i i ( Vec u ) ) output . p output
    : i done ( output ? == kind FD_OUT 1 2 bytes )
    ^ ? > done k k done
}

// Read up to n bytes of a file at `off` to guest address `buf`; the count,
// or a negative error. An error after some of it is a short read, and the
// next one finds it again; but `mapping` has no next one, so there it is an
// error. It also writes to pages the guest may not.
//
// A file has as many bytes as the host says it is long. Those that Linux makes
// up as they are read, about processes above all, are 0 long and so empty here,
// wherever they are mounted: one of them is the emulator's memory.
@ file_read_into Proc p i fd i off i buf i n0 b mapping → i {
    ? < off 0 { ^ - 0 EINVAL } {}
    ?? . ( vec_at [GFile] . p files fd ) f {
        T file → {
            : i size ?? ( pfile_stat file ) { T st → . st size F _ → { ^ - 0 EIO } }
            ? >= off size { ^ 0 } {}
            : i n ? > n0 - size off - size off n0
            : ~ i done 0
            ~ < done n {
                : i k ? > - n done IO_CHUNK IO_CHUNK - n done
                : ( Vec u ) got ?? ( pfile_read_vec_at file + off done k ) {
                    T bytes → bytes
                    F _ → { ^ ? & > done 0 ! mapping done - 0 EIO }
                }
                : i len ( vec_len [u] got )
                ? == len 0 { ^ done } {}
                // up to where the program may write, a short read
                : i fits ? mapping len ( mem_reach . p m + buf done len PG_W )
                ? < fits len { ( vec_truncate [u] got fits ) } {}
                ? | == fits 0 ! ( mem_write . p m + buf done ( slice_from_vec [u] got ) mapping ) { ^ ? > done 0 done - 0 EFAULT } {}
                = done + done fits
                ? < fits len { ^ done } {}
            }
            ^ done
        }
        F _ → { ^ - 0 EBADF }
    }
}

@ sys_read Proc p i fd i buf i n → i {
    : i kind ( fd_kind p fd )
    ? & != kind FD_FILE != kind FD_IN { ^ - 0 EBADF } {}
    ? ! ( user_range p buf n ) { ^ - 0 EFAULT } {}
    ? == kind FD_FILE {
        : i pos . ( vec_at [GFile] . p files fd ) pos
        : i got ( file_read_into p fd pos buf ( once n ) F )
        ? > got 0 { ( __set_pos p fd + pos got ) } {}
        ^ got
    } {}
    ? == n 0 { ^ 0 } {}
    // nothing is taken from the stream that there is no place for
    : i most ( mem_reach . p m buf ? > n IO_CHUNK IO_CHUNK n PG_W )
    ? == most 0 { ^ - 0 EFAULT } {}
    : ( @ i i ( Vec u ) ) input . p input
    : ( Vec u ) bytes ( vec_new [u] )
    : i began ( monotonic_ns )
    : i got ( input most bytes )
    ( proc_idled p began )
    ? < got 0 { ^ got } {}
    ? > ( vec_len [u] bytes ) most { ( vec_truncate [u] bytes most ) } {}
    ( mem_write . p m buf ( slice_from_vec [u] bytes ) F )
    ^ ( vec_len [u] bytes )
}

// The stored position is all of a description that changes.
@ __set_pos Proc p i fd i pos → v {
    : ?GFile old ( vec_replace [GFile] . p files fd ( std_stream FD_FREE ) )
    ?? old { T g → { ( vec_put [GFile] . p files fd @ GFile { . g kind . g f pos } ) } F _ → {} }
}

@ sys_pread Proc p i fd i buf i n i off → i {
    ? < off 0 { ^ - 0 EINVAL } {}
    ? ! ( file_open_at p fd ) { ^ ? == ( fd_kind p fd ) FD_FREE - 0 EBADF - 0 ESPIPE } {}
    ^ ? ( user_range p buf n ) ( file_read_into p fd off buf ( once n ) F ) - 0 EFAULT
}

// readv and writev: one transfer per piece, ending at the first short one.
// All pieces are looked at before the first is moved; a length nobody could
// move is cut before that when its piece is the only one, as Linux does it.
// All together they move no more than one piece may.
@ sys_vector Proc p i fd i iov i cnt b write → i {
    : i kind ( fd_kind p fd )
    ? ? write & != kind FD_OUT != kind FD_ERR & != kind FD_IN != kind FD_FILE { ^ - 0 EBADF } {}
    ? | < cnt 0 > cnt 1024 { ^ - 0 EINVAL } {}
    : ( Vec u ) raw ( vec_new [u] )
    ? ! ( mem_read . p m iov * cnt 16 raw ) { ^ - 0 EFAULT } {}
    : ( Slice u ) f ( slice_from_vec [u] raw )
    : ( Vec i ) lens ( vec_new [i] )
    : ~ i k 0
    ~ < k cnt {
        : i len ( slice_u64_le f + * k 16 8 )
        ? < len 0 { ^ - 0 EINVAL } {}
        ( vec_push [i] lens ? == cnt 1 ( once len ) len )
        = k + k 1
    }
    : ~ i total 0
    = k 0
    ~ < k cnt {
        : i len ( vec_at [i] lens k )
        ? ! ( user_range p ( slice_u64_le f * k 16 ) len ) { ^ - 0 EFAULT } {}
        : i sum ( once + total ( once len ) )
        ( vec_put [i] lens k - sum total )
        = total sum
        = k + k 1
    }
    = total 0
    = k 0
    ~ < k cnt {
        : i base ( slice_u64_le f * k 16 )
        : i len ( vec_at [i] lens k )
        = k + k 1
        ? == len 0 { continue } {}
        : i r ? write ( sys_write p fd base len ) ( sys_read p fd base len )
        ? < r 0 { ^ ? > total 0 total r } {}
        = total + total r
        ? < r len { break } {}
    }
    ^ total
}

// SEEK_SET 0, SEEK_CUR 1, SEEK_END 2; SEEK_DATA 3 and SEEK_HOLE 4 see a file
// without holes, whose end is one
@ sys_lseek Proc p i fd i off i whence → i {
    ? == ( fd_kind p fd ) FD_FREE { ^ - 0 EBADF } {}
    ? | < whence 0 > whence 4 { ^ - 0 EINVAL } {}
    ? ! ( file_open_at p fd ) { ^ - 0 ESPIPE } {}
    : i size ?? ( stat_of p fd ) { T st → . st size F _ → { ^ - 0 EIO } }
    ? & >= whence 3 | < off 0 >= off size { ^ - 0 ENXIO } {}
    : i base ?? whence { 1 → . ( vec_at [GFile] . p files fd ) pos 2 → size 4 → - size off _ → 0 }
    ? | & > off 0 > base - 9223372036854775807 off < + base off 0 { ^ - 0 EINVAL } {}
    ( __set_pos p fd + base off )
    ^ + base off
}

@ sys_close Proc p i fd → i {
    ? == ( fd_kind p fd ) FD_FREE { ^ - 0 EBADF } {}
    ( vec_put [GFile] . p files fd ( std_stream FD_FREE ) )
    ^ 0
}

// a path of the guest's, at most 4096 bytes with its end, or an error
@ guest_path Proc p i va → !String i {
    : ( Vec u ) out ( vec_new [u] )
    : ~ i at va
    ~ < ( vec_len [u] out ) PAGE_SIZE {
        : ( Vec u ) one ( vec_new [u] )
        ? ! ( mem_read . p m at 1 one ) { ^ @ !String i { F - 0 EFAULT } } {}
        ? == # i ( vec_at [u] one 0 ) 0 { ^ @ !String i { T ( string_from_vec out ) } } {}
        ( vec_push [u] out ( vec_at [u] one 0 ) )
        = at + at 1
    }
    ^ @ !String i { F - 0 ENAMETOOLONG }
}

// Does a path of the host's lead into a directory the process was given, once
// links have been followed?
@ path_allowed Proc p s path → b {
    ^ ?? ( path_canonical ( path_new path ) ) { T c → ( roots_hold . p roots ( string_concat ( string_from ( path_str c ) ) ( string_from `/` ) ) ) F _ → F }
}

// Open what a guest calls `name`, for reading, when it lies in a directory it
// was given (names.nu). The guest hears of no file it could not read either:
// all that leads nowhere, whatever stands in the way, is ENOENT. The place is
// found first; since another file can be there a moment later, what counts is
// where the opened one is.
@ __open_allowed Proc p String name → !PFile i {
    ^ ?? ( roots_find . p roots name ) { T at → ( __open_at p at ) F _ → @ !PFile i { F - 0 ENOENT } }
}

// `at` ends in `/`, which only a directory may
@ __open_at Proc p String at → !PFile i {
    : i n ( string_len at )
    : String path ? > n 1 ( string_substr at 0 - n 1 ) ( string_clone at )
    : PFile f ?? ( pfile_open ( string_data path ) PFILE_READ_NOWAIT ) { T got → got F _ → { ^ @ !PFile i { F - 0 EACCES } } }
    ? ! ( __is_allowed p ( string_data path ) f ) { ^ @ !PFile i { F - 0 ENOENT } } {}
    ? ( __of_a_process f ) { ^ @ !PFile i { F - 0 EACCES } } {}
    ^ @ !PFile i { T f }
}

// Is it one of the host's files about processes, where Linux has them? No grant
// means those, not even one of `/`. Mounted elsewhere they read as empty.
@ __of_a_process PFile f → b {
    : FileStat own ?? ( fs_stat `/proc/self/stat` ) { T st → st F _ → { ^ F } }
    ^ ?? ( pfile_stat f ) { T st → == . st dev . own dev F _ → T }
}

// Where does a path start? 0 when it is at the root or, with AT_FDCWD (-100),
// in the working directory; else an error, for no descriptor of the guest's is
// a directory. A name that is empty leads nowhere.
@ __starts_at Proc p i dir String name → i {
    ? == ( string_len name ) 0 { ^ - 0 ENOENT } {}
    ? | == dir -100 == ( string_get name 0 ) 47 { ^ 0 } {}
    ^ ? == ( fd_kind p dir ) FD_FREE - 0 EBADF - 0 ENOTDIR
}

@ __is_allowed Proc p s name PFile f → b {
    : String self ( string_from `/proc/self/fd/` )
    ( string_push_int self ( _pfile_fd f ) )
    ?? ( fs_lstat ( string_data self ) ) {
        // the host says where the descriptor leads
        T _ → { ^ ( path_allowed p ( string_data self ) ) }
        F _ → {}
    }
    // One without /proc: the name, looked at again, still leads inside and to
    // the very file that was opened.
    ? ! ( path_allowed p name ) { ^ F } {}
    : FileStat a ?? ( pfile_stat f ) { T st → st F _ → { ^ F } }
    ^ ?? ( fs_stat name ) { T c → & == . a dev . c dev == . a ino . c ino F _ → F }
}

@ sys_openat Proc p i dir i path i flags → i {
    : String name ?? ( guest_path p path ) { T t → t F e → { ^ e } }
    : i from ( __starts_at p dir name )
    ? < from 0 { ^ from } {}
    // O_ACCMODE: only reading
    ? != & flags 3 0 { ^ - 0 EACCES } {}
    : ~ i fd 0
    ~ & < fd ( vec_len [GFile] . p files ) != ( fd_kind p fd ) FD_FREE { = fd + fd 1 }
    ? >= fd FD_MAX { ^ - 0 EMFILE } {}
    : PFile f ?? ( __open_allowed p name ) { T got → got F e → { ^ e } }
    : b plain ?? ( pfile_stat f ) { T st → ( stat_is_file st ) F _ → F }
    ? ! plain { ^ - 0 EACCES } {}
    // O_DIRECTORY
    ? != & flags 65536 0 { ^ - 0 ENOTDIR } {}
    : GFile g @ GFile { FD_FILE @ ?PFile { T f } 0 }
    ? == fd ( vec_len [GFile] . p files ) { ( vec_push [GFile] . p files g ) } { ( vec_put [GFile] . p files fd g ) }
    ^ fd
}

: i S_IFCHR 8192
: i S_IFDIR 16384
: i S_IFREG 32768

// struct stat of the generic 64-bit system call interface: what kind of file
// it is, which one, and how long; that it may be read; not whose it is.
@ __put_stat Proc p i buf i mode FileStat st → i {
    : ( Vec u ) o ( vec_new [u] )
    ( bytes_push_u64_le o # u64 . st dev ) ( bytes_push_u64_le o # u64 . st ino )
    ( bytes_push_u32_le o # u32 mode ) ( bytes_push_u32_le o # u32 1 )
    ( bytes_push_u32_le o # u32 1000 ) ( bytes_push_u32_le o # u32 1000 )
    ( bytes_push_u64_le o # u64 0 ) ( bytes_push_u64_le o # u64 0 )
    ( bytes_push_u64_le o # u64 . st size )
    ( bytes_push_u32_le o # u32 4096 ) ( bytes_push_u32_le o # u32 0 )
    ( bytes_push_u64_le o # u64 / + . st size 511 512 )
    : ~ i k 0
    ~ < k 7 { ( bytes_push_u64_le o # u64 0 ) = k + k 1 }
    ^ ? ( mem_write . p m buf ( slice_from_vec [u] o ) F ) 0 - 0 EFAULT
}

// what the host says of an open file now; F when it cannot
@ stat_of Proc p i fd → ?FileStat {
    ?? . ( vec_at [GFile] . p files fd ) f {
        T f → { ^ ?? ( pfile_stat f ) { T st → @ ?FileStat { T st } F _ → @ ?FileStat { F } } }
        F _ → { ^ @ ?FileStat { F } }
    }
}

@ sys_fstat Proc p i fd i buf → i {
    : i kind ( fd_kind p fd )
    ? == kind FD_FREE { ^ - 0 EBADF } {}
    ? != kind FD_FILE { ^ ( __put_stat p buf | S_IFCHR 400 ( _fs_stat_zero ) ) } {}
    ^ ?? ( stat_of p fd ) { T st → ( __put_stat p buf | S_IFREG 292 st ) F _ → - 0 EIO }
}

// The process sees no symbolic links: each is what it leads to, for the
// status of a name (AT_SYMLINK_NOFOLLOW makes no difference) as for opening it.
// So whatever has a name here is no link.
@ sys_readlinkat Proc p i dir i path i size → i {
    ? <= size 0 { ^ - 0 EINVAL } {}
    : String name ?? ( guest_path p path ) { T t → t F e → { ^ e } }
    : i from ( __starts_at p dir name )
    ? < from 0 { ^ from } {}
    ^ ?? ( __open_allowed p name ) { T f → - 0 EINVAL F e → e }
}

@ sys_fstatat Proc p i dir i path i buf i flags → i {
    // AT_SYMLINK_NOFOLLOW 0x100, AT_NO_AUTOMOUNT 0x800, AT_EMPTY_PATH 0x1000
    // and AT_STATX_SYNC_TYPE 0x6000 are all there are
    ? != 0 & flags ~ 30976 { ^ - 0 EINVAL } {}
    // with AT_EMPTY_PATH a name may be missing: the descriptor itself
    : b may != & flags 4096 0
    : ~ String name ? & may == path 0 ( string_new ) ?? ( guest_path p path ) { T t → t F e → { ^ e } }
    ? & may == ( string_len name ) 0 {
        ? != dir -100 { ^ ( sys_fstat p dir buf ) } {}
        = name ( string_from `.` )
    } {}
    : i from ( __starts_at p dir name )
    ? < from 0 { ^ from } {}
    : PFile f ?? ( __open_allowed p name ) { T got → got F e → { ^ e } }
    ^ ?? ( pfile_stat f ) {
        T st → ? ( stat_is_file st ) ( __put_stat p buf | S_IFREG 292 st ) ? ( stat_is_dir st ) ( __put_stat p buf | S_IFDIR 365 st ) - 0 EACCES
        F _ → - 0 ENOENT
    }
}
