// raw_struct_pointer_into_its_own_vec_viewed_after_the_struct_was_taken: AGORA-1151 — a raw struct's pointer into the Vec it owns beside it is its own, not a loan on the Vec; a view made from that pointer is a view of the struct, ended where the struct is handed to a callee that takes it (which frees the Vec)
// map: §2.10 | A2 | rejected | - | AGORA-1151: a view read out of a sealed representation's pointer ends with the representation (--engine-rawwalk refuses it too)
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

raw : R { * u p ( Vec u ) o }

// why raw: takes a raw pointer into the Vec the struct owns beside it, the self-pointer under test
unsafe @ mk → R {
    : ( Vec u ) v ( vec_zeroed [u] 4 )
    : *u q ( vec_data [u] v )
    ^ @ R { q v }
}

// why raw: makes a view from that raw pointer; the checker must end it with the struct
unsafe @ view R r → ( Slice u ) { ^ ( slice_from_raw [u] . r p 4 ) }

@ eat sink R r → v {}

@ main → i {
    : R r ( mk )
    : ( Slice u ) s ( view r )
    ( eat r )
    ^ ( slice_len [u] s )
}
