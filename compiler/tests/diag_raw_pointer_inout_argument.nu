// diag_raw_pointer_inout_argument.nu — a field or an element a raw pointer
// points at, handed to an `inout` parameter: the callee writes through the
// pointer, so it is raw memory as `= . p x v` is. The null pointer is legal
// in safe code, and `. p k` of it is any address.

: Rec { i a i n }

@ bump inout i x → v { = x + x 1 }

@ a_field → v {
    : *Rec p # *Rec 0
    ( bump . p n )
}

@ an_element i k → v {
    : ~ * i p # *i 0
    ( bump . p k )
}

@ of_a_parameter * Rec p → v { ( bump . p a ) }

@ in_a_closure → ( @ v ) {
    ^ \ → v {
        : *Rec p # *Rec 0
        ( bump . p n )
    }
}

unsafe @ vouched * Rec p → v { ( bump . p n ) }

@ main → i { ^ 0 }
