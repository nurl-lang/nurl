// What `main` drops last is left to the process only where it can do nothing but
// release memory. A volatile write is seen by who else looks at that memory (a
// device, a segment another program has too), so a destructor that makes one runs,
// for a Vec's elements as well. `show` was bound first and is dropped last:
// it reads what the ports' destructors wrote.
$ `stdlib/core/mem.nu`
$ `stdlib/core/vec.nu`

raw : Port { * i reg i n }

% Drop Port {
    unsafe @ drop sink Port self → v {
        : i was ( volatile_load . self reg )
        ( volatile_store . self reg + * was 10 . self n )
    }
}

raw : Show { * i reg }

% Drop Show {
    unsafe @ drop sink Show self → v {
        ( nurl_print `written: ` )
        ( nurl_println_int ( volatile_load . self reg ) )
        ( nurl_free # *u . self reg )
    }
}

unsafe @ main → i {
    : *i reg # *i ( nurl_alloc 8 )
    ( volatile_store reg 0 )
    : Show show @ Show { reg }
    : ( Vec Port ) ports ( vec_new [Port] )
    ( vec_push [Port] ports @ Port { reg 1 } )
    ( vec_push [Port] ports @ Port { reg 2 } )
    ( nurl_println_int ( vec_len [Port] ports ) )
    ^ 0
}
