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
// content for those that have it open, and no longer reaches the host.
//
// All of it lies in the state the processes share; nothing here is called with
// that lock held.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/thread.nu`
$ `mem.nu`
$ `machine.nu`

@ body_index SysState s i id → i {
    : ~ i k 0
    ~ < k ( vec_len [FileBody] . s bodies ) {
        : FileBody b ( vec_at [FileBody] . s bodies k )
        ? == . b id id { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ body_named SysState s String host → i {
    : ~ i k 0
    ~ < k ( vec_len [FileBody] . s bodies ) {
        : FileBody b ( vec_at [FileBody] . s bodies k )
        ? ( string_eq . b host host ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Bring the host's file up to date. F when that failed.
@ body_put inout FileBody b → b {
    ? == ( string_len . b host ) 0 { ^ T } {}
    : i n ( vec_len [u] . b data )
    ? . b dirty {
        ?? ( write_file_bytes ( string_data . b host ) . b data ) { T _ → {} F e → { ^ F } }
    } {
        ? <= n . b synced { ^ T } {}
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
    : i known ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : i at ( body_named s host )
        ? < at 0 { ^ -1 } {}
        : ~ i id 0
        ( vec_update [FileBody] . s bodies at \ inout FileBody b → v {
            = . b users + . b users 1
            = id . b id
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
                ( vec_push [FileBody] . s bodies @ FileBody { id 1 ( string_clone name ) ( vec_clone [u] data ) n F } )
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

@ body_close Machine m i id → v {
    ( locked_update [SysState] . m sys \ inout SysState s → v {
        : i at ( body_index s id )
        ? >= at 0 {
            : ~ i left 0
            ( vec_update [FileBody] . s bodies at \ inout FileBody b → v {
                = . b users - . b users 1
                = left . b users
                ? == left 0 { : b ok ( body_put b ) } {}
            } )
            ? == left 0 { ?? ( vec_remove [FileBody] . s bodies at ) { T b → {} F → {} } } {}
        } {}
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
        ^ ? ( body_put b ) 0 -1
    } )
}

@ body_truncate Machine m i id i len → i {
    ^ ( body_change m id \ inout FileBody b → i {
        ? < len ( vec_len [u] . b data ) {
            ( vec_truncate [u] . b data len )
            ? < len . b synced { = . b dirty T } {}
        } {
            ~ < ( vec_len [u] . b data ) len { ( vec_push [u] . b data 0 ) }
        }
        ^ ? ( body_put b ) 0 -1
    } )
}

@ body_sync Machine m i id → i {
    ^ ( body_change m id \ inout FileBody b → i { ^ ? ( body_put b ) 0 -1 } )
}

// before the host is asked about names, and at the end
@ bodies_sync Machine m → v {
    ( locked_update [SysState] . m sys \ inout SysState s → v {
        : ~ i k 0
        ~ < k ( vec_len [FileBody] . s bodies ) {
            ( vec_update [FileBody] . s bodies k \ inout FileBody b → v { : b ok ( body_put b ) } )
            = k + k 1
        }
    } )
}

// The host file `from` is now called `to`, or gone when that is empty; what
// was called `to` before is gone as well.
@ body_renamed Machine m String from String to → v {
    ( locked_update [SysState] . m sys \ inout SysState s → v {
        ? > ( string_len to ) 0 {
            : i old ( body_named s to )
            ? >= old 0 { ( vec_update [FileBody] . s bodies old \ inout FileBody b → v { = . b host ( string_new ) } ) } {}
        } {}
        : i at ( body_named s from )
        ? >= at 0 { ( vec_update [FileBody] . s bodies at \ inout FileBody b → v { = . b host ( string_clone to ) } ) } {}
    } )
}

// ── mapped files ────────────────────────────────────────────────

@ shared_add inout Machine m i addr i len i body i off → v {
    // the mapping keeps the file open
    : i users ( body_change m body \ inout FileBody b → i {
        = . b users + . b users 1
        ^ . b users
    } )
    ( vec_push [SharedMap] . m shared @ SharedMap { addr len body off } )
}

// Bring what is mapped over to the files, as far as it has changed.
@ shared_sync inout Machine m → v {
    : ~ i k 0
    ~ < k ( vec_len [SharedMap] . m shared ) {
        : SharedMap s ( vec_at [SharedMap] . m shared k )
        : ( Vec u ) have ( body_read m . s body . s off . s len )
        : i n ( vec_len [u] have )
        : ( Vec u ) now ( mem_read_vec . m mem . s addr n )
        : ~ i j 0
        ~ & < j n == ( vec_at [u] have j ) ( vec_at [u] now j ) { = j + j 1 }
        ? < j n { : i r ( body_write m . s body . s off now ) } {}
        = k + k 1
    }
}

// the mappings that begin in [addr, addr + len) end here
@ shared_drop inout Machine m i addr i len → v {
    ? == ( vec_len [SharedMap] . m shared ) 0 { ^ v } {}
    ( shared_sync m )
    : ~ i k 0
    ~ < k ( vec_len [SharedMap] . m shared ) {
        : SharedMap s ( vec_at [SharedMap] . m shared k )
        : i at . s addr
        : i body . s body
        ? & >= at addr < at + addr len {
            ?? ( vec_remove [SharedMap] . m shared k ) { T _ → {} F → {} }
            ( body_close m body )
        } { = k + k 1 }
    }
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
