// src/files.nu — open regular files.
//
// A file's content is held once, however often it is open: every descriptor of
// every process that names the same host file sees the same bytes (FileBody).
// Each open has a position of its own, which dup and fork share (OfdEnt, in
// machine.nu).
//
// What is written past the end of what the host has goes there at once. Other
// changes go when the file is closed, synced, or about to be looked at by its
// name, and at the end of the run. A file that has been removed keeps its
// content for those that have it open, and no longer reaches the host. One that
// the host would not take keeps it too, with nobody left to use it, and is
// tried again whenever the others are: what a guest wrote is never dropped
// without a word.
//
// All of it lies in the state the processes share; nothing here is called with
// that lock held.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/thread.nu`
$ `mem.nu`
$ `machine.nu`
$ `guestfs.nu`

@ body_index SysState s i id → i {
    : ~ i k 0
    ~ < k ( vec_len [FileBody] . s bodies ) {
        : FileBody b ( vec_at [FileBody] . s bodies k )
        ? == . b id id { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ body_named SysState s String host i dev i ino → i {
    : ~ i k 0
    ~ < k ( vec_len [FileBody] . s bodies ) {
        : FileBody b ( vec_at [FileBody] . s bodies k )
        ? ( string_eq . b host host ) { ^ k } {}
        // another name of the same file; a file without one is not looked at,
        // for the host may have given its number to a new file
        ? & & != . b ino 0 == . b ino ino & == . b dev dev > ( string_len . b host ) 0 { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Bring the host's file up to date. F when that failed. An append that failed
// may have left a part behind, so the whole file is written the next time.
@ body_put inout FileBody b → b {
    : b ok ( body_put_once b )
    ? ! ok { = . b dirty T } {}
    ^ ok
}

// Is the name still the file that was opened? Nothing is ever written to
// another one, however it came to be there.
@ body_there FileBody b → b {
    ? == . b ino 0 { ^ T } {}
    ?? ( fs_lstat ( string_data . b host ) ) {
        F e → { ^ F }
        T st → {
            : GStat g ( gstat_from st )
            ^ & == . g ino . b ino == . g dev . b dev
        }
    }
}

@ body_put_once inout FileBody b → b {
    ? == ( string_len . b host ) 0 { ^ T } {}
    : i n ( vec_len [u] . b data )
    ? & ! . b dirty <= n . b synced { ^ T } {}
    ? ! ( body_there b ) { ^ F } {}
    ? . b dirty {
        ?? ( write_file_bytes ( string_data . b host ) . b data ) { T _ → {} F e → { ^ F } }
    } {
        : ( Vec u ) more ( vec_new [u] )
        : ~ i k . b synced
        ~ < k n {
            ( vec_push [u] more ( vec_at [u] . b data k ) )
            = k + k 1
        }
        ?? ( file_append ( string_data . b host ) ) {
            F e → { ^ F }
            T f → {
                ?? ( file_write_chunk f more ) { T _ → {} F e → { ^ F } }
                ?? ( file_close f ) { T _ → {} F e → { ^ F } }
            }
        }
    }
    = . b dirty F
    = . b synced n
    ^ T
}

// The content of a host file, one user more; -1 when it cannot be read.
@ body_open Machine m String host → i {
    : ~ i dev 0
    : ~ i ino 0
    ?? ( fs_lstat ( string_data host ) ) {
        F e → { ^ -1 }
        T st → {
            : GStat g ( gstat_from st )
            = dev . g dev
            = ino . g ino
        }
    }
    : i known ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : i at ( body_named s host dev ino )
        ? < at 0 { ^ -1 } {}
        : ~ i id 0
        ( vec_update [FileBody] . s bodies at \ inout FileBody b → v {
            = . b users + . b users 1
            = id . b id
            ? ! ( string_eq . b host host ) {
                : ~ b known F
                ~ o . b others { ? ( string_eq o host ) { = known T } {} }
                ? ! known { ( vec_push [String] . b others ( string_clone host ) ) } {}
            } {}
        } )
        ^ id
    } )
    ? >= known 0 { ^ known } {}
    ?? ( read_file_bytes ( string_data host ) ) {
        F e → { ^ -1 }
        T data → {
            : String name ( string_clone host )
            ^ ( locked_apply [SysState i] . m sys \ inout SysState s → i {
                : i id . s next_ofd
                = . s next_ofd + id 1
                : i n ( vec_len [u] data )
                ( vec_push [FileBody] . s bodies @ FileBody { id 1 ( string_clone name ) ( vec_new [String] ) dev ino ( vec_clone [u] data ) n F } )
                ^ id
            } )
        }
    }
}

@ body_change Machine m i id ( @ i inout FileBody ) change → i {
    ^ ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : i at ( body_index s id )
        ? < at 0 { ^ -1 } {}
        : ~ i r 0
        ( vec_update [FileBody] . s bodies at \ inout FileBody b → v { = r ( change b ) } )
        ^ r
    } )
}

// One user less. -1 when it was the last and the host did not take what is
// new: the body stays then, for bodies_sync to try again.
@ body_close Machine m i id → i {
    ^ ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : i at ( body_index s id )
        ? < at 0 { ^ 0 } {}
        : ~ b gone F
        : ~ i r 0
        ( vec_update [FileBody] . s bodies at \ inout FileBody b → v {
            = . b users - . b users 1
            ? <= . b users 0 {
                ? ( body_put b ) { = gone T } { = r -1 }
            } {}
        } )
        ? gone { ?? ( vec_remove [FileBody] . s bodies at ) { T b → {} F → {} } } {}
        ^ r
    } )
}

