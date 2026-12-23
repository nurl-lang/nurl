// src/linux_file.nu — descriptors: the standard streams, and files under
// the directories the process was given, for reading only.

$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/path.nu`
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
    ? < n 0 { ^ - 0 EINVAL } {}
    ? == n 0 { ^ 0 } {}
    : i k ? > n IO_CHUNK IO_CHUNK n
    : ( Vec u ) bytes ( vec_new [u] )
    ? ! ( mem_read . p m buf k bytes ) { ^ - 0 EFAULT } {}
    // a short write is an answer; more than there was is none
    : ( @ i i ( Vec u ) ) output . p output
    : i done ( output ? == kind FD_OUT 1 2 bytes )
    ^ ? > done k k done
}

// Read up to n bytes of a file at `off` to guest address `buf`; the count,
// or a negative error. `force` writes to pages the guest may not.
@ file_read_into Proc p i fd i off i buf i n b force → i {
    ? < off 0 { ^ - 0 EINVAL } {}
    : ~ i done 0
    ~ < done n {
        : i k ? > - n done IO_CHUNK IO_CHUNK - n done
        : ( Vec u ) got ?? ( file_read_at . ( vec_at [GFile] . p files fd ) f + off done k ) {
            T bytes → bytes
            F e → { ^ - 0 EIO }
        }
        : i len ( vec_len [u] got )
        ? == len 0 { ^ done } {}
        ? ! ( mem_write . p m + buf done ( slice_from_vec [u] got ) force ) { ^ ? > done 0 done - 0 EFAULT } {}
        = done + done len
    }
    ^ done
}

@ sys_read Proc p i fd i buf i n → i {
    ? < n 0 { ^ - 0 EINVAL } {}
    : i kind ( fd_kind p fd )
    ? == kind FD_FILE {
        : i pos . ( vec_at [GFile] . p files fd ) pos
        : i got ( file_read_into p fd pos buf n F )
        ? > got 0 { ( __set_pos p fd + pos got ) } {}
        ^ got
    } {}
    ? != kind FD_IN { ^ - 0 EBADF } {}
    : ( @ ( Vec u ) i ) input . p input
    : i most ? > n IO_CHUNK IO_CHUNK n
    : ( Vec u ) bytes ( input most )
    ? > ( vec_len [u] bytes ) most { ( vec_truncate [u] bytes most ) } {}
    ? ! ( mem_write . p m buf ( slice_from_vec [u] bytes ) F ) { ^ - 0 EFAULT } {}
    ^ ( vec_len [u] bytes )
}

@ __set_pos Proc p i fd i pos → v {
    : GFile g ( vec_at [GFile] . p files fd )
    ( vec_put [GFile] . p files fd @ GFile { . g kind . g f pos . g size } )
}

@ sys_pread Proc p i fd i buf i n i off → i {
    ? ! ( file_open_at p fd ) { ^ ? == ( fd_kind p fd ) FD_FREE - 0 EBADF - 0 ESPIPE } {}
    ? < n 0 { ^ - 0 EINVAL } {}
    ^ ( file_read_into p fd off buf n F )
}

// readv and writev: one transfer per piece, ending at the first short one
@ sys_vector Proc p i fd i iov i cnt b write → i {
    ? == ( fd_kind p fd ) FD_FREE { ^ - 0 EBADF } {}
    ? | < cnt 0 > cnt 1024 { ^ - 0 EINVAL } {}
    : ( Vec u ) raw ( vec_new [u] )
    ? ! ( mem_read . p m iov * cnt 16 raw ) { ^ - 0 EFAULT } {}
    : ( Slice u ) f ( slice_from_vec [u] raw )
    : ~ i total 0
    : ~ i k 0
    ~ < k cnt {
        : i base ( slice_u64_le f * k 16 )
        : i len ( slice_u64_le f + * k 16 8 )
        = k + k 1
        ? == len 0 { continue } {}
        : i r ? write ( sys_write p fd base len ) ( sys_read p fd base len )
        ? < r 0 { ^ ? > total 0 total r } {}
        = total + total r
        ? < r len { break } {}
    }
    ^ total
}

@ sys_lseek Proc p i fd i off i whence → i {
    ? ! ( file_open_at p fd ) { ^ ? == ( fd_kind p fd ) FD_FREE - 0 EBADF - 0 ESPIPE } {}
    : GFile g ( vec_at [GFile] . p files fd )
    : i base ?? whence { 0 → 0 1 → . g pos 2 → . g size _ → -1 }
    ? | < base 0 & > off 0 > base - 9223372036854775807 off { ^ - 0 EINVAL } {}
    ? < + base off 0 { ^ - 0 EINVAL } {}
    ( __set_pos p fd + base off )
    ^ + base off
}

@ sys_close Proc p i fd → i {
    ? == ( fd_kind p fd ) FD_FREE { ^ - 0 EBADF } {}
    ( vec_put [GFile] . p files fd @ GFile { FD_FREE ( file_none ) 0 0 } )
    ^ 0
}

// a string of the guest's, up to 4096 bytes; F when it has no end there
@ guest_string Proc p i va → ?String {
    : ( Vec u ) out ( vec_new [u] )
    : ~ i at va
    ~ < ( vec_len [u] out ) PAGE_SIZE {
        : ( Vec u ) one ( vec_new [u] )
        ? ! ( mem_read . p m at 1 one ) { ^ @ ?String { F } } {}
        ? == # i ( vec_at [u] one 0 ) 0 { ^ @ ?String { T ( string_from_vec out ) } } {}
        ( vec_push [u] out ( vec_at [u] one 0 ) )
        = at + at 1
    }
    ^ @ ?String { F }
}

// May the process read this path? Links and `..` are followed first.
@ path_allowed Proc p s path → b {
    ~ r . p roots { ? ( path_within ( string_data r ) path ) { ^ T } {} }
    ^ F
}

@ sys_openat Proc p i dir i path i flags → i {
    : String name ?? ( guest_string p path ) { T t → t F _ → { ^ - 0 EFAULT } }
    // O_ACCMODE: only reading
    ? != & flags 3 0 { ^ - 0 EACCES } {}
    ? ! ( path_allowed p ( string_data name ) ) { ^ - 0 ENOENT } {}
    ? > ( vec_len [GFile] . p files ) FD_MAX { ^ - 0 EMFILE } {}
    : i size ?? ( fs_stat ( string_data name ) ) {
        T st → ? ( stat_is_file st ) . st size -1
        F e → -1
    }
    ? < size 0 { ^ - 0 EACCES } {}
    : File f ?? ( file_open ( string_data name ) ) { T got → got F e → { ^ - 0 EACCES } }
    : GFile g @ GFile { FD_FILE f 0 size }
    : ~ i fd 0
    ~ & < fd ( vec_len [GFile] . p files ) != ( fd_kind p fd ) FD_FREE { = fd + fd 1 }
    ? >= fd FD_MAX { ^ - 0 EMFILE } {}
    ? == fd ( vec_len [GFile] . p files ) { ( vec_push [GFile] . p files g ) } { ( vec_put [GFile] . p files fd g ) }
    ^ fd
}

// struct stat of the generic 64-bit system call interface
@ __put_stat Proc p i buf i mode i size → i {
    : ( Vec u ) o ( vec_new [u] )
    ( bytes_push_u64_le o # u64 1 ) ( bytes_push_u64_le o # u64 1 )
    ( bytes_push_u32_le o # u32 mode ) ( bytes_push_u32_le o # u32 1 )
    ( bytes_push_u32_le o # u32 1000 ) ( bytes_push_u32_le o # u32 1000 )
    ( bytes_push_u64_le o # u64 0 ) ( bytes_push_u64_le o # u64 0 )
    ( bytes_push_u64_le o # u64 size )
    ( bytes_push_u32_le o # u32 4096 ) ( bytes_push_u32_le o # u32 0 )
    ( bytes_push_u64_le o # u64 / + size 511 512 )
    : ~ i k 0
    ~ < k 7 { ( bytes_push_u64_le o # u64 0 ) = k + k 1 }
    ^ ? ( mem_write . p m buf ( slice_from_vec [u] o ) F ) 0 - 0 EFAULT
}

: i S_IFCHR 8192
: i S_IFREG 32768

@ sys_fstat Proc p i fd i buf → i {
    : i kind ( fd_kind p fd )
    ? == kind FD_FREE { ^ - 0 EBADF } {}
    ? == kind FD_FILE { ^ ( __put_stat p buf | S_IFREG 292 . ( vec_at [GFile] . p files fd ) size ) } {}
    ^ ( __put_stat p buf | S_IFCHR 400 0 )
}

@ sys_fstatat Proc p i dir i path i buf i flags → i {
    : String name ?? ( guest_string p path ) { T t → t F _ → { ^ - 0 EFAULT } }
    // AT_EMPTY_PATH: the descriptor itself
    ? & == ( string_len name ) 0 != & flags 4096 0 { ^ ( sys_fstat p dir buf ) } {}
    ? ! ( path_allowed p ( string_data name ) ) { ^ - 0 ENOENT } {}
    ^ ?? ( fs_stat ( string_data name ) ) {
        T st → ( __put_stat p buf ? ( stat_is_file st ) | S_IFREG 292 | 16384 365 . st size )
        F e → - 0 ENOENT
    }
}
