// diag_match_bool_value_uncovered.nu — a `??` over a `b` that gives a value has
// an arm for both `T` and `F`, or a `_`. (AGORA-1769)

@ pick b yes → i { ^ ?? yes { T → 3 } }

@ main → i { ^ ( pick F ) }
