// One alias for two modules that were imported before under others: a name is that of the
// module that declares it (AGORA-1606).
$ `compiler/tests/alias_of_two_modules_first_mod.nu` x
$ `compiler/tests/alias_of_two_modules_second_mod.nu` y
$ `compiler/tests/alias_of_two_modules_first_mod.nu` m
$ `compiler/tests/alias_of_two_modules_second_mod.nu` m

@ main → i { ( nurl_println_int + ( m::first ) + ( m::value__ptr ) ( m::plain ) ) ^ 0 }
