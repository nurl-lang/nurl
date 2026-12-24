// drop_declared_for_an_own_type_with_a_library_name_runs_clean: a program that imports no core/string may declare a `String` of its own, and its `% Drop` is right (beside AGORA-1463).
// map: §7.6 | A2 | runs-clean | - | a `% Drop` for a type of the program's own named like a library one
: String { i n }

% Drop String { @ drop String self → v { ( nurl_println_int . self n ) } }

@ main → i { : String n @ String { 4 } ^ 0 }