@ body_size Machine m i id → i {
    ^ ( body_change m id \ inout FileBody b → i { ^ ( vec_len [u] . b data ) } )
}

// up to n bytes from pos on
@ body_read Machine m i id i pos i n → ( Vec u ) {
    ^ ( locked_apply [SysState ( Vec u )] . m sys \ inout SysState s → ( Vec u ) {
        : ( Vec u ) out ( vec_new [u] )
        : i at ( body_index s id )
        ? < at 0 { ^ out } {}
        : FileBody b ( vec_at [FileBody] . s bodies at )
        : i size ( vec_len [u] . b data )
        : i end ? < n - size pos + pos n size
        : ~ i k pos
        ~ < k end {
            ( vec_push [u] out ( vec_at [u] . b data k ) )
            = k + k 1
        }
        ^ out
    } )
}

// 0, or -1 when the host refused
@ body_write Machine m i id i pos ( Vec u ) bytes → i {
    ^ ( body_change m id \ inout FileBody b → i {
        : i n ( vec_len [u] bytes )
        : i size ( vec_len [u] . b data )
        ? < pos . b synced { = . b dirty T } {}
        ~ < ( vec_len [u] . b data ) pos { ( vec_push [u] . b data 0 ) }
        : ~ i k 0
        ~ < k n {
            : i at + pos k
            ? < at ( vec_len [u] . b data ) { ( vec_set [u] . b data at ( vec_at [u] bytes k ) ) } { ( vec_push [u] . b data ( vec_at [u] bytes k ) ) }
            = k + k 1
        }
        ? . b dirty { ^ 0 } {}
        ? ( body_put b ) { ^ 0 } {}
        // refused, and said to be: what it added is not there
        ( vec_truncate [u] . b data size )
        ^ -1
    } )
}

@ body_truncate Machine m i id i len → i {
    ^ ( body_change m id \ inout FileBody b → i {
        : ( Vec u ) before ( vec_clone [u] . b data )
        ? < len ( vec_len [u] . b data ) {
            ( vec_truncate [u] . b data len )
            ? < len . b synced { = . b dirty T } {}
        } {
            ~ < ( vec_len [u] . b data ) len { ( vec_push [u] . b data 0 ) }
        }
        ? ( body_put b ) { ^ 0 } {}
        = . b data before
        ^ -1
    } )
}

