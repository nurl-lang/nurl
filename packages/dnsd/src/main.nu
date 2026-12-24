// packages/dnsd/src/main.nu — dnsd, an authoritative DNS server.
//
// The shell around the engine: it opens the sockets, gives up its rights,
// reads the zones, and then waits, receives, asks the engine and sends, on
// one thread. What it asks of the system is stdlib/std/hostio.nu's calls,
// the clock, standard output and standard error.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hostio.nu`
$ `stdlib/std/time.nu`
$ `nums.nu`
$ `buffers.nu`
$ `zone.nu`
$ `load.nu`
$ `query.nu`
$ `answer.nu`
$ `rate.nu`
$ `udp.nu`
$ `tcp.nu`
$ `files.nu`

: i SECOND 1000000000

// ── options ─────────────────────────────────────────────────────

: i O_PORT 0
: i O_RATE 1  // responses a second of one kind to one network; 0: no limit
: i O_CONNS 2  // TCP connections at once
: i O_PER_NET 3  // of one network
: i O_IDLE 4  // seconds
: i O_CHECK 5  // 1: read the zones and end
: i O_LISTEN 6  // how many addresses were named
: i O_ZONES 7  // how many zones
: i O_SHARED 8  // 1: other processes may have the port too
: i O_SLOTS 9

@ usage → v {
    ( nurl_print `dnsd — an authoritative DNS server\n\nusage: dnsd [options] <zone> <file> [<zone> <file>]...\n\n` )
    ( nurl_print `  --listen <address>     a numeric address to serve on; may be given again\n                         (default: every address, IPv6 and IPv4)\n` )
    ( nurl_print `  --port <n>             default 53\n` )
    ( nurl_print `  --user <name>          become this user once the sockets are open\n` )
    ( nurl_print `  --rate <n>             UDP responses a second of one kind to one network\n                         (/24, /56); default 200, 0: no limit\n` )
    ( nurl_print `  --tcp-connections <n>  at once; default 100\n` )
    ( nurl_print `  --tcp-per-network <n>  at once from one network; default 20\n` )
    ( nurl_print `  --tcp-idle <seconds>   for a request to be here whole, or a response taken;\n                         default 10\n` )
    ( nurl_print `  --share-port           let other processes serve on the port too, one a core\n                         (SO_REUSEPORT)\n` )
    ( nurl_print `  --check                read the zones, say what is wrong, and end\n` )
    ( nurl_print `  --version, --help\n\nSIGHUP reads the zone files again and serves them if every one is good.\nSIGTERM and SIGINT end the server.\n` )
}

@ is s a s b → b { ^ != 0 ( nurl_str_eq a b ) }

// The slot an option with a number sets, or -1.
@ _number_slot s arg → i {
    ? ( is arg `--port` ) { ^ O_PORT } {}
    ? ( is arg `--rate` ) { ^ O_RATE } {}
    ? ( is arg `--tcp-connections` ) { ^ O_CONNS } {}
    ? ( is arg `--tcp-per-network` ) { ^ O_PER_NET } {}
    ? ( is arg `--tcp-idle` ) { ^ O_IDLE } {}
    ^ -1
}

@ _least i slot → i { ^ ? == slot O_RATE 0 1 }

@ _most i slot → i {
    ? == slot O_PORT { ^ 65535 } {}
    ? | == slot O_CONNS == slot O_PER_NET { ^ 10000 } {}
    ^ 1000000
}

// A text as a number from the least to the most the option takes, or -1.
@ _option_number s text i slot → i {
    : ( Vec u ) t ( vec_new [u] )
    ( text_bytes text t )
    : i n ( number t 0 ( vec_len [u] t ) ( _most slot ) )
    ^ ? < n ( _least slot ) -1 n
}

@ options_new → ( Vec i ) {
    : ( Vec i ) o ( vec_new [i] )
    ( zeros o O_SLOTS )
    ( put o O_PORT 53 )
    ( put o O_RATE 200 )
    ( put o O_CONNS 100 )
    ( put o O_PER_NET 20 )
    ( put o O_IDLE 10 )
    ^ o
}

