// nurl_print_n takes the text's length on trust: only an `unsafe`
// function may call it (AGORA-1225).
@ main → i {
    ( nurl_print_n `ab` 1000 )
    ^ 0
}
