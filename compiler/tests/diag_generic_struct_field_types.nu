// diag_generic_struct_field_types.nu — the types of a generic struct's fields
// are looked up where it is declared: LLVM met `%Runn` in its instance
// (AGORA-1380).

$ `stdlib/core/vec.nu`

: Good [T] { T a ( Vec T ) b ? T c ( @ T i ) d * T e [T f Late g ! T s h }

: Late { i n }

: One [T] { T a Runn b }

: Two [A B] { A a ( Vec Missing ) b B c }

: Three [T] { ( @ Nope T ) f }

@ main → i { ^ 0 }
