// diag_type_mistake_rare_forms.nu — a call that gives no value, a vector
// register, a cast, type arguments and members no value of the type has
// (AGORA-1379).

$ `stdlib/core/string.nu`

// Nothing to bind.
@ nothing i n → v { ^ v }

@ bind_nothing → i { : r ( nothing 3 ) ^ 0 }
// A vector register beside a scalar operator.
@ add_registers v128 a v128 b → v128 { ^ + a b }

@ compare_registers v128 a v128 b → b { ^ == a b }
// A float is cast to an integer only.
@ cast_a_float f x → i { : ?i t # ?i x ^ 0 }
// Type arguments for a function that takes none.
@ plain i n → i { ^ n }

@ instance_of_plain → i { ^ ( plain [i] 3 ) }
// Parts by number.
@ part_of_an_option ? i o → i { ^ . o 5 }
// A store into what has no parts.
@ store_into_a_number → i { : ~ i n 3 = . n x 4 ^ n }

@ main → i { ^ 0 }
