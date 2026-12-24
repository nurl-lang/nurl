// src/board_cli.nu — the command line of a system machine, in QEMU's words:
//
//   riscv-emulator -M virt -kernel FILE [-append TEXT] [-initrd FILE] [-m MB]
//                  [-bios none] [-device virtio-rng-device]
//                  [-netdev user,id=ID[,hostfwd=tcp:[ADDR]:PORT-[ADDR]:PORT]…]
//                  [-device virtio-net-device,netdev=ID]
//
// Options that ask for what this machine is anyway are taken and change
// nothing; one that asks for anything else is an error, never ignored.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/rng.nu`
$ `stdlib/std/rc.nu`
$ `virt.nu`
$ `rng.nu`
$ `net.nu`
$ `usernet.nu`
$ `host.nu`

: Board {
    String kernel
    String initrd
    String append
    String machine
    i mb
    b bare
    b interpret
    b fixed
    ( Vec String ) devices
    ( Vec String ) netdevs
}

@ __board_none → Board {
    ^ @ Board { ( string_new ) ( string_new ) ( string_new ) ( string_new ) 128 F F F ( vec_new [String] ) ( vec_new [String] ) }
}

// Is this the command line of a system machine?
@ is_board_command ( Vec String ) argv → b {
    ~ a argv { ? | ( __is a `-M` ) ( __is a `-machine` ) { ^ T } {} }
    ^ F
}

@ __is String a s b → b { ^ != 0 ( nurl_str_eq ( string_data a ) b ) }

@ __bad s what s text → i {
    ( nurl_eprint ( nurl_str_cat4 `riscv-emulator: ` what text `\n` ) )
    ^ 2
}

// An option that says what is so in any case: T when `val` is one of the
// values this machine has.
@ __as_it_is String opt String val → b {
    ? ( __is opt `-accel` ) { ^ ( __is val `tcg` ) } {}
    ? ( __is opt `-cpu` ) { ^ | ( __is val `rv64` ) ( __is val `max` ) } {}
    ? ( __is opt `-smp` ) { ^ ( __is val `1` ) } {}
    ? ( __is opt `-global` ) { ^ ( __is val `virtio-mmio.force-legacy=false` ) } {}
    ? ( __is opt `-serial` ) { ^ | ( __is val `stdio` ) ( __is val `mon:stdio` ) } {}
    ? ( __is opt `-monitor` ) { ^ ( __is val `none` ) } {}
    ^ & ( __is opt `-display` ) ( __is val `none` )
}

