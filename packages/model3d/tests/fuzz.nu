// tests/fuzz.nu — files damaged on purpose: every reader has to answer with a
// scene or a reason, soon, and never fall over.
//
//   fuzz <rounds> <seed> <file> …
//
// Each file is read `rounds` times, each time with a few of its bytes, numbers
// or lengths changed, cut short, or with a piece of it said twice. What is read
// is also written as GLB and, if small, in every other format. A round that takes
// more than two seconds is a failure. (A panic ends the program: the last line on
// standard error before it names the file and the round.)

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/zip.nu`
$ `src/model3d.nu`

: Dice { i x }

@ roll inout Dice d i n → i {
    = . d x ^^ . d x << . d x 13
    = . d x ^^ . d x # i >> # u64 . d x 7
    = . d x ^^ . d x << . d x 17
    ^ ? < n 1 0 % & . d x 4611686018427387903 n
}

@ put_text ( Vec u ) v i at s text → v {
    : ( Slice u ) t ( slice_of_str text )
    : ~ i k 0
    ~ & < k ( slice_len [u] t ) < + at k ( vec_len [u] v ) { ( vec_put [u] v + at k # u ( slice_byte t k ) ) = k + k 1 }
}

// A number somewhere in the text becomes another of the same length.
@ change_number ( Vec u ) v inout Dice d → v {
    : i n ( vec_len [u] v )
    ? == n 0 { ^ } {}
    : ~ i at ( roll d n )
    : ~ i tries 0
    ~ & < tries 4096 ! ( _tx_digit # i ( vec_at [u] v at ) ) { = at % + at 1 n = tries + tries 1 }
    : i how ( roll d 8 )
    ~ & < at n ( _tx_digit # i ( vec_at [u] v at ) ) {
        ( vec_put [u] v at # u ? == how 0 57 ? == how 1 48 ? == how 2 45 + 48 ( roll d 10 ) )
        = at + at 1
        ? > how 5 { ^ } {}
    }
}

@ damage ( Vec u ) v0 inout Dice d → ( Vec u ) {
    : ~ ( Vec u ) v ( vec_clone [u] v0 )
    : i times + 1 ( roll d 4 )
    : ~ i t 0
    ~ < t times {
        : i n ( vec_len [u] v )
        ? < n 4 { ^ v } {}
        // the front of a file says most about it
        : i at ( roll d ? == 0 ( roll d 3 ) ? < n 256 n 256 n )
        : i how ( roll d 11 )
        ? == how 0 { ( vec_put [u] v at # u ( roll d 256 ) ) } ? == how 1 { ( vec_put [u] v at # u ^^ # i ( vec_at [u] v at ) << 1 ( roll d 8 ) ) } ? & == how 2 < + at 4 n {
            : i w ( roll d 7 )
            ( slice_put_u32_le ( slice_from_vec [u] v ) at ? == w 0 0 ? == w 1 -1 ? == w 2 2147483647 ? == w 3 2147483648 ? == w 4 65536 ? == w 5 1 ( roll d 1000000 ) )
        } ? == how 3 { : b _t ( vec_truncate [u] v at ) } ? | == how 4 | == how 9 == how 10 { ( change_number v d ) } ? == how 5 {
            // a piece said twice
            : i len ( roll d ? < - n at 200 - n at 200 )
            : ( Vec u ) w ( vec_with_cap [u] + n len )
            ( vec_extend_range [u] w v 0 + at len )
            ( vec_extend_range [u] w v at - n at )
            = v w
        } ? == how 6 {
            // …or left out
            : i len ( roll d ? < - n at 200 - n at 200 )
            : ( Vec u ) w ( vec_with_cap [u] n )
            ( vec_extend_range [u] w v 0 at )
            ( vec_extend_range [u] w v + at len - - n at len )
            = v w
        } ? == how 7 { ( put_text v at ? == 0 ( roll d 2 ) `1e999` ? == 0 ( roll d 2 ) `-1` `nan` ) } { ( vec_put [u] v at # u ? == 0 ( roll d 2 ) 255 0 ) }
        = t + t 1
    }
    ^ v
}

// What a package holds is damaged inside it.
@ damage_zip ( Vec u ) v inout Dice d → ( Vec u ) {
    ? == 0 ( roll d 8 ) { ^ ( damage v d ) } {}
    ?? ( zip_open v ) {
        T z → {
            : Zip w ( zip_new )
            : i n ( zip_count z )
            : i which ( roll d n )
            : ~ i k 0
            ~ < k n {
                ?? ( zip_name_at z k ) {
                    T name → {
                        ?? ( zip_extract z k ) {
                            T data → {
                                : b hit | == k which ( string_ends_with name `.model` )
                                : ( Vec u ) out ? hit ( damage data d ) ( vec_clone [u] data )
                                ?? ( zip_add_stored w ( string_data name ) out ) { T _ → {} F _ → {} }
                            }
                            F _ → {}
                        }
                    }
                    F → {}
                }
                = k + k 1
            }
            ^ ( zip_finish w )
        }
        F _ → {}
    }
    ^ ( damage v d )
}

// The lengths in a GLB's front made right again, so that what is inside is read.
@ mend_glb ( Vec u ) v → v {
    ? < ( vec_len [u] v ) 20 { ^ } {}
    : ( Slice u ) b ( slice_from_vec [u] v )
    ( slice_put_u32_le b 0 0x46546C67 )
    ( slice_put_u32_le b 4 2 )
    ( slice_put_u32_le b 8 ( slice_len [u] b ) )
}

@ main → i {
    ? < ( nurl_argv_count ) 4 { ( nurl_eprintln `usage: fuzz <rounds> <seed> <file> …` ) ^ 2 } {}
    : i rounds ( nurl_str_to_int ( nurl_argv_get 1 ) )
    : ~ Dice d @ Dice { + 88172645463325252 * 7919 ( nurl_str_to_int ( nurl_argv_get 2 ) ) }
    // (each round's file is kept here before it is read)
    : String keep ?? ( env_get `FUZZ_KEEP` ) { T k → k F → ( string_new ) }
    // (the round that never ends, to see that somebody notices)
    : i stall ?? ( env_get `FUZZ_STALL` ) { T k → ( nurl_str_to_int ( string_data k ) ) F → -1 }
    : ~ i good 0
    : ~ i bad 0
    : ~ i slowest 0
    : ~ i a 3
    ~ < a ( nurl_argv_count ) {
        : s path ( nurl_argv_get a )
        : String ext ( path_extension path )
        : Around around ( around_dir ( string_data ( path_dirname path ) ) )
        : b zipped ( string_ends_with ( string_to_lower ( string_from path ) ) `.3mf` )
        : b glb ( string_ends_with ( string_to_lower ( string_from path ) ) `.glb` )
        ?? ( read_file_bytes path ) {
            T v → {
                : ~ i k 0
                ~ < k rounds {
                    ( nurl_eprint path ) ( nurl_eprint ` round ` ) ( nurl_eprintln ( nurl_str_int k ) )
                    ~ == k stall { ( sleep_ms 1000 ) }
                    : ( Vec u ) w ? zipped ( damage_zip v d ) ( damage v d )
                    ? & glb != 0 ( roll d 4 ) { ( mend_glb w ) } {}
                    ? > ( string_len keep ) 0 { ?? ( write_file_bytes ( string_data keep ) w ) { T _ → {} F _ → { ( nurl_eprint `cannot write ` ) ( nurl_eprintln ( string_data keep ) ) ^ 1 } } } {}
                    : i t0 ( monotonic_ns )
                    ?? ( model_read ( slice_from_vec [u] w ) ( string_data ext ) around ) {
                        T sc → {
                            = good + good 1
                            ?? ( gltf_glb sc ) { T _ → {} F _ → {} }
                            ? < ( vec_len [u] w ) 100000 {
                                ?? ( model_write sc `obj` `m` ) { T _ → {} F _ → {} }
                                ?? ( model_write sc `ply` `m` ) { T _ → {} F _ → {} }
                                ?? ( model_write sc `stl` `m` ) { T _ → {} F _ → {} }
                                ?? ( model_write sc `3mf` `m` ) { T _ → {} F _ → {} }
                                ?? ( model_write sc `splat` `m` ) { T _ → {} F _ → {} }
                            } {}
                        }
                        F e → { = bad + bad 1 ? == 0 ( string_len e ) { ( nurl_println `FAIL an error without a reason` ) ^ 1 } {} }
                    }
                    : i ms / - ( monotonic_ns ) t0 1000000
                    ? > ms slowest { = slowest ms } {}
                    ? > ms 2000 {
                        ( nurl_print `FAIL too slow: ` ) ( nurl_print path ) ( nurl_print ` round ` ) ( nurl_print ( nurl_str_int k ) ) ( nurl_print ` ms ` ) ( nurl_println ( nurl_str_int ms ) )
                        ^ 1
                    } {}
                    = k + k 1
                }
            }
            F _ → { ( nurl_print `cannot read ` ) ( nurl_println path ) ^ 2 }
        }
        = a + a 1
    }
    ( nurl_print `ok   fuzz: read ` ) ( nurl_print ( nurl_str_int good ) ) ( nurl_print `, refused ` ) ( nurl_print ( nurl_str_int bad ) ) ( nurl_print `, slowest ms ` ) ( nurl_println ( nurl_str_int slowest ) )
    ^ 0
}
