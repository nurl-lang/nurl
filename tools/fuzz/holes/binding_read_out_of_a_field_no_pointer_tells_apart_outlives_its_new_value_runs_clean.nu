// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// binding_read_out_of_a_field_no_pointer_tells_apart_outlives_its_new_value_runs_clean:
// a value of `Dr` whose option is empty owns no memory, and one of `N` never does, yet
// each has a `% Drop` to run. The binding takes the replaced value over all the same,
// and it is dropped once.
// map: §7.6 | A3 | runs-clean | - | what a store replaces is told by all it owns, the numbers its own `% Drop` reads included, where no pointer tells it
$ `stdlib/core/string.nu`

: ~ i sum 0

: Dr { ? String o i n }

% Drop Dr { @ drop Dr d → v { = sum + sum . d n } }

: N { i n }

% Drop N { @ drop N d → v { = sum + sum . d n } }

: H { Dr f N g i k }

@ mk i n b full → Dr {
    ? full { ^ @ Dr { @ ?String { T ( string_from `a text of its own, long enough` ) } n } } {}
    ^ @ Dr { @ ?String { F } n }
}

@ want i got i exp s what → v {
    ? != got exp { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) } {}
}

@ f b c b full → v {
    : ~ H b @ H { ( mk 1 full ) @ N { 10 } 1 }
    : Dr keep ? c . b f ( mk 100 F )
    : N kept . b g
    = . b f ( mk 2 T )
    = . b g @ N { 20 }
    ( want sum 0 `nothing dropped yet` )
}

@ main → i {
    ( f T T )
    ( want sum 33 `read out of the field` )
    = sum 0
    ( f T F )
    ( want sum 33 `an empty one` )
    ^ 0
}
