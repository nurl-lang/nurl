// diag_function_for_its_own_return_type.nu — a function's name is no type, in
// its own return type neither: the module had a type nobody defines
// (AGORA-2185).
@ own → own { ( nurl_panic `x` ) }

& `c` @ foreign i x → foreign

@ main → i { ^ 0 }
