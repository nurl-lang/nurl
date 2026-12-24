// drop_declared_for_a_string_replaces_the_librarys_release: a `% Drop String` ran in place of the library's own release, for every String of the program: each one's buffer leaked (AGORA-1463).
// Closed: a destructor for a type the standard library declares is refused at the impl, unless the library writes it.
// map: §7.6 | A2 | rejected | - | a `% Drop` for a type the standard library declares
$ `stdlib/core/string.nu`

% Drop String { @ drop String self → v { ( nurl_println `dropped` ) } }

@ f → v { : String n ( string_from `a string long enough to live on the heap` ) ( nurl_println `body` ) }

@ main → i { ( f ) ^ 0 }
