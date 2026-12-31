// nurlbox/bx.nu — the plumbing every applet shares.
//
// busybox's own glue is three things: a diagnostic prefix that names
// the applet rather than the binary, one option scanner (`getopt32`)
// that every applet drives from a short spec string, and a handful of
// byte-level output helpers. This file is that, in NURL.
//
// Option scanning follows busybox's model deliberately:
//
//     : BxOpts o ( bx_getopt argv 1 `ln:` `number=n,lines=n` )
//     ? ( bx_has o `l` ) { ... } {}
//     : s v ( bx_val o `n` )          // `` when the option was absent
//     : ( Vec String ) rest ( bx_operands o )
//
// The spec is a run of option letters; a letter followed by `:` takes a
// value. `longs` maps long names onto those letters, `name=letter`
// comma-separated, so `--lines 5` and `-n5` land in the same slot.
// Clustered shorts (`-la`), an attached value (`-n5`), a detached value
// (`-n 5`), `--name=value`, `--` and a bare `-` (an operand, by
// universal convention stdin) all behave as POSIX describes. A spec that begins
// with `+` ends at the first operand, for an applet whose operands are another
// command: `env sh -c …`.

$ `stdlib/std/thread.nu`
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/errors.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bufio.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/std/process.nu`
$ `stdlib/ext/env.nu`

// The name diagnostics carry. Set by the dispatcher, so every message
// reads `rm: cannot remove 'x'` and not `nurlbox: ...`. A `Locked` value
// made at start and changed through its lock (agora #470): the name, from
// argv, is the global's own copy, with no `unsafe` (a raw `s` global would
// have to own a caller's text), and every thread that ever reads it sees a
// whole one.
@ __bx_name_start → ( Locked String ) { ^ ( locked_new [String] ( string_from `nurlbox` ) ) }

: ( Locked String ) g_bx_name ( __bx_name_start )

// The current name, the caller's own copy.
@ bx_name → String { ^ ( locked_get [String] g_bx_name ) }

@ bx_set_name s n → v { ( locked_set [String] g_bx_name ( string_from n ) ) }

// The name onto stderr, read in place.
@ _bx_eprint_name → v { ( locked_with [String] g_bx_name \ String n → v { ( nurl_eprint ( string_data n ) ) } ) }

// ── Diagnostics ───────────────────────────────────────────────────

@ bx_err s msg → v {
    ( _bx_eprint_name )
    ( nurl_eprint `: ` )
    ( nurl_eprint msg )
    ( nurl_eprint `\n` )
}

// `applet: subject: msg` — the shape every coreutils error takes.
@ bx_err_at s subject s msg → v {
    ( _bx_eprint_name )
    ( nurl_eprint `: ` )
    ( nurl_eprint subject )
    ( nurl_eprint `: ` )
    ( nurl_eprint msg )
    ( nurl_eprint `\n` )
}

// ── Output ────────────────────────────────────────────────────────

// Write a String's bytes verbatim — NULs and all — through stdout's
// ordinary buffer, so it never reorders against `nurl_print`.
@ bx_write String buf → v {
    : i n ( string_len buf )
    ? > n 0 { ( write_string buf ) } {}
}

@ bx_write_bytes ( Vec u ) buf → v {
    : i n ( vec_len [u] buf )
    ? > n 0 { ( write_slice ( slice_window [u] ( slice_from_vec [u] buf ) 0 n ) ) } {}
}

// `v` at the end of `width` columns, `fill` before it.
@ bx_push_int String out i v i width i fill → v {
    : ~ i digits ? < v 0 2 1
    : ~ i rest / v 10
    ~ != rest 0 {
        = digits + digits 1
        = rest / rest 10
    }
    ~ < digits width {
        ( string_push_char out fill )
        = digits + digits 1
    }
    ( string_push_int out v )
}

// ── Small string helpers ──────────────────────────────────────────

@ bx_streq s a s b → b { ^ != 0 ( nurl_str_eq a b ) }

// Borrowed view of argv[idx]; the empty string past the end. Callers
// treat it as read-only — the Vec still owns the bytes.
@ bx_at ( Vec String ) v i idx → s {
    ? | < idx 0 >= idx ( vec_len [String] v ) { ^ `` } {}
    ?? ( vec_get [String] v idx ) {
        T x → { ^ ( string_data x ) }
        F _ → { ^ `` }
    }
}

// ── Option scanning ───────────────────────────────────────────────

: BxOpts {
    s spec
    i flags  // bit k set = the k-th option letter of `spec` was given
    ( Vec String ) vals  // one slot per option letter, `` when unset
    ( Vec String ) allvals  // every value-bearing occurrence, in order
    ( Vec i ) allords  // the option ordinal each `allvals` entry belongs to
    ( Vec i ) given  // the ordinal of every option, in order
    ( Vec String ) args  // the operands, in order
    b ok
}

// Is this byte of a spec an option, and not a `:` or the `+`?
@ __bx_is_letter i c → b { ^ & != c 58 != c 43 }

// Ordinal of `letter` among the option letters of `spec`, or -1.
@ __bx_ord s spec i lc → i {
    : ( Slice u ) spec_v ( slice_of_str spec )
    : i n ( nurl_str_len spec )
    : ~ i i 0
    : ~ i k 0
    : ~ i found -1
    ~ < i n {
        : i c ( slice_byte spec_v i )
        ? ( __bx_is_letter c ) {
            ? & < found 0 == c lc { = found k } {}
            = k + k 1
        } {}
        = i + i 1
    }
    ^ found
}

@ __bx_letters s spec → i {
    : ( Slice u ) spec_v ( slice_of_str spec )
    : i n ( nurl_str_len spec )
    : ~ i i 0
    : ~ i k 0
    ~ < i n {
        ? ( __bx_is_letter ( slice_byte spec_v i ) ) { = k + k 1 } {}
        = i + i 1
    }
    ^ k
}

// Does the ordinal-`ord` option letter take a value?
@ __bx_takes_val s spec i ord → b {
    : ( Slice u ) spec_v ( slice_of_str spec )
    : i n ( nurl_str_len spec )
    : ~ i i 0
    : ~ i k 0
    : ~ b ans F
    ~ < i n {
        : i c ( slice_byte spec_v i )
        ? ( __bx_is_letter c ) {
            ? == k ord {
                ? < + i 1 n { ? == ( slice_byte spec_v + i 1 ) 58 { = ans T } {} } {}
            } {}
            = k + k 1
        } {}
        = i + i 1
    }
    ^ ans
}

// Resolve a long option name against the `name=letter,…` table.
// Returns the letter's character code, or -1 when unknown.
@ __bx_long_letter s longs s name → i {
    : ( Slice u ) name_v ( slice_of_str name )
    : ( Slice u ) longs_v ( slice_of_str longs )
    : i ln ( nurl_str_len longs )
    : i nn ( nurl_str_len name )
    : ~ i i 0
    : ~ i ans -1
    ~ < i ln {
        // one entry: up to the next ','
        : ~ i e i
        ~ & < e ln != ( slice_byte longs_v e ) 44 { = e + e 1 }
        // split it at '='
        : ~ i eq i
        ~ & < eq e != ( slice_byte longs_v eq ) 61 { = eq + eq 1 }
        ? & < ans 0 == - eq i nn {
            : ~ b same T
            : ~ i k 0
            ~ < k nn {
                ? != ( slice_byte longs_v + i k ) ( slice_byte name_v k ) { = same F } {}
                = k + k 1
            }
            ? & same < + eq 1 e { = ans ( slice_byte longs_v + eq 1 ) } {}
        } {}
        = i + e 1
    }
    ^ ans
}

// The last value wins for `bx_val`, and EVERY value is kept for
// `bx_vals` — `grep -e a -e b` and `tar -f x -f y` mean different things
// and a scanner that only remembered the last could not tell them apart.
@ __bx_set_val ( Vec String ) vals ( Vec String ) allvals ( Vec i ) allords i ord s value → v {
    ?? ( vec_get [String] vals ord ) {
        T slot → { ( string_clear slot ) ( string_push_str slot value ) }
        F _ → {}
    }
    ( vec_push [String] allvals ( string_from value ) )
    ( vec_push [i] allords ord )
}

// Scan `argv` from `start`. See the file header for the spec grammar.
@ bx_getopt ( Vec String ) argv i start s spec s longs → BxOpts {
    : b first_ends == 43 ( nurl_str_get spec 0 )
    : i nletters ( __bx_letters spec )
    : ( Vec String ) vals ( vec_new [String] )
    : ~ i j 0
    ~ < j nletters {
        ( vec_push [String] vals ( string_new ) )
        = j + j 1
    }
    : ( Vec String ) allvals ( vec_new [String] )
    : ( Vec i ) allords ( vec_new [i] )
    : ( Vec i ) given ( vec_new [i] )
    : ( Vec String ) args ( vec_new [String] )
    : ~ i flags 0
    : ~ b ok T
    : ~ b endopts F
    : i n ( vec_len [String] argv )
    : ~ i i start
    ~ < i n {
        : s tok ( bx_at argv i )
        : ( Slice u ) tok_v ( slice_of_str tok )
        : i tl ( nurl_str_len tok )
        // `-2` and `-.5` are operands, not options, for a tool whose
        // spec has no digit letters — `seq 10 -2 2` counts down, it does
        // not ask for an option named `2`.
        : b numeric & & > tl 1 == ( slice_byte tok_v 0 ) 45
        & | ( bx_is_digit ( slice_byte tok_v 1 ) ) == ( slice_byte tok_v 1 ) 46
        < ( __bx_ord spec ( slice_byte tok_v 1 ) ) 0
        ? | endopts | numeric | < tl 2 != ( slice_byte tok_v 0 ) 45 {
            ( vec_push [String] args ( string_from tok ) )
            ? first_ends { = endopts T } {}
        } {
            ? & == ( slice_byte tok_v 1 ) 45 == tl 2 {
                = endopts T
            } {
                ? == ( slice_byte tok_v 1 ) 45 {
                    // --name  or  --name=value
                    : ~ i eq 2
                    ~ & < eq tl != ( slice_byte tok_v eq ) 61 { = eq + eq 1 }
                    : s nm ( nurl_str_slice tok 2 - eq 2 )
                    : i lc ( __bx_long_letter longs nm )
                    ? < lc 0 {
                        ( _bx_eprint_name )
                        ( nurl_eprint `: unrecognized option '` )
                        ( nurl_eprint tok )
                        ( nurl_eprint `'\n` )
                        = ok F
                        = i n
                    } {
                        : i ord ( __bx_ord spec lc )
                        = flags | flags << 1 ord
                        ( vec_push [i] given ord )
                        ? ( __bx_takes_val spec ord ) {
                            ? < eq tl {
                                : s v ( nurl_str_slice tok + eq 1 - tl + eq 1 )
                                ( __bx_set_val vals allvals allords ord v )
                            } {
                                ? < + i 1 n {
                                    = i + i 1
                                    ( __bx_set_val vals allvals allords ord ( bx_at argv i ) )
                                } {
                                    ( _bx_eprint_name )
                                    ( nurl_eprint `: option '` )
                                    ( nurl_eprint tok )
                                    ( nurl_eprint `' requires an argument\n` )
                                    = ok F
                                    = i n
                                }
                            }
                        } {}
                    }
                } {
                    // a cluster of shorts: -la, -n5, -n 5
                    : ~ i k 1
                    ~ < k tl {
                        : i c ( slice_byte tok_v k )
                        : i ord ( __bx_ord spec c )
                        ? < ord 0 {
                            ( _bx_eprint_name )
                            ( nurl_eprint `: invalid option -- '` )
                            : s bad ( nurl_str_slice tok k 1 )
                            ( nurl_eprint bad )
                            ( nurl_eprint `'\n` )
                            = ok F
                            = k tl
                            = i n
                        } {
                            = flags | flags << 1 ord
                            ( vec_push [i] given ord )
                            ? ( __bx_takes_val spec ord ) {
                                ? < + k 1 tl {
                                    : s v ( nurl_str_slice tok + k 1 - tl + k 1 )
                                    ( __bx_set_val vals allvals allords ord v )
                                } {
                                    ? < + i 1 n {
                                        = i + i 1
                                        ( __bx_set_val vals allvals allords ord ( bx_at argv i ) )
                                    } {
                                        ( _bx_eprint_name )
                                        ( nurl_eprint `: option requires an argument -- '` )
                                        : s bad2 ( nurl_str_slice tok k 1 )
                                        ( nurl_eprint bad2 )
                                        ( nurl_eprint `'\n` )
                                        = ok F
                                        = i n
                                    }
                                }
                                = k tl
                            } {
                                = k + k 1
                            }
                        }
                    }
                }
            }
        }
        = i + i 1
    }
    ^ @ BxOpts { spec flags vals allvals allords given args ok }
}

