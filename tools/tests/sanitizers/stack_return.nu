// Deliberately hand back the address of the callee's stack, as a number,
// which is what raw code can do past the checker.
: Counter { i n i max }

unsafe @ place inout Counter c → i { ^ # i ( mem_addr c ) }

unsafe @ make i n → i {
    : ~ Counter c @ Counter { n 100 }
    ^ ( place c )
}

unsafe @ main → i {
    : *Counter p # *Counter ( make 41 )
    ( nurl_println_int . p n )
    ^ 0
}
