// slice_payload_of_a_calls_result_read_after_a_sink: `?? ( mk n ) { T e → … F xs → + ( eat xs ) . xs 0 }`: the slice owns its buffer, `eat` releases it, and the arm reads it after.
// Closed: refused; the payload of a fresh result is the arm's own where it is a slice, a view only where it is an `s` or a pointer (agora #1439).
// map: §2.1 | A2 | rejected | - | a slice payload of a call's result, moved and read
@ mk i n → !i [i { ^ ? > n 2 @ !i [i { F [i | n 2 3] } @ !i [i { T n } }

@ eat sink [i x → i { ^ + . x 0 . x 1 }

@ go i n → i { ^ ?? ( mk n ) { T e → e F xs → + ( eat xs ) . xs 0 } }

@ main → i {
    ( nurl_println_int + ( go 1 ) ( go 4 ) )
    ^ 0
}