@ bx_has BxOpts o s letter → b {
    : i ord ( __bx_ord . o spec ( nurl_str_get letter 0 ) )
    ? < ord 0 { ^ F } {}
    ^ != 0 & . o flags << 1 ord
}

// Whether `letter` is given and is the last one of `group`, the options that undo
// each other: `rm -if` asks nothing, and `rm -fi` does.
@ bx_last BxOpts o s letter s group → b {
    : ~ i last -1
    : ( Vec i ) given . o given
    ~ ord given {
        : ~ i k 0
        ~ < k ( nurl_str_len group ) { ? == ord ( __bx_ord . o spec ( nurl_str_get group k ) ) { = last ord } {} = k + k 1 }
    }
    ^ && >= last 0 == last ( __bx_ord . o spec ( nurl_str_get letter 0 ) )
}

// The value given for an option, or `` when it was never supplied.
@ bx_val BxOpts o s letter → s {
    : i ord ( __bx_ord . o spec ( nurl_str_get letter 0 ) )
    ? < ord 0 { ^ `` } {}
    ^ ( bx_at . o vals ord )
}

// Every value given for an option, in command-line order. Appends to
// `out`; the caller owns the Strings it receives.
@ bx_vals BxOpts o s letter ( Vec String ) out → v {
    : i ord ( __bx_ord . o spec ( nurl_str_get letter 0 ) )
    ? < ord 0 { ^ } {}
    : i n ( vec_len [i] . o allords )
    : ~ i i 0
    ~ < i n {
        ?? ( vec_get [i] . o allords i ) {
            T k → {
                ? == k ord { ( vec_push [String] out ( string_from ( bx_at . o allvals i ) ) ) } {}
            }
            F _ → {}
        }
        = i + i 1
    }
}

