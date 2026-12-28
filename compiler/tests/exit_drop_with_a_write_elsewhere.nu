// What `main` drops last is left to the process only where it can do nothing but
// release memory. A destructor that writes to memory other than its own variables
// is not one of those: `show`, bound first and dropped last, reads what the
// destructors of the marks wrote.
$ `stdlib/core/mem.nu`
$ `stdlib/core/vec.nu`

raw : Mark { * i cell i n }

% Drop Mark {
    unsafe @ drop sink Mark self → v { = . . self cell 0 + * 10 . . self cell 0 . self n }
}

raw : Show { * i cell }

% Drop Show {
    unsafe @ drop sink Show self → v {
        ( nurl_print `written: ` )
        ( nurl_println_int . . self cell 0 )
        ( nurl_free # *u . self cell )
    }
}

unsafe @ main → i {
    : *i cell # *i ( nurl_alloc 8 )
    = . cell 0 0
    : Show show @ Show { cell }
    : ( Vec Mark ) marks ( vec_new [Mark] )
    ( vec_push [Mark] marks @ Mark { cell 1 } )
    ( vec_push [Mark] marks @ Mark { cell 2 } )
    ( nurl_println_int ( vec_len [Mark] marks ) )
    ^ 0
}