// fsync: to the host's file, and from there to the storage
@ body_sync Machine m i id → i {
    ^ ( body_change m id \ inout FileBody b → i {
        ? ! ( body_put b ) { ^ -1 } {}
        ? == ( string_len . b host ) 0 { ^ 0 } {}
        // for reading: the file may be one that cannot be written
        ? ! ( body_there b ) { ^ -1 } {}
        ?? ( file_open ( string_data . b host ) ) {
            F e → { ^ -1 }
            T f → {
                : b ok ?? ( file_sync f ) { T _ → T F e → F }
                : b closed ?? ( file_close f ) { T _ → T F e → F }
                ^ ? & ok closed 0 -1
            }
        }
    } )
}

// Before the host is asked about names, and at the end. How many files it did
// not take.
@ bodies_sync Machine m → i {
    ^ ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : ~ i failed 0
        : ~ i k 0
        ~ < k ( vec_len [FileBody] . s bodies ) {
            : ~ b gone F
            ( vec_update [FileBody] . s bodies k \ inout FileBody b → v {
                ? ( body_put b ) { = gone <= . b users 0 } { = failed + failed 1 }
            } )
            ? gone { ?? ( vec_remove [FileBody] . s bodies k ) { T b → {} F → {} } } { = k + k 1 }
        }
        ^ failed
    } )
}

// what comes after `dir/` in name, "" when name does not lie below dir
@ name_below String name String dir → String {
    : i n ( string_len dir )
    ? <= ( string_len name ) + n 1 { ^ ( string_new ) } {}
    ? != ( string_get name n ) 47 { ^ ( string_new ) } {}
    ? == ( nurl_str_eq ( nurl_str_slice ( string_data name ) 0 n ) ( string_data dir ) ) 0 { ^ ( string_new ) } {}
    ^ ( string_from ( nurl_str_slice ( string_data name ) + n 1 - - ( string_len name ) n 1 ) )
}

// The host file `from` is now called `to`, or gone when that is empty; what
// was called `to` before is gone as well. When it is a directory, what is open
// below it has moved along.
@ body_renamed Machine m String from String to → v {
    ? ( string_eq from to ) { ^ v } {}
    ( locked_update [SysState] . m sys \ inout SysState s → v {
        : ~ i k 0
        ~ < k ( vec_len [FileBody] . s bodies ) {
            ( vec_update [FileBody] . s bodies k \ inout FileBody b → v {
                // the names it has afterwards; the first is the one it is written by
                : ( Vec String ) names ( vec_new [String] )
                ? > ( string_len . b host ) 0 { ( name_after names . b host from to ) } {}
                ~ o . b others { ( name_after names o from to ) }
                = . b host ? > ( vec_len [String] names ) 0 ( string_clone ( vec_at [String] names 0 ) ) ( string_new )
                = . b others ( vec_new [String] )
                : ~ i j 1
                ~ < j ( vec_len [String] names ) {
                    ( vec_push [String] . b others ( string_clone ( vec_at [String] names j ) ) )
                    = j + j 1
                }
            } )
            = k + k 1
        }
    } )
}

// `host` is about to lose its name, and `left` others remain. If the file is
// open and none of them is known, look for one in the area below `area`: what
// is written from now on goes there.
@ body_other_name Machine m String host String area → v {
    : i id ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : i at ( body_named s host 0 0 )
        ? < at 0 { ^ -1 } {}
        : FileBody b ( vec_at [FileBody] . s bodies at )
        ^ ? > ( vec_len [String] . b others ) 0 -1 . b id
    } )
    ? < id 0 { ^ v } {}
    ?? ( fs_lstat ( string_data host ) ) {
        F e → { ^ v }
        T st → {
            : GStat g ( gstat_from st )
            ? < . g nlink 2 { ^ v } {}
            : String found ( name_of_inode area . g dev . g ino host )
            ? == ( string_len found ) 0 { ^ v } {}
            : i r ( body_change m id \ inout FileBody b → i {
                ( vec_push [String] . b others ( string_clone found ) )
                ^ 0
            } )
        }
    }
}

