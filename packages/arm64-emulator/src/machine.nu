// src/machine.nu — the Machine: CPU + memory window + run controls.
//
// stop is `` while the machine runs and names the reason once it
// stops:
//
//   `exit`            — the guest called exit/exit_group; exit_code
//                       holds the code (x0 & 0xff, as Linux reports it)
//   `fuel exhausted`  — the instruction fuel ran out
//   `unknown instruction` — a64_decode returned -1; bad_word holds it
//   any mem.nu fault string — copied from mem.fault, fault_addr in mem
//
// capture / out / err support the test harness: with capture set,
// guest writes to fd 1/2 are appended to out/err instead of going to
// the host's stdout/stderr, so a NURL test can compare them byte for
// byte. The command line leaves capture clear.
//
// The state adds the guest filesystem and the memory syscalls:
//   root     — the host directory the guest `/` maps to (`` = no
//              guest filesystem; path syscalls then return ENOENT)
//   cwd      — the guest working directory, always absolute
//   prog     — argv[0] as given (AT_EXECFN, /proc/self/exe)
//   fds      — the guest fd table; 0/1/2 are stdin/stdout/stderr
//   brk_*    — the brk heap: [brk_start, brk_cur) is handed out
//   mmap_cur — the top-down mmap allocator cursor; the top 1 MiB of
//              the window is reserved for the guest stack
//   pid      — the fixed pid/tid the emulator reports

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/bufio.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/thread.nu`
$ `cpu.nu`
$ `mem.nu`

// ── process model: shared system state and pipes ──────────────
// Every Machine holds one share of the same SysState (a Locked
// handle — copies alias, probed). It carries only small shared data:
// the pid/tid counter, the ev_counter generation counter (bumped on
// every event that can change a parked thread's wait condition:
// pipe write/close, process exit, eventfd write, fork), and the
// process status table wait4 reads. Machines themselves NEVER live
// inside the SysState (a locked_* call nested in another one's
// closure on the same Locked panics, and handle cycles never free);
// the run loop owns the process list and fork hands children over
// through Machine.spawned.
: ProcEntry {
    i pid
    i ppid
    i state  // 0 running, 1 exited
    i exit_code
    i xsignal  // the clone low byte (exit signal, e.g. SIGCHLD=17); recorded
    // exit_code is 256 + the signal for a process that one has killed
}

: SysState {
    i next_pid
    i ev_counter
    ( Vec ProcEntry ) procs
    i next_ofd  // flock: open-file-description ids
    ( Vec OfdEnt ) ofds  // flock: the live file OFDs + locks
    ( Vec FileBody ) bodies  // the content of the files that are open
    ( Vec i ) mail  // signals from process to process: pid << 8 | signal
    ( Vec String ) moves  // renamed directories: from and to, in turn
    ( Vec u ) typed  // read from the host's standard input, not yet by a guest
}

// One open host file: see files.nu.
: FileBody {
    i id
    i users  // open file descriptions
    String host  // empty once it has no name
    ( Vec String ) others  // more names, by which it was opened as well
    i dev  // which file of the host it is
    i ino
    ( Vec u ) data
    i synced  // how many bytes from the start the host has
    b dirty  // something among those has changed
}

// An open file description: one fresh open() allocates
// one id; dup and fork share it (the GuestFd copies carry the same
// id), exactly like the kernel's struct file. key is the resolved
// host path — the file identity two independent opens must agree on
// for their locks to conflict. nopen counts the guest fds
// referencing the id across all emulated processes; the entry (and
// any lock on it) dies when the last close drops it to 0. lock: 0
// none, 1 shared (LOCK_SH), 2 exclusive (LOCK_EX).
: OfdEnt {
    i ofd
    String key
    i nopen
    i lock
    i pos  // of a regular file
    i body  // its FileBody
    b append  // O_APPEND, which F_SETFL can change for all that share this
}

// A pipe: both ends are GuestFds holding a share of the same
// Locked PipeState, so a fork's fd-table copy (vec_clone → mem_dup)
// shares the pipe exactly like the kernel shares the inode. buf is
// the byte queue with head the read offset; nread/nwrite count the
// open ends (incremented on dup/fork, decremented on close) — a
// reader sees EOF when nwrite reaches 0, a writer gets EPIPE when
// nread reaches 0. Capacity 65536 like the Linux default.
: PipeState {
    ( Vec u ) buf
    i head
    i nread
    i nwrite
}

: i PIPE_CAP 65536

// The current generation counter (for park-and-re-execute waiters).
@ sys_ev Machine m → i {
    ^ ( locked_apply [SysState i] . m sys \ inout SysState s → i { ^ . s ev_counter } )
}

// Bump the generation counter: something a parked thread may wait
// for just changed. Called AFTER releasing any pipe lock (never
// nested inside another locked_* on the same Locked).
@ sys_bump Machine m → v {
    ( locked_update [SysState] . m sys \ inout SysState s → v { = . s ev_counter + . s ev_counter 1 } )
}

// a number nothing else has: open files and eventfds
@ sys_next_id Machine m → i {
    ^ ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : i id . s next_ofd
        = . s next_ofd + id 1
        ^ id
    } )
}

// Allocate a pid/tid from the shared counter.
@ sys_next_pid Machine m → i {
    ^ ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : i p . s next_pid
        = . s next_pid + . s next_pid 1
        ^ p
    } )
}

// ── flock: the open-file-description registry ────────────────
// A fresh open() of a kind-1/kind-11 file registers one OFD whose
// key is the resolved host path. dup and fork do not register
// anything new — the copied GuestFd carries the same id and the
// caller increfs nopen, mirroring the pipe end-count bookkeeping.
// Locks live on the OFD, so two independent opens of the same file
// conflict while a dup'd descriptor does not (flock(2) semantics).

@ sys_ofd_new Machine m String key i body b append → i {
    ^ ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : i id . s next_ofd
        = . s next_ofd + . s next_ofd 1
        ( vec_push [OfdEnt] . s ofds @ OfdEnt { id key 1 0 0 body append } )
        ^ id
    } )
}

// Index of the OFD entry, or -1. Caller holds no lock; used inside
// the locked lambdas below only.
@ ofd_index SysState s i ofd → i {
    : ~ i k 0
    ~ < k ( vec_len [OfdEnt] . s ofds ) {
        : ~ OfdEnt e ( vec_at [OfdEnt] . s ofds k )
        ? == . e ofd ofd { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ sys_ofd_incref Machine m i ofd → v {
    ? == ofd 0 { ^ v } {}
    ( locked_update [SysState] . m sys \ inout SysState s → v {
        : i idx ( ofd_index s ofd )
        ? != idx -1 {
            ( vec_update [OfdEnt] . s ofds idx \ inout OfdEnt e → v {
                = . e nopen + . e nopen 1
            } )
        } {}
    } )
}

// Drop one reference; the entry — and any lock on it — is released
// when the last guest fd closes. Returns nothing; the caller bumps
// the generation counter when the entry died holding a lock.
@ sys_ofd_decref Machine m i ofd → b {
    ? == ofd 0 { ^ F } {}
    ^ ( locked_apply [SysState b] . m sys \ inout SysState s → b {
        : i idx ( ofd_index s ofd )
        ? == idx -1 { ^ F } {}
        ( vec_update [OfdEnt] . s ofds idx \ inout OfdEnt e → v {
            = . e nopen - . e nopen 1
        } )
        : ~ OfdEnt e2 ( vec_at [OfdEnt] . s ofds idx )
        ? <= . e2 nopen 0 {
            ?? ( vec_remove [OfdEnt] . s ofds idx ) { F → {} T _ → {} }
            ^ T
        } {
            ^ F
        }
    } )
}

// Try to set the lock on an OFD. want: 0 = LOCK_UN, 1 = LOCK_SH,
// 2 = LOCK_EX. Returns 0 acquired/released, 1 contended, -1 unknown
// OFD. A lock converts in place (flock(2): "a lock may be converted
// ... by a further flock() call on the same fd"); the conversion
// conflicts with every other OFD's lock on the same file exactly
// like a fresh acquisition — the caller's own previous lock mode is
// overwritten only on success, so a failed conversion keeps the old
// lock (the kernel drops it; documented approximation, no
// workload converts under contention).
@ sys_ofd_lock Machine m i ofd i want → i {
    ^ ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : i idx ( ofd_index s ofd )
        ? == idx -1 { ^ -1 } {}
        ? == want 0 {
            ( vec_update [OfdEnt] . s ofds idx \ inout OfdEnt e → v { = . e lock 0 } )
            ^ 0
        } {}
        : ~ OfdEnt me ( vec_at [OfdEnt] . s ofds idx )
        : ~ b conflict F
        : ~ i j 0
        ~ < j ( vec_len [OfdEnt] . s ofds ) {
            ? != j idx {
                : ~ OfdEnt o ( vec_at [OfdEnt] . s ofds j )
                ? & == . o body . me body != . o lock 0 {
                    ? | == . o lock 2 == want 2 { = conflict T } {}
                } {}
            } {}
            = j + j 1
        }
        ? conflict { ^ 1 } {}
        ( vec_update [OfdEnt] . s ofds idx \ inout OfdEnt e → v { = . e lock want } )
        ^ 0
    } )
}

// fork: a deep copy of the machine at the fork instant. The child
// gets its own window (vec_clone), its own fd table (vec_clone →
// element mem_dup: scalars copied, pipe/socket/string handles SHARED
// exactly like the kernel shares the underlying objects), and ONLY
// the forking thread — parked siblings and their wait state never
// leak into the child. The caller increments the pipe end counts for
// the inherited fds and sets the child's clear_tid/CHILD_SETTID
// writes. Measured cost: vec_clone 64 MiB = 40 ms, 512 MiB = 325 ms.
@ machine_fork_copy inout Machine m i child_pid → Machine {
    : Cpu c ( cpu_new )
    = . c x ( vec_clone [i] . . m cpu x )
    = . c f ( vec_clone [i] . . m cpu f )
    = . c sp . . m cpu sp
    = . c pc . . m cpu pc
    = . c nzcv . . m cpu nzcv
    = . c tpidr_el0 . . m cpu tpidr_el0
    = . c tpidr2_el0 . . m cpu tpidr2_el0
    = . c tid child_pid
    = . c tstate 0
    = . c wait_addr -1
    = . c wait_fd -1
    = . c clear_tid 0
    = . c exit_code 0
    = . c pend_op 0
    = . c pend_fd -1
    = . c pend_buf 0
    = . c wait_deadline 0
    = . c wait_ev 0
    = . c sigmask . . m cpu sigmask
    = . c alt_sp . . m cpu alt_sp
    = . c alt_size . . m cpu alt_size
    ( vec_set [i] . c x 0 0 )  // fork returns 0 in the child
    ^ @ Machine {
        c
        ( mem_fork . m mem )
        . m fuel
        . m trace
        ``
        0
        0
        0
        . m capture
        ( vec_new [u] )
        ( vec_new [u] )
        ( vec_new [i] )
        ( string_clone . m root )
        ( string_clone . m tmp )
        ( string_clone . m home )
        ( string_clone . m cwd )
        ( string_clone . m prog )
        ( vec_clone [GuestFd] . m fds )
        ( vec_clone [u] . m fd_data )
        ( vec_clone [u] . m fd_names )
        . m brk_start
        . m brk_cur
        . m mmap_cur
        . m mmap_top
        ( vec_clone [i] . m room )
        child_pid
        ( vec_new [Cpu] )
        . m next_tid
        . m strace
        ( mem_dup . m sys )
        ( vec_new [Machine] )
        F
        F
        ( vec_new [SharedMap] )
        ( signals_copy . m signals )
        ( mem_dup . m input )
        ( decoded_none )
        F
        . m precise
        ( vec_new [i] )
        0
        . m moved
        0
        0
        ( vec_clone [i] . m areas )
        ( vec_clone [i] . m devices )
        . m net
        . m multi
    }
}

// The guest struct-stat fields, composed from the host FileStat at
// open time (guestfs.nu). All scalars, so a copy is a plain bitwise
// copy.
: GStat {
    i dev
    i ino
    i mode
    i nlink
    i uid
    i gid
    i rdev
    i size
    i blksize
    i blocks
    i atime
    i atime_ns
    i mtime
    i mtime_ns
    i ctime
    i ctime_ns
}

@ gstat_zero → GStat {
    ^ @ GStat { 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 }
}

// One guest file descriptor. kind: 0 free, 1 file, 2 dir, 3 stdin,
// 4 stdout, 5 stderr, 6 TCP socket (socket proxy). File contents
// live in the machine's fd_data arena at off (size bytes); dir entry
// names live in the fd_names arena at off (size NUL-terminated names)
// — the arenas keep the descriptor itself free of owned Vec fields, so
// reading one never conflicts with updating another. The root is
// read-only, so nothing ever writes through an fd. st carries the
// guest struct-stat fields.
//
// kind 6 carries the host connection: conn is the TcpConn handle (the
// runtime's counted handle — copies are refcounted by the compiler,
// and the last copy closing releases the host connection), sfamily /
// sport / saddr are the PEER address (family, port and IPv4 in host
// byte order) as connect() gave them, sstate is 0 fresh / 1 connected /
// 2 connect-failed, soerror the stored connect errno for
// getsockopt(SO_ERROR), and sflags bit 0 = the guest asked for
// O_NONBLOCK (emulated: reads time out to EAGAIN), bit 1 = CLOEXEC
// (bookkeeping only until exec exists).
: GuestFd {
    i kind
    i pos
    i flags
    i off
    i size
    GStat st
    String path
    TcpConn conn
    i sfamily
    i sport
    i saddr
    i sstate
    i soerror
    i sflags
    i eval  // kind 7 (eventfd): its number
    i body  // kinds 1/11: the file's content (files.nu)
    //; kind 9 (pipe): the shared pipe state; 7: the counter, in head;
    //; 6 (socket): what a poll has read ahead
    ( Locked PipeState ) pipe
    i pdir  // kind 9: 0 read end, 1 write end
    i ofd  // kinds 1/11 (files): the open-file-description id
    //; dup/fork copy it, fresh opens allocate
}

// Memory that stands for a part of a file (MAP_SHARED, writable). The file gets
// it when somebody could look: see shared_sync in files.nu.
: SharedMap {
    i addr
    i len
    i body
    i off
    b writes  // what is written here goes to the file
    b may  // mprotect can make it so
    ( Vec u ) seen  // what the memory held when it was last compared
}

// What a process does about signals: see signal.nu.
: Signals {
    ( Vec i ) handler  // by signal number; 0 the default, 1 ignore
    ( Vec i ) flags
    ( Vec i ) restorer
    ( Vec i ) mask
    i pending
    i alarm_at  // when SIGALRM is due, in ms; 0 = never
    i alarm_every
}

@ signals_none → Signals {
    ^ @ Signals { ( vec_zeroed [i] 65 ) ( vec_zeroed [i] 65 ) ( vec_zeroed [i] 65 ) ( vec_zeroed [i] 65 ) 0 0 0 }
}

// for a child: it does the same, and nothing waits for it
@ signals_copy Signals s → Signals {
    ^ @ Signals { ( vec_clone [i] . s handler ) ( vec_clone [i] . s flags ) ( vec_clone [i] . s restorer ) ( vec_clone [i] . s mask ) 0 0 0 }
}

// after execve: what was handled is the default again, what was ignored stays
@ signals_exec inout Signals s → v {
    : ~ i k 1
    ~ < k 65 {
        ? > ( vec_at [i] . s handler k ) 1 { ( vec_set [i] . s handler k 0 ) } {}
        ( vec_set [i] . s flags k 0 )
        ( vec_set [i] . s mask k 0 )
        = k + k 1
    }
}

: Machine {
    Cpu cpu
    Mem mem
    i fuel  // instructions left before the fuel stop
    b trace
    s stop
    i exit_code
    i bad_word  // the word that did not decode
    i steps  // instructions executed
    b capture
    ( Vec u ) out
    ( Vec u ) err
    ( Vec i ) bad_syscalls  // first distinct unknown syscall numbers
    String root  // host root for the guest fs (empty = none)
    String tmp  // host dir mapped at guest /tmp, writable (empty = none)
    String home  // host dir mapped at guest $HOME (/home/guest), writable (empty = none)
    String cwd  // guest cwd, absolute
    String prog  // argv[0] as given
    ( Vec GuestFd ) fds
    ( Vec u ) fd_data  // arena of open files' contents
    ( Vec u ) fd_names  // arena of open dirs' entry names, NUL-separated
    i brk_start
    i brk_cur
    i mmap_cur
    i mmap_top  // where the part for mappings ends
    ( Vec i ) room  // free stretches above mmap_cur: room.nu
    i pid
    ( Vec Cpu ) parked  // spike: all non-current threads (runnable + blocked)
    i next_tid  // next thread id to hand out from clone
    b strace  // --strace: log every syscall (args + return) to stderr
    ( Locked SysState ) sys  // shared system state (one share per process)
    ( Vec Machine ) spawned  // fork children built by handlers, drained by the run loop
    b other_runnable  // set by the run loop — another process has a runnable thread
    b others_live  // set by the run loop — another process has live threads
    ( Vec SharedMap ) shared  // files mapped to be written
    Signals signals
    BufReader input  // the host's standard input, one reader for all
    ( Vec i ) decoded  // the interpreter's cache of decoded words
    b yielded  // sched_yield: the slice ends here
    b precise  // a handler of SIGSEGV is there: see regs_keep in interp.nu
    ( Vec i ) kept
    i links  // symbolic links a path has gone through already, for the next walk
    i moved  // how many of SysState.moves its directories have followed
    i links_seen  // and after the last one
    i unwritten  // files the host had not taken when machine_run ended
    ( Vec i ) areas  // device and inode of root, tmp and home, as they were given
    ( Vec i ) devices  // of the host, in turn: number, and 1 when a guest does not see it
    b net  // may it open connections? machine_set_net
    b multi  // T under the multi-process run loop (system-wide deadlock detection)
}

@ guest_fd_new → GuestFd {
    ^ @ GuestFd {
        0 0 0 0 0
        ( gstat_zero )
        ( string_from `` )
        ( tcp_conn_none )
        0 0 0 0 0 0
        0
        0
        ( locked_new [PipeState] @ PipeState { ( vec_new [u] ) 0 0 0 } )
        0
        0
    }
}

// A stdio descriptor: only the kind matters (fstat on 0/1/2 asks the
// host about the real descriptor).
@ guest_fd_stdio i kind → GuestFd {
    : ~ GuestFd g ( guest_fd_new )
    = . g kind kind
    ^ g
}

// An empty decode cache: no word is -1 shifted down.
@ decoded_none → ( Vec i ) {
    : ( Vec i ) v ( vec_zeroed [i] 8192 )
    : ~ i k 0
    ~ < k 8192 {
        ( vec_set [i] v k -1 )
        = k + k 1
    }
    ^ v
}

@ machine_new i mem_size i fuel b trace → Machine {
    : ( Vec ProcEntry ) procs0 ( vec_new [ProcEntry] )
    ( vec_push [ProcEntry] procs0 @ ProcEntry { 1 0 0 0 0 } )
    : ~ Machine m @ Machine {
        ( cpu_new )
        ( mem_new mem_size )
        fuel
        trace
        ``
        0
        0
        0
        F
        ( vec_new [u] )
        ( vec_new [u] )
        ( vec_new [i] )
        ( string_from `` )
        ( string_from `` )
        ( string_from `` )
        ( string_from `/` )
        ( string_from `` )
        ( vec_new [GuestFd] )
        ( vec_new [u] )
        ( vec_new [u] )
        0
        0
        0
        0
        ( vec_new [i] )
        1
        ( vec_new [Cpu] )
        2
        F
        ( locked_new [SysState] @ SysState { 2 0 procs0 1 ( vec_new [OfdEnt] ) ( vec_new [FileBody] ) ( vec_new [i] ) ( vec_new [String] ) ( vec_new [u] ) } )
        ( vec_new [Machine] )
        F
        F
        ( vec_new [SharedMap] )
        ( signals_none )
        ( bufreader_stdin )
        ( decoded_none )
        F
        F
        ( vec_new [i] )
        0
        0
        0
        0
        ( vec_zeroed [i] 6 )
        ( vec_new [i] )
        F
        F
    }
    ( vec_push [GuestFd] . m fds ( guest_fd_stdio 3 ) )
    ( vec_push [GuestFd] . m fds ( guest_fd_stdio 4 ) )
    ( vec_push [GuestFd] . m fds ( guest_fd_stdio 5 ) )
    ^ m
}

// How many instructions a thread runs before another gets its turn.
: i TIME_SLICE 50000

// The end of a slice: the next thread that can run, if there is one. A thread
// waiting in ppoll looks again, and one whose time has come wakes.
@ machine_rotate inout Machine m → v {
    ? == ( vec_len [Cpu] . m parked ) 0 { ^ v } {}
    : b polled ( machine_resume_poller m )
    : i due ( machine_wake_due m )
    : i next ( machine_runnable m )
    ? >= next 0 { ( machine_switch m next ) } {}
}

@ machine_running Machine m → b {
    ^ != ( nurl_str_eq . m stop `` ) 0
}

// Stop on the memory fault recorded in mem (once).
@ machine_stop_fault inout Machine m → v {
    ? ( nurl_str_eq . m stop `` ) {
        = . m stop . . m mem fault
    } {}
}

// The canonical path of a host directory the guest is given. The walk in
// guestfs.nu does not follow links, so a DIR that is itself a link has to
// be resolved here. Empty stays empty: that area does not exist.
@ host_dir String dir → String {
    ? == ( string_len dir ) 0 { ^ ( string_clone dir ) } {}
    ?? ( path_canonical ( path_new ( string_data dir ) ) ) {
        T p → { ^ ( string_from ( path_str p ) ) }
        F → { ^ ( string_clone dir ) }
    }
}

// Let the guest open TCP connections, to anywhere the host can reach.
@ machine_set_net inout Machine m b net → v { = . m net net }

// How many processes a guest can have at a time: each has a window of its own.
: i PROCESS_LIMIT 64

// Remember which directory an area is, so that no other can take its place.
@ area_mark inout Machine m i at String dir → v {
    ( vec_set [i] . m areas at 0 )
    ( vec_set [i] . m areas + at 1 0 )
    ? == ( string_len dir ) 0 { ^ v } {}
    ?? ( fs_lstat ( string_data dir ) ) {
        F e → {}
        T st → {
            ( vec_set [i] . m areas at . st dev )
            ( vec_set [i] . m areas + at 1 . st ino )
        }
    }
}

// Configure the guest filesystem root and the program path. The root
// is stripped of trailing slashes; an empty root leaves the guest
// without a filesystem (path syscalls return ENOENT).
@ machine_set_root inout Machine m String root String prog → v {
    = . m root ( host_dir root )
    ( area_mark m 0 . m root )
    = . m prog ( string_clone prog )
}

// map the guest /tmp to a host directory, writable and confined
// like the root (same segment walk and symlink checks). Empty leaves
// the guest without a writable area.
@ machine_set_tmp inout Machine m String tmp → v {
    = . m tmp ( host_dir tmp )
    ( area_mark m 2 . m tmp )
}

// map the guest $HOME (the canonical guest path /home/guest, see
// guestfs.nu) to a host directory, writable and confined exactly like
// --tmp. Empty leaves the guest without a home area. When set, the
// initial env rewrites HOME to /home/guest (main.nu) so the guest
// view is deterministic and no host path leaks into the guest env.
@ machine_set_home inout Machine m String home → v {
    = . m home ( host_dir home )
    ( area_mark m 4 . m home )
}

// Set up the brk heap and the mmap allocator after the ELF is loaded:
// brk starts at the page-aligned end of the last PT_LOAD segment; mmap
// allocates top-down below a 1 MiB stack reserve at the window top.
@ machine_set_brk inout Machine m i brk_end → v {
    : i start & + brk_end 4095 ~ 4095
    = . m brk_start start
    = . m brk_cur start
    : i top - . . m mem size 1048576
    = . m mmap_cur ? < top start start top
    = . m mmap_top . m mmap_cur
    = . m room ( vec_new [i] )
}

// ── threads ──────
// One memory window, N Cpus. Machine.cpu is the running thread;
// Machine.parked holds every other thread (runnable and blocked).
// Switching moves the two Cpu values (NURL move semantics — probed:
// field move-out, vec_remove, reassign, vec_push all move, never
// alias). Scheduling happens only when the running thread blocks or
// exits (futex WAIT, eventfd read at 0, thread exit), and at the end of
// a time slice (machine_rotate).

// Index of the first runnable parked thread, or -1.
@ machine_runnable inout Machine m → i {
    : ~ i k 0
    ~ < k ( vec_len [Cpu] . m parked ) {
        : ~ i st -1
        ?? ( vec_get [Cpu] . m parked k ) {
            F → {}
            T c → { = st . c tstate }
        }
        ? == st 0 { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// How many parked threads are still alive (tstate != 2).
@ machine_live inout Machine m → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [Cpu] . m parked ) {
        : ~ i st 2
        ?? ( vec_get [Cpu] . m parked k ) {
            F → {}
            T c → { = st . c tstate }
        }
        ? != st 2 { = n + n 1 } {}
        = k + k 1
    }
    ^ n
}

// Exchange the running cpu with parked[i]; the old current is parked
// again unless it exited (tstate 2), in which case it is dropped.
@ machine_switch inout Machine m i i → v {
    : ~ Cpu cur ( cpu_new )
    = cur . m cpu
    ?? ( vec_remove [Cpu] . m parked i ) {
        F → {}
        T nxt → { = . m cpu nxt }
    }
    // whoever runs meanwhile may write what this thread has marked
    = . cur watched -1
    ? != . cur tstate 2 {
        ( vec_push [Cpu] . m parked cur )
    } {}
}

// Find a ppoll-parked thread (pend_op 3) among the parked and make it
// runnable again; returns T when one was resumed. A parked poller is
// never part of a deadlock: its PC was rewound to the svc, so on
// resume it re-executes the poll and answers with the then-current
// readiness, an inline probe wait, or its timeout.
@ machine_resume_poller inout Machine m → b {
    : ~ i k 0
    ~ < k ( vec_len [Cpu] . m parked ) {
        : ~ i po 0
        : ~ i st 0
        ?? ( vec_get [Cpu] . m parked k ) {
            F → {}
            T c → { = po . c pend_op = st . c tstate }
        }
        ? & == po 3 != st 2 {
            ( vec_update [Cpu] . m parked k \ inout Cpu p → v { = . p tstate 0 } )
            ^ T
        } {}
        = k + k 1
    }
    ^ F
}

// ── timed futex waiters ──────────────────────────────
// A parked thread with wait_deadline != 0 asked for a timed wait; the
// kernel wakes it with -ETIMEDOUT when the deadline passes. Deadlines
// are absolute realtime ms (relative monotonic timeouts are converted
// at park time — drift ignored, documented approximation).

// Is any parked thread's deadline due right now?
@ machine_due inout Machine m → b {
    : i now ( now_ms )
    : ~ i k 0
    ~ < k ( vec_len [Cpu] . m parked ) {
        : ~ i st 0
        : ~ i dl 0
        ?? ( vec_get [Cpu] . m parked k ) {
            F → {}
            T c → { = st . c tstate = dl . c wait_deadline }
        }
        ? & == st 1 & != dl 0 <= dl now { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Wake the earliest due parked timed waiter with -ETIMEDOUT (110);
// returns its parked index, or -1 when none is due.
// PC-rewound waiters (ppoll/wait4/pipe read+write, pend_op 3..6)
// re-execute their svc on resume and recompute the result from the
// registers — a deadline wake must NOT write -ETIMEDOUT into x0
// there (x0 still holds a syscall ARGUMENT, not a return slot).
// Only futex/eventfd waiters (pend_op 0/1) take -ETIMEDOUT as their
// result.
@ cpu_rewindable i pend_op → b {
    ^ | | == pend_op 3 == pend_op 4 | == pend_op 5 | == pend_op 6 == pend_op 7
}

@ machine_wake_due inout Machine m → i {
    : i now ( now_ms )
    : ~ i best -1
    : ~ i earliest 0
    : ~ i k 0
    ~ < k ( vec_len [Cpu] . m parked ) {
        : ~ i st 0
        : ~ i dl 0
        ?? ( vec_get [Cpu] . m parked k ) {
            F → {}
            T c → { = st . c tstate = dl . c wait_deadline }
        }
        ? & & == st 1 != dl 0 <= dl now {
            ? | == best -1 < dl earliest {
                = best k
                = earliest dl
            } {}
        } {}
        = k + k 1
    }
    ? == best -1 { ^ -1 } {}
    ( vec_update [Cpu] . m parked best \ inout Cpu p → v {
        = . p tstate 0
        = . p wait_deadline 0
        = . p wait_addr -1
        ? ! ( cpu_rewindable . p pend_op ) { ( cpu_timed_out p ) } {}
    } )
    ^ best
}

// Earliest future deadline among the timed waiters, 0 when none.
@ machine_earliest_deadline inout Machine m → i {
    : ~ i earliest ? == . . m cpu tstate 1 . . m cpu wait_deadline 0
    : ~ i k 0
    ~ < k ( vec_len [Cpu] . m parked ) {
        : ~ i st 0
        : ~ i dl 0
        ?? ( vec_get [Cpu] . m parked k ) {
            F → {}
            T c → { = st . c tstate = dl . c wait_deadline }
        }
        ? & == st 1 != dl 0 {
            ? | == earliest 0 < dl earliest { = earliest dl } {}
        } {}
        = k + k 1
    }
    ^ earliest
}

// Run after every step: when the running thread blocked or exited,
// switch to a runnable thread. Stops with named reasons when nothing
// can run: the last thread exiting stops the machine with its exit
// code; everyone blocked is a deadlock — unless a ppoll-parked thread
// exists, which always gets resumed instead (see machine_resume_poller).
// True when this machine is the only live one AND has no undrained
// fork children. The run loop's other_runnable/others_live flags are
// turn-start snapshots, so a fork that happened mid-turn (the child
// still sits in . spawned) must also count here — otherwise a
// ppoll-parked parent would be resumed inline and spin in its poll
// loop while the child never gets scheduled.
@ machine_alone Machine m → b {
    ? | . m other_runnable . m others_live { ^ F } {}
    ? > ( vec_len [Machine] . m spawned ) 0 { ^ F } {}
    ^ T
}

@ machine_schedule inout Machine m → v {
    ? == . . m cpu tstate 0 { ^ v } {}
    ? == . . m cpu tstate 2 {
        ? == ( machine_live m ) 0 {
            = . m exit_code . . m cpu exit_code
            = . m stop `exit`
            ^ v
        } {}
    } {}
    : i i ( machine_runnable m )
    ? >= i 0 {
        ( machine_switch m i )
        ^ v
    } {}
    // Timed futex waiters whose deadline has passed wake with
    // -ETIMEDOUT — the current thread first, then a parked one. This
    // must come before the poller resume: a parked poller would
    // otherwise starve them (glibc's resolver threads park
    // on timed WAIT_BITSET waits that the kernel expires).
    ? & & == . . m cpu tstate 1 != . . m cpu wait_deadline 0 <= . . m cpu wait_deadline ( now_ms ) {
        = . . m cpu tstate 0
        = . . m cpu wait_deadline 0
        = . . m cpu wait_addr -1
        ? ! ( cpu_rewindable . . m cpu pend_op ) { ( cpu_timed_out . m cpu ) } {}
        ^ v
    } {}
    : i due ( machine_wake_due m )
    ? >= due 0 {
        ( machine_switch m due )
        ^ v
    } {}
    // Nothing runnable. Resume a ppoll-parked thread rather than
    // declaring a deadlock — the current thread first, then a parked
    // one. (curl's main loop polls the eventfd its resolver
    // threads write; without this the poller busy-loops and starves
    // them.) only when this machine is the ONLY live one — with
    // other processes alive the run loop switches away instead and
    // resumes parked waiters by generation counter (sys_ev), so a
    // poller can never spin in a park-resume loop starving another
    // process. Single-process runs (both flags F) behave exactly as
    // before.
    ? ( machine_alone m ) {
        ? == . . m cpu pend_op 3 {
            = . . m cpu tstate 0
            ^ v
        } {}
        ? ( machine_resume_poller m ) {
            : i j ( machine_runnable m )
            ? >= j 0 { ( machine_switch m j ) ^ v } {}
        } {}
        // Only timed waiters remain: idle like the OS would — sleep until
        // the earliest deadline, then wake that thread with -ETIMEDOUT.
        // Among several processes, and with an alarm, system_idle does that.
        : i dl ? . m multi 0 ( machine_earliest_deadline m )
        ? != dl 0 {
            : i now ( now_ms )
            ? > dl now { ( sleep_ms - dl now ) } {}
            // the one it belongs to, this thread or another, is due now
            ( machine_schedule m )
            ^ v
        } {}
    } {}
    // other processes are alive or a fork child is waiting to be
    // drained — leave the current thread parked and let the run loop
    // schedule another process (or resume this one later by
    // generation counter). Never a deadlock here.
    ? ! ( machine_alone m ) { ^ v } {}
    // under the multi-process run loop the system-wide idle scan
    // decides deadlock, not this machine in isolation.
    ? . m multi { ^ v } {}
    = . m stop `all threads blocked`
}
