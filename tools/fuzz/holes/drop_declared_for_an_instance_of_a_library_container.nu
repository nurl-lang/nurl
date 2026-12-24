// drop_declared_for_an_instance_of_a_library_container: the same for `( Vec i )`, whose generic the library declares (AGORA-1463).
// map: §7.6 | A2 | rejected | - | a `% Drop` for an instance of a library generic
$ `stdlib/core/vec.nu`

% Drop ( Vec i ) { @ drop ( Vec i ) self → v { ( nurl_println `dropped` ) } }

@ main → i { : ( Vec i ) n ( vec_new [i] ) ( vec_push [i] n 4 ) ^ 0 }
