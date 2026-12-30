// diag_global_value_pushed.nu — see diag_global_value_handed_over.nu: a Vec keeps
// the element it is given (AGORA-2098).
$ `stdlib/core/vec.nu`

: Dev { i id }

@ Dev_drop sink Dev d → v {}

: ~ Dev g_dev 0

unsafe @ pushed ( Vec Dev ) v → v { ( vec_push [Dev] v g_dev ) }

@ main → i {
    : ( Vec Dev ) v ( vec_new [Dev] )
    ( pushed v )
    ^ 0
}