// Entropy that is none: from a fixed seed, for --deterministic.
@ __seeded → ( @ ( Vec u ) i ) {
    : Rng r ( rng_seed 1 )
    ^ \ i n → ( Vec u ) {
        : ( Vec u ) o ( vec_new [u] )
        : ~ i k 0
        ~ < k n { ( vec_push [u] o # u & ( rng_next r ) 255 ) = k + k 1 }
        ^ o
    }
}

@ board_main ( Vec String ) argv → i {
    : ~ Board o ( __board_none )
    : i n ( vec_len [String] argv )
    : ~ i k 1
    ~ < k n {
        : String a ( string_clone ( vec_at [String] argv k ) )
        = k + k 1
        ? | | | ( __is a `-nographic` ) ( __is a `-nodefaults` ) ( __is a `-no-reboot` ) ( __is a `-no-user-config` ) { continue } {}
        ? ( __is a `--interpret` ) { = . o interpret T continue } {}
        ? ( __is a `--deterministic` ) { = . o fixed T continue } {}
        ? >= k n { ^ ( __bad `unknown option or missing value: ` ( string_data a ) ) } {}
        : String val ( string_clone ( vec_at [String] argv k ) )
        = k + k 1
        ? | ( __is a `-M` ) ( __is a `-machine` ) { = . o machine val continue } {}
        ? ( __is a `-kernel` ) { = . o kernel val continue } {}
        ? ( __is a `-initrd` ) { = . o initrd val continue } {}
        ? ( __is a `-append` ) { = . o append val continue } {}
        ? ( __is a `-bios` ) {
            ? ( __is val `none` ) { = . o bare T continue } {}
            ? ( __is val `default` ) { continue } {}
            ^ ( __bad `-bios takes "none" or "default", not ` ( string_data val ) )
        } {}
        ? ( __is a `-m` ) {
            : i mb ( __megabytes val )
            ? | < mb 16 > mb 65536 { ^ ( __bad `-m takes 16 to 65536 megabytes, not ` ( string_data val ) ) } {}
            = . o mb mb
            continue
        } {}
        ? ( __is a `-device` ) { ( vec_push [String] . o devices val ) continue } {}
        ? ( __is a `-netdev` ) { ( vec_push [String] . o netdevs val ) continue } {}
        ? ( __as_it_is a val ) { continue } {}
        ^ ( __bad `this machine has no such option: ` ( string_data ( __pair a val ) ) )
    }
    ? ! ( __is . o machine `virt` ) { ^ ( __bad `the only machine is "virt", not ` ( string_data . o machine ) ) } {}
    ? == ( string_len . o kernel ) 0 { ^ ( __bad `-kernel is missing` `` ) } {}
    ^ ( __board_run o )
}

@ __pair String a String b → String {
    : String t ( string_clone a )
    ( string_push_str t ` ` )
    ( string_append t b )
    ^ t
}

// "256", "256M" or "1G"
@ __megabytes String val → i {
    : String t ( string_clone val )
    : i n ( string_len t )
    : i last ? > n 0 ( nurl_str_get ( string_data t ) - n 1 ) 0
    : b giga | == last 71 == last 103
    : b unit | | giga == last 77 == last 109
    : String digits ? unit ( string_substr t 0 - n 1 ) t
    ^ ?? ( string_to_int digits ) { T x → ? | < x 0 > x 65536 -1 ? giga * x 1024 x F _ → -1 }
}

@ __file String path → ?( Vec u ) {
    ^ ?? ( read_file_bytes ( string_data path ) ) { T x → @ ?( Vec u ) { T x } F _ → @ ?( Vec u ) { F } }
}

@ __board_run Board o → i {
    : ( Vec u ) kernel ?? ( __file . o kernel ) { T x → x F _ → { ^ ( __bad `cannot read ` ( string_data . o kernel ) ) } }
    : ~ ( Vec u ) initrd ( vec_new [u] )
    ? > ( string_len . o initrd ) 0 {
        ?? ( __file . o initrd ) { T x → { = initrd x } F _ → { ^ ( __bad `cannot read ` ( string_data . o initrd ) ) } }
    } {}
    : Machine m ( virt_new . o mb \ ( Vec u ) bytes → v { ( __host_say bytes ) } ( host_typed ) )
    ? ! . o fixed { ( system_use_host_clock m ) } {}
    ? ! . o interpret { ( machine_jit m ) } {}
    // as on QEMU's board, the first device sits in the last slot
    : ~ i slot - VIRTIO_SLOTS 1
    ~ d . o devices {
        ? < slot 0 { ^ ( __bad `there are eight slots for devices` `` ) } {}
        ? ( __is d `virtio-rng-device` ) {
            ( system_attach m ? . o fixed ( rng_new slot ( __seeded ) ) ( rng_new slot \ i n → ( Vec u ) { ( rand_bytes n ) } ) )
        } {
            : i net ( __netdev_of o d )
            ? < net 0 { ^ ( __bad `this machine has no such device: ` ( string_data d ) ) } {}
            // the interface's functions share it
            : ( Rc UserNet ) un ( rc_new [UserNet] ( usernet_new ) )
            ? ! ( __forwards ( rc_get [UserNet] un ) ( vec_at [String] . o netdevs net ) ) { ^ ( __bad `cannot set up ` ( string_data ( vec_at [String] . o netdevs net ) ) ) } {}
            // 52:54:00:12:34:56, and up from there
            ( system_attach m ( net_new slot + 90520731923542 - - VIRTIO_SLOTS 1 slot
            \ ( Vec u ) f → v { ( usernet_send ( rc_get [UserNet] un ) f ) }
            \ → ( Vec u ) { ( usernet_next ( rc_get [UserNet] un ) ) }
            \ → v { ( usernet_work ( rc_get [UserNet] un ) ) } ) )
        }
        = slot - slot 1
    }
    ?? ( virt_boot m kernel initrd ( string_data . o append ) . o bare ) {
        T _ → {}
        F e → { ^ ( __bad `` ( boot_err_text e ) ) }
    }
    ^ ?? ( system_run m 9223372036854775807 ) { PowerOff code → code Reset → 0 Spent → 124 }
}

@ __host_say ( Vec u ) bytes → v {
    : ( @ i i ( Vec u ) ) out ( host_output )
    ( out 1 bytes )
}

// The -netdev a "virtio-net-device,netdev=ID" names, -1 for none or for
// another device.
@ __netdev_of Board o String d → i {
    : ( Vec String ) parts ( string_split d `,` )
    ? | != ( vec_len [String] parts ) 2 ! ( __is ( vec_at [String] parts 0 ) `virtio-net-device` ) { ^ -1 } {}
    : ~ i k 0
    ~ < k ( vec_len [String] . o netdevs ) {
        : ( Vec String ) nd ( string_split ( vec_at [String] . o netdevs k ) `,` )
        ? & ( __is ( vec_at [String] nd 0 ) `user` ) >= ( vec_len [String] nd ) 2 {
            : String want ( string_from `netdev=` )
            : String id ( vec_at [String] nd 1 )
            ? ( string_starts_with id `id=` ) {
                ( string_append want ( string_substr id 3 ( string_len id ) ) )
                ? ( string_eq want ( vec_at [String] parts 1 ) ) { ^ k } {}
            } {}
        } {}
        = k + k 1
    }
    ^ -1
}

// the hostfwd= parts of a -netdev; F when one makes no sense or its port is
// taken
@ __forwards UserNet un String netdev → b {
    : ( Vec String ) parts ( string_split netdev `,` )
    : ~ i k 2
    ~ < k ( vec_len [String] parts ) {
        : String p ( vec_at [String] parts k )
        ? ! ( string_starts_with p `hostfwd=tcp:` ) { ^ F } {}
        : ( Vec String ) ends ( string_split ( string_substr p 12 ( string_len p ) ) `-` )
        ? != ( vec_len [String] ends ) 2 { ^ F } {}
        : ( Vec String ) from ( string_split ( vec_at [String] ends 0 ) `:` )
        : ( Vec String ) to ( string_split ( vec_at [String] ends 1 ) `:` )
        ? | != ( vec_len [String] from ) 2 != ( vec_len [String] to ) 2 { ^ F } {}
        : i port ( __port ( vec_at [String] from 1 ) )
        : i guest ( __port ( vec_at [String] to 1 ) )
        ? | == port 0 == guest 0 { ^ F } {}
        // without an address: on all of them, as QEMU has it
        : String host ? == ( string_len ( vec_at [String] from 0 ) ) 0 ( string_from `0.0.0.0` ) ( string_clone ( vec_at [String] from 0 ) )
        ? ! ( usernet_forward un ( string_data host ) port guest ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __port String t → i { ^ ?? ( string_to_int t ) { T x → ? & > x 0 < x 65536 x 0 F _ → 0 } }
