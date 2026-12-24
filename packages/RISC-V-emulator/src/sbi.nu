// src/sbi.nu — the supervisor binary interface, version 2.0, answered by
// the emulator in the place of firmware.
//
// a7 is the extension and a6 the function; the error goes to a0 and the
// value to a1, but for the calls of version 0.1, which have only a0.

$ `machine.nu`
$ `mmio.nu`
$ `priv.nu`
$ `uart.nu`

: i SBI_OK 0
: i SBI_NOT_SUPPORTED -2
: i SBI_INVALID_PARAM -3
: i SBI_INVALID_ADDRESS -5
: i SBI_ALREADY_AVAILABLE -6

@ sbi_call Machine m → v {
    : Hart h . m hart
    : i eid ( hg h 17 )
    : i fid ( hg h 16 )
    : i a0 ( hg h 10 )
    : i a1 ( hg h 11 )
    ? < # u64 eid # u64 16 { ( __legacy m eid a0 ) ^ v } {}
    ?? eid {
        16 → { ( __base m fid a0 ) }
        1414090053 → { ( __timer m fid a0 ) }  // "TIME"
        7557193 → { ( __ipi m fid a0 a1 ) }  // "sPI"
        1380339267 → { ( __rfence m fid a0 a1 ) }  // "RFNC"
        4739917 → { ( __hart_state m fid a0 ) }  // "HSM"
        1397904212 → { ( __reset m fid a0 a1 ) }  // "SRST"
        1145193294 → { ( __console m fid a0 a1 ( hg h 12 ) ) }  // "DBCN"
        _ → { ( __answer m SBI_NOT_SUPPORTED 0 ) }
    }
}

@ __answer Machine m i err i val → v {
    ( hs . m hart 10 err )
    ( hs . m hart 11 val )
}

@ __known i eid → b {
    ^ ?? eid { 16 → T 1414090053 → T 7557193 → T 1380339267 → T 4739917 → T 1397904212 → T 1145193294 → T _ → & >= eid 0 < eid 9 }
}

@ __base Machine m i fid i a0 → v {
    ?? fid {
        0 → { ( __answer m SBI_OK 33554432 ) }  // version 2.0
        3 → { ( __answer m SBI_OK ? ( __known a0 ) 1 0 ) }
        // nobody has registered this implementation; vendor, architecture
        // and implementation of the hart read as its CSRs do
        1 → { ( __answer m SBI_OK 0 ) }
        2 → { ( __answer m SBI_OK 0 ) }
        4 → { ( __answer m SBI_OK 0 ) }
        5 → { ( __answer m SBI_OK 0 ) }
        6 → { ( __answer m SBI_OK 0 ) }
        _ → { ( __answer m SBI_NOT_SUPPORTED 0 ) }
    }
}

@ __set_timer Machine m i at → v { ( hs . m hart H_STIMECMP at ) }

@ __timer Machine m i fid i a0 → v {
    ? != fid 0 { ( __answer m SBI_NOT_SUPPORTED 0 ) ^ v } {}
    ( __set_timer m a0 )
    ( __answer m SBI_OK 0 )
}

// Does a hart mask (bits from `base` on, all harts for -1) name this hart?
@ __names_hart i mask i base → b { ^ | == base -1 & == base 0 != 0 & mask 1 }

@ __mask_ok i mask i base → b { ^ | == base -1 & == base 0 == 0 & mask -2 }

@ __ipi Machine m i fid i mask i base → v {
    ? != fid 0 { ( __answer m SBI_NOT_SUPPORTED 0 ) ^ v } {}
    ? ! ( __mask_ok mask base ) { ( __answer m SBI_INVALID_PARAM 0 ) ^ v } {}
    ? ( __names_hart mask base ) { ( hs . m hart H_MIP | ( hg . m hart H_MIP ) IP_SSIP ) } {}
    ( __answer m SBI_OK 0 )
}

// FENCE.I has nothing to do here: a store is seen by instruction fetch at
// once. The fences of virtual memory forget every translation.
@ __rfence Machine m i fid i mask i base → v {
    ? | < fid 0 > fid 2 { ( __answer m SBI_NOT_SUPPORTED 0 ) ^ v } {}
    ? ! ( __mask_ok mask base ) { ( __answer m SBI_INVALID_PARAM 0 ) ^ v } {}
    ? > fid 0 { ( tlb_clear_all m ) ( space_fence m 0 T ) } {}
    ( __answer m SBI_OK 0 )
}

@ __hart_state Machine m i fid i a0 → v {
    ?? fid {
        0 → { ( __answer m ? == a0 0 SBI_ALREADY_AVAILABLE SBI_INVALID_PARAM 0 ) }
        1 → { ( bus_turn_off . m bus 0 ) }  // the only hart stops
        2 → { ( __answer m ? == a0 0 SBI_OK SBI_INVALID_PARAM 0 ) }  // started
        _ → { ( __answer m SBI_NOT_SUPPORTED 0 ) }
    }
}

@ __reset Machine m i fid i kind i reason → v {
    ? != fid 0 { ( __answer m SBI_NOT_SUPPORTED 0 ) ^ v } {}
    ? | | < kind 0 > kind 2 | < reason 0 > reason 1 { ( __answer m SBI_INVALID_PARAM 0 ) ^ v } {}
    ( bus_turn_off . m bus ? == kind 0 reason -1 )
}

// The debug console: what a kernel writes goes where the serial port's
// output goes.
: i CONSOLE_MAX 65536

@ __console Machine m i fid i a0 i a1 i a2 → v {
    ?? fid {
        0 → {
            : i n ? | < a0 0 > a0 CONSOLE_MAX CONSOLE_MAX a0
            : ( Vec u ) text ( vec_new [u] )
            ? | != a2 0 ! ( bus_read . m bus a1 n text ) { ( __answer m SBI_INVALID_PARAM 0 ) ^ v } {}
            ~ c text { ( __serial_put m # i c ) }
            ( __answer m SBI_OK n )
        }
        1 → { ( __answer m SBI_OK 0 ) }  // nothing to read here
        2 → { ( __serial_put m & a0 255 ) ( __answer m SBI_OK 0 ) }
        _ → { ( __answer m SBI_NOT_SUPPORTED 0 ) }
    }
}

// one byte out of the serial port, as if the guest had written it there
@ __serial_put Machine m i c → v {
    ? ( is_mapped m UART_BASE ) { ( device_store m UART_BASE UART_BASE 1 c ) } {}
}

@ __legacy Machine m i eid i a0 → v {
    ? > eid 8 { ( __answer m SBI_NOT_SUPPORTED 0 ) ^ v } {}
    ?? eid {
        0 → { ( __set_timer m a0 ) }
        1 → { ( __serial_put m & a0 255 ) }
        3 → { ( hs . m hart H_MIP & ( hg . m hart H_MIP ) ~ IP_SSIP ) }
        4 → { ( hs . m hart H_MIP | ( hg . m hart H_MIP ) IP_SSIP ) }
        6 → { ( tlb_clear_all m ) ( space_fence m 0 T ) }
        7 → { ( tlb_clear_all m ) ( space_fence m 0 T ) }
        8 → { ( bus_turn_off . m bus 0 ) ^ v }
        _ → {}
    }
    // there is never a character to read
    ( hs . m hart 10 ? == eid 2 -1 0 )
}
