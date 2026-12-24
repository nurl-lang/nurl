// tests/disasm_dump.nu — words on stdin, one hexadecimal number a line, to
// disassembly on stdout. tests/run.sh compares it with objdump.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `../src/disasm.nu`

@ main → i {
    : String text ( bytes_to_str ( read_all_stdin_bytes ) )
    : ( Vec String ) lines ( string_split text `\n` )
    ~ l lines {
        ? == ( string_len l ) 0 { continue } {}
        : ~ i x 0
        : ~ i k 0
        ~ < k ( string_len l ) {
            : i ch ( string_get l k )
            = x | << x 4 ? < ch 58 - ch 48 - ch 87
            = k + k 1
        }
        ( nurl_println ( string_data ( disasm x 0 ) ) )
    }
    ^ 0
}