// How many words the option at `k` takes, or 0 when it is none.
@ _option_words s arg → i {
    ? | ( is arg `--listen` ) ( is arg `--user` ) { ^ 2 } {}
    ? >= ( _number_slot arg ) 0 { ^ 2 } {}
    ^ ? | ( is arg `--check` ) ( is arg `--share-port` ) 1 0
}

@ _say_of s what s arg → v {
    ( nurl_eprint `dnsd: ` )
    ( nurl_eprint what )
    ( nurl_eprintln arg )
}

@ _complain s what s arg → i {
    ( _say_of what arg )
    ( nurl_eprintln `dnsd: --help says what it takes` )
    ^ -1
}

// Read the option at `k`, with the word after it. -1 when it is wrong.
@ _set_option ( Vec i ) o i k → i {
    : s arg ( nurl_argv_get k )
    : i slot ( _number_slot arg )
    ? >= slot 0 {
        : s next ( nurl_argv_get + k 1 )
        : i n ( _option_number next slot )
        ? < n 0 { ^ ( _complain `not a number this option takes: ` arg ) } {}
        ( put o slot n )
    } {}
    ? ( is arg `--listen` ) { ( put o O_LISTEN + ( num o O_LISTEN ) 1 ) } {}
    ? ( is arg `--check` ) { ( put o O_CHECK 1 ) } {}
    ? ( is arg `--share-port` ) { ( put o O_SHARED 1 ) } {}
    ^ 0
}

// Read the command line. 0 to go on, 1 when it is answered (--help), -1
// when it is wrong.
@ read_options ( Vec i ) o → i {
    : i argc ( nurl_argv_count )
    : ~ i k 1
    ~ < k argc {
        : s arg ( nurl_argv_get k )
        ? ( is arg `--help` ) { ( usage ) ^ 1 } {}
        ? ( is arg `--version` ) { ( nurl_print `dnsd ` ) ( nurl_println ( pkg_version ) ) ^ 1 } {}
        : i words ( _option_words arg )
        ? & == words 0 != 0 ( nurl_str_starts arg `--` ) { ^ ( _complain `an unknown option: ` arg ) } {}
        ? & != words 1 >= + k 1 argc { ^ ( _complain `something must follow ` arg ) } {}
        ? > words 0 {
            ? < ( _set_option o k ) 0 { ^ -1 } {}
        } { ( put o O_ZONES + ( num o O_ZONES ) 1 ) }
        = k + k ? == words 1 1 2
    }
    ^ 0
}

// ── zones ───────────────────────────────────────────────────────

@ _say_zone_error s file i line i e → v {
    ( nurl_eprint `dnsd: ` )
    ( nurl_eprint file )
    ? > line 0 { ( nurl_eprint `:` ) ( nurl_eprint_int line ) } {}
    ( nurl_eprint `: ` )
    ( nurl_eprintln ( zone_error_text e ) )
}

// Read one zone's file into the Vecs of an image. Is it good?
@ _load_zone s zone s file ( Vec u ) names ( Vec i ) nodes ( Vec i ) table ( Vec i ) hashes ( Vec i ) sets ( Vec u ) data ( Vec i ) refs ( Vec i ) zones ( Vec i ) ztable ( Vec i ) zhashes → b {
    : ( Vec u ) zname ( vec_new [u] )
    : ( Vec u ) ztext ( vec_new [u] )
    ( text_bytes zone ztext )
    ? ! ( name_from_text ztext zname ) { ( _say_of `not a zone's name: ` zone ) ^ F } {}
    : ( Vec u ) text ( vec_new [u] )
    ? ! ( file_bytes file text ) { ( _say_of `cannot read ` file ) ^ F } {}
    : ( Vec i ) l ( lex_new )
    : i e ( zone_add names nodes table hashes sets data refs zones ztable zhashes text zname l )
    ? != e E_NONE { ( _say_zone_error file ( num l L_LINE ) e ) ^ F } {}
    ^ T
}

