// src/proc.nu — a Linux process on a machine: what its system calls share.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/rng.nu`
$ `run.nu`

// An open file description, with a file only for FD_FILE: the three standard
// streams are the embedder's.
: GFile { i kind ? PFile f i pos }

: i FD_FREE 0
: i FD_IN 1
: i FD_OUT 2
: i FD_ERR 3
: i FD_FILE 4

// how many descriptors a process may have open
: i FD_MAX 256

// a directory: its path without links and as it was named, both from the root
// and ending in `/`; the working directory then, for relative names; and which
// directory it was when the process got it
: Root { String path String named String from i dev i ino }

: Proc {
    Machine m
    ( Vec i ) st  // the words below
    ( Vec GFile ) files
    ( Vec Root ) roots  // the directories the process may read
    ( Vec i ) unknown  // numbers of the system calls nobody answered
    ( Vec i ) actions  // per signal what sigaction set: handler, flags, mask
    Rng rng  // entropy when time and entropy are not the host's
    // What the program reads from descriptor 0 comes from here: append up to so
    // many bytes, and return how many, 0 at the end, or a negative error number.
    ( @ i i ( Vec u ) ) input
    // What it writes to 1 or 2 goes here, with that number. Returns how many
    // bytes were taken, or a negative error number.
    ( @ i i ( Vec u ) ) output
}

// the words of a process
: i P_BRK 0
: i P_BRK_MIN 1
: i P_EXIT 2
: i P_DONE 3
// the signal that ended it, 0 for none
: i P_SIGNAL 4
// where the next mapping goes: below this address
: i P_MAP_TOP 5
: i P_MAP_MAX 6
// 0: clocks and random bytes come from the host. 1: from the instruction
// count and a fixed seed.
: i P_FIXED 7
// the host's clock when the process was made, and how long it has slept or
// waited for input since
: i P_SINCE 8
: i P_SLEPT 9
: i P_SIGMASK 10  // the signals it has blocked
: i P_WORDS 11

: i SIGNALS 64

// error numbers, as Linux numbers them
: i ENOENT 2
: i EIO 5
: i EBADF 9
: i ENOMEM 12
: i EACCES 13
: i EEXIST 17
: i EFAULT 14
: i ENOTDIR 20
: i EINVAL 22
: i EMFILE 24
: i ENAMETOOLONG 36
: i ETIMEDOUT 110
: i EPERM 1
: i ESRCH 3
: i ENOTTY 25
: i ENXIO 6
: i ESPIPE 29
: i EAGAIN 11
: i ENOSYS 38
: i ENOTSUP 95

@ std_stream i kind → GFile { ^ @ GFile { kind @ ?PFile { F } 0 } }

@ proc_new Machine m ( @ i i ( Vec u ) ) input ( @ i i ( Vec u ) ) output → Proc {
    : ( Vec GFile ) files ( vec_new [GFile] )
    ( vec_push [GFile] files ( std_stream FD_IN ) )
    ( vec_push [GFile] files ( std_stream FD_OUT ) )
    ( vec_push [GFile] files ( std_stream FD_ERR ) )
    : ( Vec i ) st ( vec_zeroed [i] P_WORDS )
    ( vec_put [i] st P_SINCE ( monotonic_ns ) )
    ^ @ Proc { m st files ( vec_new [Root] ) ( vec_new [i] ) ( vec_zeroed [i] * SIGNALS 3 ) ( rng_seed 1 ) input output }
}

// Let the process read what lies under a directory; without one it can open
// no file at all. F, with nothing allowed, when there is none of that name.
// Its reads wait for the storage there, on the thread that runs the machine.
@ proc_allow_dir Proc p s dir → b {
    : String path ?? ( path_canonical ( path_new dir ) ) { T c → ( string_from ( path_str c ) ) F _ → { ^ F } }
    : FileStat st ?? ( fs_stat ( string_data path ) ) { T x → x F _ → { ^ F } }
    ? ! ( stat_is_dir st ) { ^ F } {}
    ? ! ( string_ends_with path `/` ) { ( string_push_str path `/` ) } {}
    : String from ?? ( path_canonical ( path_new `.` ) ) { T c → ( string_from ( path_str c ) ) F _ → ( string_from `/` ) }
    : String named ( spelled_out from ( string_from dir ) )
    ( vec_push [Root] . p roots @ Root { path named from . st dev . st ino } )
    ^ T
}

// A name from the root on, ending in `/`, without `.` and `..`, by its text
// alone: nobody asks the host. Relative names start at `from`.
@ spelled_out String from String name → String {
    : ( Vec String ) parts ( vec_new [String] )
    ? ! ( string_starts_with name `/` ) { ( __spell parts from ) } {}
    ( __spell parts name )
    : String whole ( string_from `/` )
    ~ x parts {
        ( string_append whole x )
        ( string_push_char whole 47 )
    }
    ^ whole
}

@ __spell ( Vec String ) parts String name → v {
    : i n ( string_len name )
    : ~ String part ( string_new )
    : ~ i k 0
    ~ <= k n {
        : i c ? == k n 47 ( string_get name k )
        ? == c 47 {
            : s x ( string_data part )
            ? != 0 ( nurl_str_eq x `..` ) { : ?String _last ( vec_pop [String] parts ) } {
                ? & > ( string_len part ) 0 == 0 ( nurl_str_eq x `.` ) { ( vec_push [String] parts ( string_clone part ) ) } {}
            }
            = part ( string_new )
        } { ( string_push_char part c ) }
        = k + k 1
    }
}

// Have clocks count instructions and random bytes come from a fixed seed, for
// tests and for runs that are to be repeated. Not for a program whose secrets
// matter: anybody can work the bytes out. Loading a program takes some of
// them, so this comes before it.
@ proc_deterministic Proc p → v { ( pset p P_FIXED 1 ) }

@ pst Proc p i k → i { ^ ( vec_at [i] . p st k ) }

@ pset Proc p i k i x → v { ( vec_put [i] . p st k x ) }

// The process has been doing nothing since `began`, by the host's clock.
@ proc_idled Proc p i began → v {
    ? == ( pst p P_FIXED ) 0 { ( pset p P_SLEPT + ( pst p P_SLEPT ) - ( monotonic_ns ) began ) } {}
}

// Could [buf, buf + n) be the program's, by the addresses alone? Linux asks
// that of a whole buffer first, whatever part of it a call then uses.
@ user_range Proc p i buf i n → b {
    : i top << 1 & ( ctl . p m M_BITS ) 63
    ^ & & & >= n 0 >= buf 0 <= n top <= buf - top n
}

// The most that Linux moves in one call, of n bytes counted without a sign.
@ once i n → i { ^ ? | < n 0 > n 2147479552 2147479552 n }

@ sys_arg Proc p i k → i { ^ ( reg_get . p m + 10 k ) }
