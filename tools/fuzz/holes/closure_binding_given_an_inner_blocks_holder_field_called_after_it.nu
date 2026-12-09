// closure_binding_given_an_inner_blocks_holder_field_called_after_it: a `: ~` closure binding given a closure field of an inner block's local holder (`= f . h cb`), called after the block released h
// Control for closure_binding_given_an_inner_blocks_holder_field_called_there_runs_clean: f borrows h's closure, whose env h's drop released; the call after the block is refused, where it is made.
// Refused by the borrow walk and by the ownership engine alike.
// map: §2.10 | A1 | rejected | - | AGORA-877 control: a closure binding given an inner block's holder's closure field, called after the block ends it
$ `stdlib/core/string.nu`

: Holder { ( @ i ) cb i z }

@ main → i {
    : i x 42
    : ~ ( @ i ) f \ → i { ^ 0 }
    {
        : Holder h @ Holder { \ → i { ^ x } 0 }
        = f . h cb
        ( nurl_println_int ( f ) )
    }
    ( nurl_println_int ( f ) )
    ^ 0
}
