// …and an enum of that name (AGORA-1753).
: | String { Empty Bytes i Ref s }

: Hold { String x i k }

@ show String x → v {
    ?? x {
        Empty → { ( nurl_println `empty` ) }
        Bytes n → { ( nurl_println_int n ) }
        Ref p → { ( nurl_println p ) }
    }
}

@ main → i {
    : Hold h @ Hold { @ String { Bytes 12 } 0 }
    ( show . h x )
    ( show @ String { Ref `text` } )
    ( show @ String { Empty } )
    ^ . h k
}