@ bx_operand_count BxOpts o → i { ^ ( vec_len [String] . o args ) }

@ bx_operand BxOpts o i idx → s { ^ ( bx_at . o args idx ) }

@ bx_ok BxOpts o → b { ^ . o ok }

// ── Inputs ────────────────────────────────────────────────────────
//
// Every filter takes the same shape of operand list: paths, where `-`
// (and, for a tool given none at all, the empty list) means stdin.

// Every operand, or `-` when there are none.
@ bx_inputs BxOpts o ( Vec String ) out → v {
    : i n ( bx_operand_count o )
    ? == n 0 {
        ( vec_push [String] out ( string_from `-` ) )
    } {
        : ~ i i 0
        ~ < i n {
            ( vec_push [String] out ( string_from ( bx_operand o i ) ) )
            = i + i 1
        }
    }
}

@ bx_is_stdin s path → b {
    ^ | == ( nurl_str_len path ) 0 ( bx_streq path `-` )
}

// The POSIX spelling of an I/O failure — `No such file or directory`,
// not the stdlib enum's terser `not found`. Utilities are read by people
// and by scripts that grep their stderr, so the wording matters.
@ bx_ioerr IoErr e → s {
    ^ ?? e {
        NotFound → `No such file or directory`
        PermissionDenied → `Permission denied`
        AlreadyExists → `File exists`
        Interrupted → `Interrupted system call`
        UnexpectedEof → `Unexpected end of file`
        WriteFailed → `Write error`
        ReadFailed → `Read error`
        Other → `Input/output error`
    }
}

