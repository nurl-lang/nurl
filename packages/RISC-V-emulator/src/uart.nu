// src/uart.nu — a serial port, the 16550A every guest knows.
//
// Eight registers of a byte. What is written goes to `out` in lines, or as
// soon as the machine has a moment; what `more` has to give is kept until
// the guest reads it.

$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `board.nu`

: i UART_BASE 268435456
: i UART_SIZE 256
: i UART_IRQ 10

// at most this much waits in either direction
: i UART_ROOM 4096

// the registers' values, in a vector
: i UR_IER 0
: i UR_LCR 1
: i UR_MCR 2
: i UR_SCR 3
: i UR_DLL 4
: i UR_DLM 5
: i UR_FCR 6
// the transmitter has run empty since the guest last heard of it
: i UR_THRE 7
// how much of the input has been read
: i UR_TAKEN 8

: Uart {
    ( Vec i ) r
    ( Vec u ) sent
    ( Vec u ) got
    ( @ v ( Vec u ) ) out
    ( @ ( Vec u ) ) more
}

// `out` gets the bytes the guest sends. `more` is asked now and then and
// returns what has been typed since, without waiting.
@ uart_new ( @ v ( Vec u ) ) out ( @ ( Vec u ) ) more → Device {
    : ( Vec i ) r ( vec_new [i] )
    : ~ i k 0
    ~ < k 9 { ( vec_push [i] r 0 ) = k + k 1 }
    // one port, held by all of its functions
    : ( Rc Uart ) p ( rc_new [Uart] @ Uart { r ( vec_new [u] ) ( vec_new [u] ) out more } )
    ^ @ Device {
        UART_BASE
        UART_SIZE
        UART_IRQ
        \ Bus bus i off i n → i { ( __uart_load ( rc_get [Uart] p ) off ) }
        \ Bus bus i off i n i x → v { ( __uart_store ( rc_get [Uart] p ) off & x 255 ) }
        \ → b { != ( __uart_cause ( rc_get [Uart] p ) ) 1 }
        \ Bus bus → v { ( __uart_tick ( rc_get [Uart] p ) ) }
    }
}

@ __r Uart t i k → i { ^ ( vec_at [i] . t r k ) }

@ __r_set Uart t i k i x → v { ( vec_put [i] . t r k x ) }

@ __waiting Uart t → i { ^ - ( vec_len [u] . t got ) ( __r t UR_TAKEN ) }

// the interrupt identification register: 1 for no interrupt
@ __uart_cause Uart t → i {
    : i ier ( __r t UR_IER )
    ? & != 0 & ier 1 > ( __waiting t ) 0 { ^ 4 } {}
    ? & != 0 & ier 2 != 0 ( __r t UR_THRE ) { ^ 2 } {}
    ^ 1
}

@ __uart_load Uart t i off → i {
    : b latch != 0 & ( __r t UR_LCR ) 128
    ^ ?? & off 7 {
        0 → ? latch ( __r t UR_DLL ) ( __uart_take t )
        1 → ? latch ( __r t UR_DLM ) ( __r t UR_IER )
        2 → {
            : i why ( __uart_cause t )
            ? == why 2 { ( __r_set t UR_THRE 0 ) } {}
            | why ? != 0 & ( __r t UR_FCR ) 1 192 0
        }
        3 → ( __r t UR_LCR )
        4 → ( __r t UR_MCR )
        // the transmitter is always empty; is there something to read?
        5 → | 96 ? > ( __waiting t ) 0 1 0
        6 → 176  // carrier, ready, clear to send
        _ → ( __r t UR_SCR )
    }
}

@ __uart_take Uart t → i {
    ? == ( __waiting t ) 0 { ^ 0 } {}
    : i at ( __r t UR_TAKEN )
    : i c # i ( vec_at [u] . t got at )
    ( __r_set t UR_TAKEN + at 1 )
    ? == ( __waiting t ) 0 { ( vec_clear [u] . t got ) ( __r_set t UR_TAKEN 0 ) } {}
    ^ c
}

@ __uart_store Uart t i off i x → v {
    : b latch != 0 & ( __r t UR_LCR ) 128
    ?? & off 7 {
        0 → {
            ? latch { ( __r_set t UR_DLL x ) ^ v } {}
            ( vec_push [u] . t sent # u x )
            ( __r_set t UR_THRE 1 )
            ? | == x 10 >= ( vec_len [u] . t sent ) UART_ROOM { ( __uart_flush t ) } {}
        }
        1 → {
            ? latch { ( __r_set t UR_DLM x ) ^ v } {}
            // asking for it when the transmitter is empty is an interrupt
            ? & != 0 & x 2 == 0 & ( __r t UR_IER ) 2 { ( __r_set t UR_THRE 1 ) } {}
            ( __r_set t UR_IER & x 15 )
        }
        2 → {
            ( __r_set t UR_FCR & x 1 )
            ? != 0 & x 2 { ( vec_clear [u] . t got ) ( __r_set t UR_TAKEN 0 ) } {}
        }
        3 → { ( __r_set t UR_LCR x ) }
        4 → { ( __r_set t UR_MCR & x 31 ) }
        7 → { ( __r_set t UR_SCR x ) }
        _ → {}
    }
}

@ __uart_flush Uart t → v {
    ? == ( vec_len [u] . t sent ) 0 { ^ v } {}
    : ( @ v ( Vec u ) ) out . t out
    ( out . t sent )
    ( vec_clear [u] . t sent )
}

@ __uart_tick Uart t → v {
    ( __uart_flush t )
    ? > ( __waiting t ) 0 { ^ v } {}
    : ( @ ( Vec u ) ) more . t more
    : ( Vec u ) typed ( more )
    ( vec_clear [u] . t got )
    ( __r_set t UR_TAKEN 0 )
    ~ c typed { ? < ( vec_len [u] . t got ) UART_ROOM { ( vec_push [u] . t got c ) } {} }
}
