// Handing back a field that cannot be copied, read out of a call's
// result whose type has a destructor of its own: the result is lent by an
// owner of its own for the rest of the scope (h330), dropped on the way out
// with the field in it — as a local's would be. (Without that destructor the
// field leaves the result: field_of_a_call_s_result_released_once.nu.)
: Conn {
    i fd
}

% Drop Conn {
    @ drop Conn c → v {}
}

: Plain {
    Conn c
    i n
}

% Drop Plain {
    @ drop Plain p → v {}
}

@ mk → Plain {
    ^ @ Plain { @ Conn { 1 } 0 }
}

@ take → Conn {
    ^ . ( mk ) c
}

@ main → i {
    : Conn c ( take )
    ^ . c fd
}
