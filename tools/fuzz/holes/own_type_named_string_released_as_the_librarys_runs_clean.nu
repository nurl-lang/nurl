// own_type_named_string_released_as_the_librarys_runs_clean: a program that imports nothing and has a struct `String` of its own, held by another struct.
// Closed: `%String` is the library's handle only where core/string.nu declares it (__str_sp, g_own_string). AGORA-1753; compiler/tests/own_types_named_like_the_librarys.nu has the other places.
// main fcc628d8: accepted; the drop of Bx read the text `ab` as a String's control block (global-buffer-overflow in nurl_vec_drop).
// map: §7.6 | A2 | runs-clean | - | AGORA-1753: a program's own struct named String was released as the library's
: String { s ptr }
: Bx { String t i n }

@ main → i { : Bx b @ Bx { @ String { `ab` } 2 } ( nurl_println . . b t ptr ) ^ - . b n 2 }
