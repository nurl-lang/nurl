// A '% Drop' for a type the standard library declares ran in place of the library's release (AGORA-1463).
$ `stdlib/core/string.nu`

% Drop String { @ drop String self → v { ( nurl_println `dropped` ) } }

@ f → v { : String n ( string_from `a string long enough to live on the heap` ) ( nurl_println `body` ) }

@ main → i { ( f ) ^ 0 }
