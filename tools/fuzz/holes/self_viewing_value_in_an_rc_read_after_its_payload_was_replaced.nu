// self_viewing_value_in_an_rc_read_after_its_payload_was_replaced: an Rc made of a value whose slice field views its own Vec field; a view read out of the payload, the payload replaced, the view read
// rc_set releases the old payload, the Vec the view points into with it. A core library function that replaces a part of its argument is let do so where a view inside that part views that part (§2.4, AGORA-869): this is the view copied out of it first, which the replacement still ends.
// main 87f2efc, the default build: refused ('x' borrows from an element of 'r', ended at the rc_set); --walk-decides: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a view out of a self-viewing Rc payload, read after the payload was replaced
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: H2 { ( Slice i ) s ( Vec i ) v }

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : ( Rc H2 ) r ( rc_new [H2] @ H2 { s a } )
    : ( Slice i ) x . ( rc_get [H2] r ) s
    ( rc_set [H2] r @ H2 { ( slice_empty [i] ) ( vec_new [i] ) } )
    ^ - ( slice_at [i] x 0 ) 5
}