// a name of the file (dev, ino) in dir or below it that is not `but`
@ name_of_inode String dir i dev i ino String but → String {
    ?? ( dir_list ( string_data dir ) ) {
        F e → {}
        T names → {
            ~ n names {
                : String at ( string_clone dir )
                ( string_push_char at 47 )
                ( string_push_str at ( string_data n ) )
                ?? ( fs_lstat ( string_data at ) ) {
                    F e → {}
                    T st → {
                        : GStat g ( gstat_from st )
                        ? & & == . g dev dev == . g ino ino ! ( string_eq at but ) { ^ at } {}
                        ? ( stat_is_dir st ) {
                            : String deep ( name_of_inode at dev ino but )
                            ? > ( string_len deep ) 0 { ^ deep } {}
                        } {}
                    }
                }
            }
        }
    }
    ^ ( string_new )
}

// add what `name` is called after the change, unless it is gone
@ name_after ( Vec String ) names String name String from String to → v {
    ? ( string_eq name to ) { ^ v } {}
    ? ( string_eq name from ) {
        ? > ( string_len to ) 0 { ( vec_push [String] names ( string_clone to ) ) } {}
        ^ v
    } {}
    : String rest ( name_below name from )
    ? | == ( string_len rest ) 0 == ( string_len to ) 0 { ( vec_push [String] names ( string_clone name ) ) ^ v } {}
    : String moved ( string_clone to )
    ( string_push_char moved 47 )
    ( string_push_str moved ( string_data rest ) )
    ( vec_push [String] names moved )
}

// ── mapped files ────────────────────────────────────────────────
//
// The memory of a mapping is a copy. `seen` is what it held when it was last
// compared: a byte that differs from it was written through this mapping, and
// one of the file that differs from the memory was written some other way. A
// byte written with the value it had cannot be seen: when two mappings of one
// place are written between two calls, the one that changed it wins.

@ shared_add inout Machine m i addr i len i body i off b writes b may → v {
    // the mapping keeps the file open
    : i users ( body_change m body \ inout FileBody b → i {
        = . b users + . b users 1
        ^ . b users
    } )
    ( vec_push [SharedMap] . m shared @ SharedMap { addr len body off writes may ( mem_read_vec . m mem addr len ) } )
}

