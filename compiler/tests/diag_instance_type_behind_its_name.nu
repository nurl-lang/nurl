// diag_instance_type_behind_its_name.nu — `x T` for `T x` in a generic: the
// message shows the instance's type as the program writes it (AGORA-2184).
$ `stdlib/core/vec.nu`

@ turned [T] x T → T { ^ x }

@ main → i { ^ ( vec_len [i] ( turned [( Vec i )] ( vec_new [i] ) ) ) }