// Add every zone of the command line. F when one is not good, which is said
// on standard error.
@ _load_every ( Vec u ) names ( Vec i ) nodes ( Vec i ) table ( Vec i ) hashes ( Vec i ) sets ( Vec u ) data ( Vec i ) refs ( Vec i ) zones ( Vec i ) ztable ( Vec i ) zhashes → b {
    : i argc ( nurl_argv_count )
    : ~ b good T
    : ~ i k 1
    ~ < + k 1 argc {
        : s arg ( nurl_argv_get k )
        : i words ( _option_words arg )
        ? == words 0 {
            : s file ( nurl_argv_get + k 1 )
            : b ok ( _load_zone arg file names nodes table hashes sets data refs zones ztable zhashes )
            = good & good ok
        } {}
        = k + k ? == words 1 1 2
    }
    ^ good
}

// Every zone of the command line as one image; without any when one is not
// good.
@ load_zones → Zone {
    : ( Vec u ) names ( vec_new [u] )
    : ( Vec i ) nodes ( vec_new [i] )
    : ( Vec i ) table ( vec_new [i] )
    : ( Vec i ) hashes ( vec_new [i] )
    : ( Vec i ) sets ( vec_new [i] )
    : ( Vec u ) data ( vec_new [u] )
    : ( Vec i ) refs ( vec_new [i] )
    : ( Vec i ) zones ( vec_new [i] )
    : ( Vec i ) ztable ( vec_new [i] )
    : ( Vec i ) zhashes ( vec_new [i] )
    : b good ( _load_every names nodes table hashes sets data refs zones ztable zhashes )
    ? ! good { ( vec_clear [i] zones ) } {}
    ^ @ Zone { names nodes table sets data refs zones ztable }
}

@ zone_count Zone z → i { ^ / ( vec_len [i] . z zones ) ZONE }

@ _say_loaded Zone z → v {
    ( nurl_eprint `dnsd: zones: ` )
    ( nurl_eprint_int ( zone_count z ) )
    ( nurl_eprint `, record sets: ` )
    ( nurl_eprint_int / ( vec_len [i] . z sets ) SET )
    ( nurl_eprintln `` )
}

// ── sockets ─────────────────────────────────────────────────────

// Open UDP and TCP on `addr`; the numbers go to `udp` and `tcp`.
@ _open_on s addr i port b shared ( Vec i ) udp ( Vec i ) tcp → b {
    : i a ( host_udp_open addr port shared )
    : i b ( host_tcp_open addr port shared )
    ( vec_push [i] udp a )
    ( vec_push [i] tcp b )
    : i bad ? < a 0 a b
    ? >= bad 0 { ^ T } {}
    ( nurl_eprint `dnsd: ` )
    ( nurl_eprint ? == 0 ( nurl_str_len addr ) `every address` addr )
    ( nurl_eprint ` port ` )
    ( nurl_eprint_int port )
    ( nurl_eprint `: ` )
    ( nurl_eprintln ( host_open_error bad ) )
    ^ F
}

@ open_sockets ( Vec i ) o ( Vec i ) udp ( Vec i ) tcp → b {
    : i port ( num o O_PORT )
    : b shared != ( num o O_SHARED ) 0
    ? == ( num o O_LISTEN ) 0 { ^ ( _open_on `` port shared udp tcp ) } {}
    : i argc ( nurl_argv_count )
    : ~ b good T
    : ~ i k 1
    ~ < + k 1 argc {
        : s arg ( nurl_argv_get k )
        ? ( is arg `--listen` ) {
            : s addr ( nurl_argv_get + k 1 )
            : b ok ( _open_on addr port shared udp tcp )
            = good & good ok
        } {}
        = k + k ? == ( _option_words arg ) 1 1 2
    }
    ^ good
}

// Become the user of `--user`, when it is given.
@ give_up_rights → b {
    : i argc ( nurl_argv_count )
    : ~ b good T
    : ~ i k 1
    ~ < + k 1 argc {
        : s arg ( nurl_argv_get k )
        ? ( is arg `--user` ) {
            : s user ( nurl_argv_get + k 1 )
            ? != ( host_run_as user ) 0 {
                = good F
                ( _say_of `cannot become the user ` user )
            } {}
        } {}
        = k + k ? == ( _option_words arg ) 1 1 2
    }
    ^ good
}

