// diag_instance_type_as_written.nu — a type parameter used for a value: the
// message shows the instance's type as the program writes it (AGORA-2184).
$ `stdlib/core/vec.nu`

@ keep [A] A x → A { A ^ }

@ main → i { ^ ( vec_len [i] ( keep [( Vec i )] ( vec_new [i] ) ) ) }
