// src/power.nu — the register a guest turns the machine off with, where a
// kernel without firmware finds one: the "test finisher" of SiFive's boards.

$ `stdlib/core/vec.nu`
$ `board.nu`

: i POWER_BASE 1048576
: i POWER_SIZE 4096

@ power_new → Device {
    ^ @ Device {
        POWER_BASE
        POWER_SIZE
        0
        \ Bus bus i at i n → i { 0 }
        \ Bus bus i at i n i x → v { ? == at 0 { ( __power bus x ) } {} }
        ( no_line )
        ( no_tick )
    }
}

@ __power Bus bus i x → v {
    ?? & x 65535 {
        21845 → { ( bus_turn_off bus 0 ) }  // 0x5555
        13107 → { ( bus_turn_off bus >> x 16 ) }  // 0x3333, a failure
        30583 → { ( bus_turn_off bus -1 ) }  // 0x7777
        _ → {}
    }
}
