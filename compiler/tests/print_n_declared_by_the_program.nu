// A program's own declaration of nurl_print_n, the runtime entry point
// every module's inline nurl_print calls, is the module's only one: the
// header registers it like any runtime function and does not declare it
// a second time (AGORA-1225). Literal, computed, null and empty texts
// print as they always did.
& `c` @ nurl_print_n s text i count → v

unsafe @ say s t i n → v { ( nurl_print_n t n ) }

@ main → i {
    ( nurl_print `lit\n` )
    ( say `abc\n` 4 )
    : s e # s 0
    ( nurl_print e )
    ( nurl_print `` )
    : s w ( nurl_str_int 42 )
    ( nurl_print w )
    ( nurl_print `\ndone\n` )
    ^ 0
}