// ── serving ─────────────────────────────────────────────────────

// Every number host_poll waits for: the UDP sockets, the listeners, then
// one place a TCP row (0: free).
@ _fill_poll ( Vec i ) ids ( Vec i ) events ( Vec i ) conns i base → v {
    : i n ( conn_count conns )
    : ~ i k 0
    ~ < k base { ( put events k 1 ) = k + k 1 }
    : ~ i r 0
    ~ < r n {
        ( put ids + base r ( conn_get conns r T_ID ) )
        ( put events + base r ( conn_wants conns r ) )
        = r + r 1
    }
}

// How long to wait, in milliseconds: a second when there are connections
// whose time can be over, for ever when there is none.
@ _patience ( Vec i ) conns → i {
    : i n ( conn_count conns )
    : ~ i open 0
    : ~ i r 0
    ~ < r n {
        ? != ( conn_get conns r T_ID ) 0 { = open + open 1 } {}
        = r + r 1
    }
    ^ ? > open 0 1000 -1
}

@ _set_now ( Vec i ) lim ( Vec i ) tlim → v {
    : i now ( monotonic_ns )
    ( put lim LIM_NOW now )
    ( put tlim TL_NOW now )
}

// Answer what one UDP socket has, a few batches at most, so that TCP and
// the signals get their turn in a flood.
@ _serve_udp Zone z i sock ( Vec u ) buf ( Vec i ) lens ( Vec u ) peers ( Vec i ) sizes ( Vec i ) lim ( Vec i ) rates ( Vec i ) a ( Vec i ) w ( Vec i ) comp ( Vec u ) out → v {
    : ~ i left 16
    ~ > left 0 {
        : i n ( udp_batch z sock buf lens peers sizes lim rates a w comp out )
        = left ? < n BATCH 0 - left 1
    }
}

// Serve until a signal: 1 to stop, 2 to read the zones again.
@ serve Zone z ( Vec i ) udp ( Vec i ) tcp ( Vec i ) conns ( Vec u ) inb ( Vec u ) outb ( Vec i ) lim ( Vec i ) tlim ( Vec i ) rates → i {
    : ( Vec u ) buf ( vec_new [u] )
    ( bytes_zero buf * BATCH UDP_SLOT )
    : ( Vec i ) lens ( vec_new [i] )
    ( zeros lens BATCH )
    : ( Vec i ) sizes ( vec_new [i] )
    ( zeros sizes BATCH )
    : ( Vec u ) peers ( vec_new [u] )
    ( bytes_zero peers * BATCH 24 )
    : i rows ( conn_count conns )
    : ( Vec i ) a ( answer_state )
    : ( Vec i ) w ( vec_new [i] )
    : ( Vec i ) comp ( vec_new [i] )
    : ( Vec u ) out ( vec_new [u] )
    : i nu ( vec_len [i] udp )
    : i base * 2 nu
    : ( Vec i ) ids ( vec_new [i] )
    ( add_numbers ids udp )
    ( add_numbers ids tcp )
    ( add_zeros ids rows )
    : ( Vec i ) events ( vec_new [i] )
    ( zeros events + base rows )
    : ~ i sig 0
    ~ == sig 0 {
        ( _fill_poll ids events conns base )
        : i _n ( host_poll ids events + base rows ( _patience conns ) )
        ( _set_now lim tlim )
        : ~ i k 0
        ~ < k nu {
            ? != ( num events k ) 0 { ( _serve_udp z ( num udp k ) buf lens peers sizes lim rates a w comp out ) } {}
            = k + k 1
        }
        = k 0
        ~ < k rows {
            ( tcp_step z conns tlim k ( num events + base k ) inb outb a w comp out )
            = k + k 1
        }
        = k 0
        ~ < k nu {
            ? != ( num events + nu k ) 0 { ( tcp_accept_all conns tlim ( num tcp k ) peers ) } {}
            = k + k 1
        }
        = sig ( host_signal )
    }
    ^ sig
}

