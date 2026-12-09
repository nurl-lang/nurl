// raw_field_handed_over_by_a_null_store_read_after_the_struct_runs_clean: AGORA-1153 — a raw pointer read out of a `% Drop` struct's raw-pointer field, a null stored into that field, the struct released at the end of its block, the pointer read and freed after: the drop frees the null, so the pointer is the reader's
// map: §2.10 | A2 | runs-clean | - | AGORA-1153: a constant stored into a sealed representation's raw-pointer field hands over the pointer read out of it (--engine-rawwalk accepts it too; it refuses the twin that keeps the pointer in the field, or stores it back)

: ~ i g_drops 0

: DH { * u buf i id }

// why raw: the drop frees the struct's raw buffer by hand, the release the probe checks happens once
% Drop ( DH ) { unsafe @ drop DH h → v { = g_drops + g_drops 1 ( nurl_free # s . h buf ) } }

// why raw: a malloc'd block stored in a raw-pointer field, the representation the probe's rule is about
unsafe @ mk i id → DH {
    : *u m ( malloc 16 )
    ( nurl_poke m 0 42 )
    ^ @ DH { # *u m id }
}

// why raw: reads the raw field, stores a null into it and frees the pointer after: the hand-over under test
unsafe @ take b keep → i {
    : ~ * u p # *u 0
    ? keep {
        : DH db ( mk 1 )
        : *u q . db buf
        = . db buf # *u 0
        = p q
    } {}
    : i v ( nurl_peek p 0 )
    ( nurl_free # s p )
    ^ v
}

@ main → i {
    : i v ( take T )
    ? | != v 42 != g_drops 1 {
        ( nurl_eprintln `probe check failed: the pointer handed over was not the reader's` )
        ^ 1
    } {}
    ^ 0
}
