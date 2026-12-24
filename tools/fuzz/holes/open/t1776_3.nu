$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

@ main → i { ?? ( recover \ → v { : ( Vec i ) v ( vec_with_cap [i] 4611686018427387904 ) } ) { T _ → {} F e → {} } ^ 0 }