// ── the program ─────────────────────────────────────────────────

// `a` divided by `b`, both above 0 and below 2^62, one bit at a time: an
// operator could stop the program at 0.
@ _quotient i a i b → i {
    : ~ i q 0
    : ~ i rest 0
    : ~ i top a
    : ~ i k 0
    ~ < k 62 {
        = rest | << & rest 0xFFFFFFFFFFFFFFF 1 & >> top 61 1
        = top << & top 0x1FFFFFFFFFFFFFFF 1
        = q << & q 0x1FFFFFFFFFFFFFFF 1
        ? >= rest b { = rest - rest b = q | q 1 } {}
        = k + k 1
    }
    ^ q
}

@ _rate_limits ( Vec i ) o → ( Vec i ) {
    : ( Vec i ) lim ( vec_new [i] )
    ( zeros lim 4 )
    ( put lim LIM_SEED ( host_random ) )
    : i rate ( num o O_RATE )
    // rounded up, so that a second never has more than `rate` of them
    : i interval ? > rate 0 ( _quotient - + SECOND rate 1 rate ) 0
    ( put lim LIM_INTERVAL interval )
    ( put lim LIM_WINDOW * interval rate )
    ^ lim
}

@ _tcp_limits ( Vec i ) o → ( Vec i ) {
    : ( Vec i ) tlim ( vec_new [i] )
    ( zeros tlim 4 )
    ( put tlim TL_ROWS ( num o O_CONNS ) )
    ( put tlim TL_NET ( num o O_PER_NET ) )
    ( put tlim TL_IDLE * ( num o O_IDLE ) SECOND )
    ^ tlim
}

@ run ( Vec i ) o ( Vec i ) udp ( Vec i ) tcp → i {
    : ~ Zone z ( load_zones )
    ? == ( zone_count z ) 0 { ^ 1 } {}
    ( _say_loaded z )
    ? != ( num o O_CHECK ) 0 { ^ 0 } {}
    : ( Vec i ) conns ( vec_new [i] )
    ( zeros conns * ( num o O_CONNS ) CONN )
    : ( Vec u ) inb ( vec_new [u] )
    ( bytes_zero inb * ( num o O_CONNS ) TCP_IN )
    : ( Vec u ) outb ( vec_new [u] )
    ( bytes_zero outb * ( num o O_CONNS ) TCP_OUT )
    : ( Vec i ) lim ( _rate_limits o )
    : ( Vec i ) tlim ( _tcp_limits o )
    : ( Vec i ) rates ( rate_table )
    : ~ i sig 2
    ~ == sig 2 {
        = sig ( serve z udp tcp conns inb outb lim tlim rates )
        ? == sig 2 {
            // The new image, when every zone is good, else the old one stays.
            : Zone fresh ( load_zones )
            ? > ( zone_count fresh ) 0 {
                = z fresh
                // A row of the rate limits says "node 5 of the image": with
                // another seed no row of the old image is found.
                ( put lim LIM_SEED ( host_random ) )
                ( _say_loaded z )
            } { ( nurl_eprintln `dnsd: the zones stay as they were` ) }
        } {}
    }
    ^ 0
}

@ main → i {
    : ( Vec i ) o ( options_new )
    : i how ( read_options o )
    ? != how 0 { ^ ? > how 0 0 2 } {}
    ? == ( num o O_ZONES ) 0 { ( usage ) ^ 2 } {}
    : ( Vec i ) udp ( vec_new [i] )
    : ( Vec i ) tcp ( vec_new [i] )
    : b serving == ( num o O_CHECK ) 0
    ? serving {
        ? != ( host_catch_signals ) 0 { ( nurl_eprintln `dnsd: no signals on this system` ) ^ 1 } {}
        ? ! ( open_sockets o udp tcp ) { ^ 1 } {}
        ? ! ( give_up_rights ) { ^ 1 } {}
    } {}
    ^ ( run o udp tcp )
}
