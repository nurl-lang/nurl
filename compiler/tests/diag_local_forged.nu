// diag_local_forged.nu — a Local is made by local_new alone: a literal could
// give one name's values another type.

$ `stdlib/core/string.nu`
$ `stdlib/std/local.nu`

@ main → i {
    : ( Local i ) n ( local_new [i] )
    : ( Local String ) t @ ( Local String ) { . n key }
    ^ 0
}
