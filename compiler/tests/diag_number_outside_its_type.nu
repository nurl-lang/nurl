// diag_number_outside_its_type.nu — a number written where a type goes that
// does not hold it: refused at the number, with the range and a cure. Each
// was cut to the type's low bits (AGORA-1546).

$ `stdlib/core/vec.nu`

: S { u a i8 b b c }
: | E { Byte u No }

: u global_byte 300
: u64 global_minus -1
: b global_flag 2

@ take u x → i { ^ # i x }

@ binding → v { : u x 300 }

@ negative → v { : u x -1 }

@ signed → v { : i8 x 200 }

@ wide → v { : i x 9223372036854775808 }

@ assigned → v { : ~ u16 x 0 = x 70000 }

@ argument → i { ^ ( take 256 ) }

@ pushed ( Vec u ) v → v { ( vec_push [u] v 300 ) }

@ field → S { ^ @ S { 1 128 F } }

@ field_stored inout S s → v { = . s a -5 }

@ element → v { : [u xs [u | 1 2 300] }

@ option → ?u { ^ @ ?u { T 300 } }

@ result → !i u { ^ @ !i u { F 300 } }

@ payload → E { ^ @ E { Byte 300 } }

@ operand u x → i { ^ # i + x 300 }

@ joined b c → v { : u x ? c 300 1 }

@ matched i k → v { : u x ?? k { 1 → 3 2 → 300 _ → 2 } }

@ returned → u { ^ 300 }

@ flag → v { : b x 2 }

@ cast_to_a_flag → b { ^ # b 7 }

@ main → i { ^ 0 }