// Open `path` (or stdin for `-`) as a buffered line reader. On failure
// the error is reported here — the caller only needs the option.
@ bx_reader s path → ?BufReader {
    ? ( bx_is_stdin path ) { ^ @ ?BufReader { T ( bufreader_stdin ) } } {}
    ?? ( bufreader_open path ) {
        T br → { ^ @ ?BufReader { T br } }
        F e → {
            ( bx_err_at path ( bx_ioerr e ) )
            ^ @ ?BufReader { F # BufReader 0 }
        }
    }
}

// The next line of `br` into `line`, without its newline and with every other
// byte it has, a `\r` before the newline too. F at the end of the input. (A tool
// that changes what is in a line gives the last one no newline if it had none:
// bufreader_read_line_lf says so.)
@ bx_line BufReader br String line → b {
    : ~ b _ended F
    ^ ( bufreader_read_line_lf br line _ended )
}

// ── Inputs in pieces ──────────────────────────────────────────────
//
// A tool that takes its whole input before it says a word holds all of it in
// memory, and says nothing about one that does not end. These hand it over as
// it comes: BX_PIECE bytes of a file, whatever a pipe has.

: i BX_PIECE 65536

// The inputs `paths` behind each other, opened as their turn comes.
: BxSource {
    ( Vec String ) paths
    i next  // which of them is opened next
    b reading  // whether the one before it is being read…
    File f  // …and from what; a null File: standard input
}

@ bx_sources ( Vec String ) paths → BxSource { ^ @ BxSource { paths 0 F ( file_none ) } }

@ bx_source s path → BxSource {
    : ( Vec String ) one ( vec_new [String] )
    ( vec_push [String] one ( string_from path ) )
    ^ ( bx_sources one )
}

// Open the next input, where none is being read; F when there is none left. One
// that cannot be opened is reported, makes `ok` F, and is passed over. (For a
// tool that must know that it is there before the first byte is asked for.)
@ bx_open inout BxSource src inout b ok → b {
    ~ ! . src reading {
        ? >= . src next ( vec_len [String] . src paths ) { ^ F } {}
        : s path ( bx_at . src paths . src next )
        = . src next + . src next 1
        ? ( bx_is_stdin path ) {
            = . src f ( file_none )
            = . src reading T
        } {
            ?? ( file_open path ) {
                T f → { = . src f f = . src reading T }
                F e → { ( bx_err_at path ( bx_ioerr e ) ) = ok F }
            }
        }
    }
    ^ T
}

// The next bytes, `max` at the most; none at the end of the last input. One
// that cannot be opened or read is reported, makes `ok` F, and is passed over.
@ bx_next inout BxSource src i max inout b ok → ( Vec u ) {
    ? <= max 0 { ^ ( vec_new [u] ) } {}
    ~ ( bx_open src ok ) {
        : ( Vec u ) got ( __bx_read src max ok )
        ? > ( vec_len [u] got ) 0 { ^ got } {}
        = . src f ( file_none )
        = . src reading F
    }
    ^ ( vec_new [u] )
}

// All that is still to come.
@ bx_rest inout BxSource src inout b ok → ( Vec u ) {
    : ( Vec u ) all ( vec_new [u] )
    ~ T {
        : ( Vec u ) piece ( bx_next src BX_PIECE ok )
        ? == ( vec_len [u] piece ) 0 { ^ all } {}
        ( bytes_extend_bytes all piece )
    }
    ^ all
}

// ── Two names, one file ───────────────────────────────────────────
//
// A tool that writes must not write to what it reads from: emptying the one
// empties the other. Names say nothing (hard links, symlinks, `d/../f`).

// What `path`, or for `-` standard input, leads to.
@ bx_stat_input s path → ?FileStat {
    ^ ?? ? ( bx_is_stdin path ) ( fs_fstat 0 ) ( fs_stat path ) { T st → @ ?FileStat { T st } F _ → @ ?FileStat { F } }
}

// Whether writing to `to` writes to the file that `from` is read from. (Of a
// device or a pipe nothing is lost.)
@ bx_same_file s from s to → b {
    ^ ?? ( fs_stat to ) {
        T there → && ( stat_is_file there ) ?? ( bx_stat_input from ) { T st → ( stat_same st there ) F _ → F }
        F _ → F
    }
}

// ── Whose a new file is ───────────────────────────────────────────

// What is made from here on gets no more rights than `mode`, nor than the umask
// leaves: what comes back is that umask, for bx_made.
@ bx_making i mode → i {
    : i mask ( fs_umask 511 )
    : i _all ( fs_umask | mask & 511 ~ mode )
    ^ mask
}

@ bx_made i mask → v { : i _narrow ( fs_umask mask ) }

// `path` to the owner and the group `uid` and `gid`, as far as one may; with `follow`
// what a link leads to, else the link.
@ bx_give s path i uid i gid b follow → v {
    ?? ( fs_set_owner path uid gid follow ) { T _ → {} F _ → { ?? ( fs_set_owner path -1 gid follow ) { T _ → {} F _ → {} } } }
}

// `mode` for `path`, a file of `uid` and `gid`: setuid and setgid lend out what the
// owner may do, so they stay only where the owner is that one.
@ bx_mode_for FileStat now i uid i gid i mode → i { ^ & mode ~ | ? == . now uid uid 0 2048 ? == . now gid gid 0 1024 }

// `to` lets others do what `from` does: its access control list, and the permission
// bits `mode`. The list first, for a new file has the one of its directory, and the
// bits give that effect. Where the list cannot be had the group gets nothing: its
// bits are the most that the list gives to anybody.
@ bx_rights s from s to i mode → v {
    : ~ i bits mode
    ?? ( fs_copy_acl from to ) {
        T _ → {}
        F _ → {
            ( bx_err_at to `its access control list is not kept` )
            = bits & mode ~ 56
        }
    }
    ?? ( set_permissions to bits ) { T _ → {} F _ → {} }
}

// `to`, or what it leads to, belongs to whom `from` does, whose `st` is, as far as one
// may, and lets others do the same.
@ bx_as s from s to FileStat st → v {
    ( bx_give to . st uid . st gid T )
    ( bx_rights from to ?? ( fs_stat to ) { T now → ( bx_mode_for now . st uid . st gid ( stat_mode_bits st ) ) F _ → & ( stat_mode_bits st ) 1023 } )
}

// A question to whoever is there; T for an answer that begins with y.
@ bx_ask s question → b {
    ( flush )
    ( nurl_eprint question )
    ( eflush )
    : ( Vec u ) one ( vec_new [u] )
    : ~ i first -1
    ~ T {
        ( vec_clear [u] one )
        ? < ( posix_read_append 0 one 1 ) 1 { ^ | == first 121 == first 89 } {}
        : i c # i ( vec_at [u] one 0 )
        ? == c 10 { ^ | == first 121 == first 89 } {}
        ? < first 0 { = first c } {}
    }
}

// Whether both are the same entry of the same directory.
@ bx_same_name s a s b → b {
    ? ! ( string_eq ( path_basename a ) ( path_basename b ) ) { ^ F } {}
    ^ ?? ( fs_stat ( string_data ( path_dirname a ) ) ) {
        T there → ?? ( fs_stat ( string_data ( path_dirname b ) ) ) { T st → ( stat_same st there ) F _ → F }
        F _ → F
    }
}

// Whether `path` is `dir` or lies in it, `path` itself perhaps not there yet.
@ bx_inside s path s dir → b {
    : String root ?? ( path_canonical ( path_new dir ) ) { T p → ( string_from ( path_str p ) ) F _ → { ^ F } }
    : ~ String at ( string_from path )
    ~ T {
        ?? ( path_canonical ( path_new ( string_data at ) ) ) {
            T p → {
                ? ( bx_streq ( path_str p ) ( string_data root ) ) { ^ T } {}
                : String within ( string_clone root )
                ? ! ( string_ends_with within `/` ) { ( string_push_char within 47 ) } {}
                ^ ( string_starts_with ( string_from ( path_str p ) ) ( string_data within ) )
            }
            F _ → {}
        }
        // Not there: what it is to be put in.
        : String up ( path_dirname ( string_data at ) )
        ? ( string_eq up at ) { ^ F } {}
        = at up
    }
    ^ F
}

@ __bx_read inout BxSource src i max inout b ok → ( Vec u ) {
    : s path ( bx_at . src paths - . src next 1 )
    ? ! ( file_is_open . src f ) {
        : ( Vec u ) got ( vec_new [u] )
        ? < ( posix_read_append 0 got max ) 0 {
            ( bx_err_at path ( bx_ioerr @ IoErr { ReadFailed } ) )
            = ok F
        } {}
        ^ got
    } {}
    ?? ( file_read_chunk . src f max ) {
        T got → { ^ got }
        F e → {
            ( bx_err_at path ( bx_ioerr e ) )
            = ok F
            ^ ( vec_new [u] )
        }
    }
}

// Pass over `n` bytes, and say how many there were.
@ bx_skip inout BxSource src i n inout b ok → i {
    : ~ i left n
    // A single file that has as many is moved in, not read.
    ? & > n BX_PIECE == ( vec_len [String] . src paths ) 1 {
        ? ! . src reading {
            : ( Vec u ) first ( bx_next src 1 ok )
            ? == ( vec_len [u] first ) 0 { ^ 0 } {}
            = left - left 1
        } {}
        ? ( __bx_move . src f left ) { ^ n } {}
    } {}
    ~ > left 0 {
        : i got ( vec_len [u] ( bx_next src ? < left BX_PIECE left BX_PIECE ok ) )
        ? == got 0 { ^ - n left } {}
        = left - left got
    }
    ^ n
}

// Go `n` bytes on in the open file. F, and it stays where it is, when it has
// fewer or is a pipe or a device.
@ __bx_move File f i n → b {
    ? ! ( file_is_open f ) { ^ F } {}
    : i at ?? ( file_tell f ) { T x → x F _ → { ^ F } }
    : i size ?? ( file_seek f 0 FS_SEEK_END ) { T x → x F _ → { ^ F } }
    : b there >= - size at n
    ?? ( file_seek f ? there + at n at FS_SEEK_SET ) { T _ → { ^ there } F _ → { ^ F } }
}

// The input in rows of `width` bytes, the last one perhaps shorter, and no
// more than `left` bytes of it (-1: all). A row is there as soon as its bytes
// are: `have` of them, in `buf` from `at` on.
: BxRows {
    BxSource src
    i width
    i left
    ( Vec u ) buf
    i at
    i have
}

@ bx_rows sink BxSource src i width i left → BxRows { ^ @ BxRows { src width left ( vec_new [u] ) 0 0 } }

// Go to the next row, and say how many bytes it has: 0 at the end.
@ bx_row inout BxRows r inout b ok → i {
    = . r at + . r at . r have
    : ~ b more T
    ~ & more < - ( vec_len [u] . r buf ) . r at . r width {
        ( bytes_drop_front . r buf . r at )
        = . r at 0
        : i want ? & >= . r left 0 < . r left BX_PIECE . r left BX_PIECE
        : ( Vec u ) piece ( bx_next . r src want ok )
        : i got ( vec_len [u] piece )
        = more > got 0
        ? >= . r left 0 { = . r left - . r left got } {}
        ( bytes_extend_bytes . r buf piece )
    }
    : i rest - ( vec_len [u] . r buf ) . r at
    = . r have ? < rest . r width rest . r width
    ^ . r have
}

// Write out what has gathered once it is worth a call.
@ bx_spill String out → v {
    ? > ( string_len out ) 32768 {
        ( bx_write out )
        ( string_clear out )
    } {}
}

// Whole input as bytes, for a tool that cannot begin before its end.
// Diagnostics included; `ok` says whether the returned Vec means anything.
@ bx_slurp s path inout b ok → ( Vec u ) {
    = ok T
    ? ( bx_is_stdin path ) { ^ ( read_all_stdin_bytes ) } {}
    ?? ( read_file_bytes path ) {
        T v → { ^ v }
        F e → {
            ( bx_err_at path ( bx_ioerr e ) )
            = ok F
            ^ ( vec_new [u] )
        }
    }
}

// ── Numbers ───────────────────────────────────────────────────────
//
// A count with the size suffixes every utility accepts: `b` (512),
// `k`/`K` (1024), `M`, `G`, and the decimal `kB`/`MB`/`GB`. Returns -1
// when the text is not a count at all, or none that an `i` holds, so a caller
// can diagnose it.
@ bx_count s text → i { ^ ( __bx_counted text F ) }

// The same for what is said in C's way: 0x10 is 16, and 010 is 8.
@ bx_offset s text → i { ^ ( __bx_counted text T ) }

@ __bx_counted s text b c_way → i {
    : ( Slice u ) text_v ( slice_of_str text )
    : i n ( nurl_str_len text )
    ? == n 0 { ^ -1 } {}
    : b hex && && c_way > n 2 && == ( slice_byte text_v 0 ) 48 == | ( slice_byte text_v 1 ) 32 120
    : i base ? hex 16 ? & & c_way > n 1 == ( slice_byte text_v 0 ) 48 8 10
    : ~ i i ? hex 2 0
    : ~ i val 0
    : ~ b any F
    ~ & < i n ? hex ( bx_is_hex ( slice_byte text_v i ) ) & ( bx_is_digit ( slice_byte text_v i ) ) < - ( slice_byte text_v i ) 48 base {
        : i digit ( bx_hex_val ( slice_byte text_v i ) )
        ? > val / - INT_MOST digit base { ^ -1 } {}
        = val + * val base digit
        = any T
        = i + i 1
    }
    ? ! any { ^ -1 } {}
    : i unit ( __bx_unit text_v i )
    ^ ? | < unit 0 > val / INT_MOST unit -1 * val unit
}

: i INT_MOST 9223372036854775807

// What the size suffix from `i` on stands for: 1 where there is none, -1 for what
// is not one.
@ __bx_unit ( Slice u ) text_v i i → i {
    : i n ( slice_len [u] text_v )
    ? == i n { ^ 1 } {}
    : i c ( slice_byte text_v i )
    : b kb & < + i 1 n == ( slice_byte text_v + i 1 ) 66
    : i rest ? kb - n + i 2 - n + i 1
    ? != rest 0 { ^ -1 } {}
    ? & == c 98 ! kb { ^ 512 } {}
    ? | == c 107 == c 75 { ^ ? kb 1000 1024 } {}
    ? == c 77 { ^ ? kb 1000000 1048576 } {}
    ? == c 71 { ^ ? kb 1000000000 1073741824 } {}
    ^ -1
}

@ bx_is_digit i c → b { ^ & >= c 48 <= c 57 }

@ bx_is_blank i c → b { ^ | == c 32 == c 9 }

@ bx_is_hex i c → b {
    ^ | ( bx_is_digit c ) | & >= c 97 <= c 102 & >= c 65 <= c 70
}

@ bx_hex_val i c → i {
    ? ( bx_is_digit c ) { ^ - c 48 } {}
    ? & >= c 97 <= c 102 { ^ + 10 - c 97 } {}
    ^ + 10 - c 65
}

// ── running one applet from another ──────────────────────────────────
//
// `bx_run_applet` is the dispatch table, and it lives in main.nu because it
// names every applet there is. The shell applet needs to call it, and a
// library module that imports the entry point is a circle — the publish gate
// compiles every module ALONE and would not resolve it. So main.nu hands the
// table over as a value at startup and sh.nu calls what it was given.
//
// The hook is set at start to none and replaced under its lock; a call
// copies the closure out first and runs it with the lock released, so an
// applet the hook runs may dispatch again (the shell running a script that
// runs the shell).

: BxDispatch { ( @ i s ( Vec String ) ) run }

@ __bx_dispatch_none → ( Locked ? BxDispatch ) { ^ ( locked_new [? BxDispatch] @ ?BxDispatch { F } ) }

: ( Locked ? BxDispatch ) g_bx_dispatch ( __bx_dispatch_none )

@ bx_dispatch_set sink ( @ i s ( Vec String ) ) f → v {
    ( locked_set [? BxDispatch] g_bx_dispatch @ ?BxDispatch { T @ BxDispatch { f } } )
}

// Does this machine have processes at all? Asked once, because the
// answer changes what a pipeline and a `$(…)` can mean, and a unikernel
// says no.
: ~ i g_bx_have_fork -1

@ bx_can_fork → b {
    ? < g_bx_have_fork 0 {
        : i32 pid ( fork )
        ? < # i pid 0 { = g_bx_have_fork 0 } {
            ? == # i pid 0 { ( _exit # i32 0 ) } {}
            : i _w ( posix_wait_exit # i pid )
            = g_bx_have_fork 1
        }
    } {}
    ^ != g_bx_have_fork 0
}

// Applets that change the process they run in: a shell its environment and its
// directory, `tar -C` its directory, `env` its environment, or it becomes the
// program it is given. Run
// from another applet they get a process of their own, or, on a machine that has
// none, what they did to the two is undone behind them.
@ __bx_own_process s name → b { ^ | | ( bx_streq name `sh` ) ( bx_streq name `ash` ) | ( bx_streq name `env` ) ( bx_streq name `tar` ) }

// -1 when nobody installed one, which is every caller that is not the
// multiplexer — a library used on its own has no applet table.
@ bx_dispatch s name ( Vec String ) argv → i {
    ? ! ( __bx_own_process name ) { ^ ( __bx_dispatch_here name argv ) } {}
    ? ( bx_can_fork ) {
        ( flush )
        : i32 pid ( fork )
        ? == # i pid 0 {
            : i rc ( __bx_dispatch_here name argv )
            ( flush )
            ( _exit # i32 rc )
        } {}
        ? > # i pid 0 { ^ ( posix_wait_exit # i pid ) } {}
    } {}
    : ( Vec String ) found ( env_list )
    : ?String dir ?? ( env_cwd ) { T d → @ ?String { T d } F _ → @ ?String { F } }
    : i rc ( __bx_dispatch_here name argv )
    ( __bx_env_back found )
    ?? dir { T d → { ?? ( env_chdir ( string_data d ) ) { T _ → {} F _ → {} } } F → {} }
    ^ rc
}

// The environment as `found` has it, every entry `NAME=value`.
@ __bx_env_back ( Vec String ) found → v {
    : ( Vec String ) now ( env_list )
    : ~ i k 0
    ~ < k ( vec_len [String] now ) {
        : s e ( string_data ( vec_at [String] now k ) )
        ?? ( env_unset ( nurl_str_slice e 0 ( nurl_str_find e `=` ) ) ) { T _ → {} F _ → {} }
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [String] found ) {
        : s e ( string_data ( vec_at [String] found k ) )
        : i eq ( nurl_str_find e `=` )
        ? > eq 0 {
            ?? ( env_set ( nurl_str_slice e 0 eq ) ( nurl_str_slice e + eq 1 - ( nurl_str_len e ) + eq 1 ) ) { T _ → {} F _ → {} }
        } {}
        = k + k 1
    }
}

@ __bx_dispatch_here s name ( Vec String ) argv → i {
    : ?BxDispatch d ( locked_get [? BxDispatch] g_bx_dispatch )
    ?? d {
        T h → {
            : ( @ i s ( Vec String ) ) f . h run
            ^ ( f name argv )
        }
        F → { ^ -1 }
    }
}

// Which applet names this binary answers to, and whether a given name is one
// of them. They live here rather than in main.nu because the shell applet
// asks the same question.
// Every applet, in the order `nurlbox` lists them, a blank round each.
@ __applet_list → s {
    ^ ` [ arch ash base64 basename cat chmod cksum clear cmp comm cp crc32 cut date dd df dirname dos2unix du echo egrep env expand expr factor false fgrep find fold free grep groups gunzip gzip head hexdump hostname id kill killall ln logname ls md5sum mkdir mktemp mount mv nl nproc od paste pidof printenv printf ps pwd readlink realpath rev rm rmdir sed seq sh sha1sum sha256sum sha512sum shuf sleep sort split stat strings sum sync tac tail tar tee test touch tr true truncate tty uname unexpand uniq unix2dos uptime usleep wc which whoami xargs xxd yes zcat `
}

@ _applet_names → ( Vec String ) {
    : ( Vec String ) all ( string_split ( string_from ( __applet_list ) ) ` ` )
    : ( Vec String ) v ( vec_new [String] )
    : i n ( vec_len [String] all )
    : ~ i i 0
    ~ < i n {
        ? != 0 ( nurl_str_len ( bx_at all i ) ) { ( vec_push [String] v ( string_from ( bx_at all i ) ) ) } {}
        = i + i 1
    }
    ^ v
}

// Is `name` one of ours? A binary invoked under a name it does not
// implement is the MULTIPLEXER — that is how `nurlbox` behaves when the
// unikernel's loader calls it `main`, and how a copy named anything else
// still works.
@ bx_is_applet s name → b {
    // (The shell asks for every command it runs.)
    ? | == 0 ( nurl_str_len name ) >= ( nurl_str_find name ` ` ) 0 { ^ F } {}
    ^ >= ( nurl_str_find ( __applet_list ) ( nurl_str_cat3 ` ` name ` ` ) ) 0
}
