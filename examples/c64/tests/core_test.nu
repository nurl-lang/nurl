// examples/c64/tests/core_test.nu — the C64 core against damaged input.
//
// Run:  ./nurl.sh examples/c64/tests/core_test.nu /tmp/t && /tmp/t
// Prints one line per case; exits 0 when all of them hold.

$ `examples/c64/core.nu`

: ~ i g_failed 0

@ check s name b ok → v {
    ( nurl_print ? ok `ok   ` `FAIL ` ) ( nurl_print name ) ( nurl_print `\n` )
    ? ok {} { = g_failed + g_failed 1 }
}

@ poke ( Vec u ) d i at i x → v { ( vec_put [u] d at # u x ) }

// A disk whose directory names one PRG, at track 1, sector 0. That sector
// links to (nt, ns) and holds a file that loads at $C000.
@ disk_with i nt i ns → ( Vec u ) {
    : ( Vec u ) d ( vec_zeroed [u] 174848 )
    : i dir ( d64_off 18 1 )
    ( poke d + dir 1 255 )
    ( poke d + dir 2 0x82 ) ( poke d + dir 3 1 )
    : i at ( d64_off 1 0 )
    ( poke d at nt ) ( poke d + at 1 ns )
    ( poke d + at 3 0xC0 ) ( poke d + at 4 0xEA )
    ^ d
}

@ main → i {
    : C64Mem mem ( c64_memory )
    : ~ C64 m ( c64_on mem )

    ( disk_attach m ( slice_from_vec [u] ( disk_with 0 4 ) ) )
    ( check `a one-sector file loads at its address` == 0xC000 ( disk_autostart m ) )
    ( check `its bytes are in RAM` == 0xEA ( ram_rd m 0xC000 ) )

    ( disk_attach m ( slice_from_vec [u] ( disk_with 1 0 ) ) )
    ( disk_find_first m )
    ( check `a sector chain that loops stops at the buffer's end` == 65536 ( disk_read_file m ) )

    ( disk_attach m ( slice_from_vec [u] ( disk_with 0 0 ) ) )
    ( disk_find_first m )
    ( check `a last sector that uses no byte is an empty file` == 0 ( disk_read_file m ) )

    ( disk_attach m ( slice_from_vec [u] ( vec_zeroed [u] 100 ) ) )
    ( check `a disk cut short has no file` == 0 ( disk_autostart m ) )

    ( mem_load m ( slice_of_str `ab` ) 0xFFFF )
    ( check `an image wraps at the top of memory` & == 97 ( ram_rd m 0xFFFF ) == 98 ( ram_rd m 0 ) )
    ^ g_failed
}
