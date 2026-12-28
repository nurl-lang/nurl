// tests/guests/baremetal/decode_check.nu — verify that every code word
// of a bare-metal flat binary decodes with the a64 toolkit, and print
// its disassembly. llvm-objdump 18 cannot disassemble raw binaries
// (no -b binary mode), so this is the reference check for the flat
// guests.
//
// Usage: decode_check FILE NWORDS
//   Prints one line per word among the first NWORDS 4-byte words:
//     <offset>  0x<word>  <disassembly>
//   and exits 1 if any of those words fails a64_decode (the message
//   bytes after the code are data, not instructions, so the code word
//   count is given explicitly). Exit 0 when all NWORDS decode.
//
// Build (from the package root):
//   env -i PATH=/usr/bin:/bin HOME=$HOME NURL_STDLIB=$HOME/.nurl \
//     $HOME/.nurl/nurl.sh tests/guests/baremetal/decode_check.nu /tmp/decode_check

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `deps/a64/src/a64.nu`

@ dc_hex8 String o i v → v {
    ( string_push_str o `0x` )
    : ~ i k 7
    ~ >= k 0 {
        : i d & >> v * k 4 15
        ( string_push_char o ? < d 10 + 48 d + 87 d )
        = k - k 1
    }
}

@ main → i {
    : ( Vec String ) argv ( env_args_list )
    ? < ( vec_len [String] argv ) 3 {
        ( nurl_eprintln `usage: decode_check FILE NWORDS` )
        ^ 2
    } {}
    ?? ( string_to_int ( vec_at [String] argv 2 ) ) {
        F e → {
            ( nurl_eprintln `decode_check: bad word count` )
            ^ 2
        }
        T nw → {
            ?? ( read_file_bytes ( string_data ( vec_at [String] argv 1 ) ) ) {
                F e → {
                    ( nurl_eprintln `decode_check: cannot read file` )
                    ^ 1
                }
                T img → {
                    : i n ( vec_len [u] img )
                    ? < n * nw 4 {
                        ( nurl_eprintln `decode_check: file shorter than the word count` )
                        ^ 1
                    } {}
                    : ~ i bad 0
                    : ~ i k 0
                    ~ < k nw {
                        : i off * k 4
                        : i b0 # i ( vec_at [u] img off )
                        : i b1 # i ( vec_at [u] img + off 1 )
                        : i b2 # i ( vec_at [u] img + off 2 )
                        : i b3 # i ( vec_at [u] img + off 3 )
                        : i w | | | b0 << b1 8 << b2 16 << b3 24
                        : i op ( a64_decode w )
                        ? == op -1 { = bad + bad 1 } {}
                        : String line ( string_new )
                        ( string_push_int line off )
                        ( string_push_str line `  ` )
                        ( dc_hex8 line w )
                        ( string_push_str line `  ` )
                        ( string_push_str line ( string_data ( a64_disasm w off ) ) )
                        ( nurl_println ( string_data line ) )
                        = k + k 1
                    }
                    ? == bad 0 {
                        ( nurl_println `decode_check: all words decode` )
                        ^ 0
                    } {
                        ( nurl_eprintln ( nurl_str_cat `decode_check: ` ( nurl_str_cat ( nurl_str_int bad ) ` words failed to decode` ) ) )
                        ^ 1
                    }
                }
            }
        }
    }
}
