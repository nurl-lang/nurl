// (AGORA-1305) A term that reads a library body (`parse_err_msg`, whole)
// but whose own main the checker refuses (a Vec read through an alias after
// a push through the owner it was moved from): certify's probe
// (`cert_probe_refused`) finds the refusal, and the term is made again with
// the library function a stub, as one with a stub anywhere is. The kernel
// then refuses the program, as it did before library bodies were read.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/errors.nu`

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    : ( Vec i ) w v
    ( vec_push [i] v 1 )
    ^ + ( vec_len [i] w ) ( nurl_str_len ( parse_err_msg @ ParseErr { Empty } ) )
}
