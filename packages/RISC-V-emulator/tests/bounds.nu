// tests/bounds.nu — what the facts of src/jit/facts.nu mean, in numbers.

$ `../src/run.nu`

: i STEP 2048  // what one instruction may move a bound by

// how far out a NEAR and a WIDE value may be once a run has moved them by `d`
@ near_by i d → i { ^ + 4294971392 d }

@ wide_by i d → i { ^ + 300647718912 d }

@ within i x i lo i hi → b { ^ & >= x lo <= x hi }

// Which facts are true of x on a machine whose memory lies in [low, top)? A
// bit each, as in facts.nu.
@ true_of i x i low i top i d → i {
    : i word ? == x ( sx32 x ) 1 0
    : i small ? ( within x - -17179869184 d + 17179869184 d ) 2 0
    : i near ? ( within x - low ( near_by d ) + top ( near_by d ) ) 4 0
    : i wide ? ( within x - low ( wide_by d ) + top ( wide_by d ) ) 8 0
    : i span ? ( within x - -292057776128 d + 292057776128 d ) 16 0
    ^ | | | | word small near wide span
}