// Bring what was written through the mappings to the files, and then what is
// new in the files to the mappings.
@ shared_sync inout Machine m → v {
    : i maps ( vec_len [SharedMap] . m shared )
    : ~ i k 0
    ~ < k maps {
        : SharedMap s ( vec_at [SharedMap] . m shared k )
        // what lies past the end of the file belongs to nobody
        : i left - ( body_size m . s body ) . s off
        : i had ( vec_len [u] . s seen )
        // one for reading only takes what is new and gives nothing
        : i n ? ! . s writes 0 ? < left had ? < left 0 0 left had
        : ( Vec u ) now ( mem_read_vec . m mem . s addr n )
        : ~ i j 0
        ~ < j n {
            ? == ( vec_at [u] . s seen j ) ( vec_at [u] now j ) { = j + j 1 } {
                : i from j
                : ( Vec u ) run ( vec_new [u] )
                ~ & < j n != ( vec_at [u] . s seen j ) ( vec_at [u] now j ) {
                    ( vec_push [u] run ( vec_at [u] now j ) )
                    = j + j 1
                }
                // a host that refuses is asked again: the body stays dirty
                : i r ( body_write m . s body + . s off from run )
            }
        }
        = k + k 1
    }
    = k 0
    ~ < k maps {
        : SharedMap s ( vec_at [SharedMap] . m shared k )
        : ( Vec u ) have ( body_read m . s body . s off . s len )
        : i addr . s addr
        : i n ( vec_len [u] have )
        : ( Vec u ) now ( mem_read_vec . m mem addr n )
        : ~ i j 0
        ~ < j n {
            ? != ( vec_at [u] have j ) ( vec_at [u] now j ) { ( mem_w8 . m mem + addr j # i ( vec_at [u] have j ) ) } {}
            = j + j 1
        }
        : ( Vec u ) held ( mem_read_vec . m mem addr . s len )
        ( vec_update [SharedMap] . m shared k \ inout SharedMap x → v { = . x seen ( vec_clone [u] held ) } )
        = k + k 1
    }
}

// The part [from, to) of a mapping, as one of its own.
@ shared_part inout Machine m SharedMap s i from i to → v {
    ? < from to { ( shared_add m from - to from . s body + . s off - from . s addr . s writes . s may ) } {}
}

// what is mapped in [addr, addr + len) ends here; the rest stays
@ shared_drop inout Machine m i addr i len → v {
    ? == ( vec_len [SharedMap] . m shared ) 0 { ^ v } {}
    ( shared_sync m )
    : i end + addr len
    : ( Vec SharedMap ) old . m shared
    = . m shared ( vec_new [SharedMap] )
    : ~ i k 0
    ~ < k ( vec_len [SharedMap] old ) {
        : SharedMap s ( vec_at [SharedMap] old k )
        : i a . s addr
        : i z + a . s len
        ? | <= z addr >= a end { ( shared_part m s a z ) } {
            ( shared_part m s a addr )
            ( shared_part m s end z )
        }
        // munmap has no way to tell; a body that could not be written stays
        : i r ( body_close m . s body )
        = k + k 1
    }
}

// The memory they were in is gone: all of them end, without a look at it.
@ shared_forget inout Machine m → v {
    : ( Vec SharedMap ) old . m shared
    = . m shared ( vec_new [SharedMap] )
    : ~ i k 0
    ~ < k ( vec_len [SharedMap] old ) {
        : SharedMap s ( vec_at [SharedMap] old k )
        : i r ( body_close m . s body )
        = k + k 1
    }
}

@ ofd_append Machine m i ofd → b {
    ^ ( locked_apply [SysState b] . m sys \ inout SysState s → b {
        : i at ( ofd_index s ofd )
        ? < at 0 { ^ F } {}
        : OfdEnt e ( vec_at [OfdEnt] . s ofds at )
        ^ . e append
    } )
}

@ ofd_set_append Machine m i ofd b append → v {
    ( locked_update [SysState] . m sys \ inout SysState s → v {
        : i at ( ofd_index s ofd )
        ? >= at 0 { ( vec_update [OfdEnt] . s ofds at \ inout OfdEnt e → v { = . e append append } ) } {}
    } )
}

// mprotect with PROT_WRITE: F when a file that is not open for writing would
// be written
@ shared_unprotect inout Machine m i addr i len → b {
    : ~ b ok T
    : ~ i k 0
    ~ < k ( vec_len [SharedMap] . m shared ) {
        ( vec_update [SharedMap] . m shared k \ inout SharedMap s → v {
            ? & < . s addr + addr len > + . s addr . s len addr {
                ? . s may { = . s writes T } { = ok F }
            } {}
        } )
        = k + k 1
    }
    ^ ok
}

// ── positions ───────────────────────────────────────────────────

@ ofd_pos Machine m i ofd → i {
    ^ ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : i at ( ofd_index s ofd )
        ? < at 0 { ^ 0 } {}
        : OfdEnt e ( vec_at [OfdEnt] . s ofds at )
        ^ . e pos
    } )
}

@ ofd_set_pos Machine m i ofd i pos → v {
    ( locked_update [SysState] . m sys \ inout SysState s → v {
        : i at ( ofd_index s ofd )
        ? >= at 0 { ( vec_update [OfdEnt] . s ofds at \ inout OfdEnt e → v { = . e pos pos } ) } {}
    } )
}

// The end of a process that runs alone, or of all: what was written goes to the
// host. How many files it did not take.
@ files_settle inout Machine m → i {
    ( shared_sync m )
    ^ ( bodies_sync m )
}
