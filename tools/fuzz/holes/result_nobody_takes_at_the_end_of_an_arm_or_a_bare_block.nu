// result_nobody_takes_at_the_end_of_an_arm_or_a_bare_block: `? c { ( mk ) } { ( log ) }` and `{ ( mk ) }` as statements: the fresh value was released by no one.
// In both arms, nested, in a loop, out of a match, a local of the arm, and a call that lends on some runs.
// map: §7.1 | A2 | runs-clean | - | AGORA-1577: a `?` or `??` without a value releases what an arm of it made, a bare block what it ends with
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ pick b c String a → String { ? c { ^ a } {} ^ ( mk ) }

@ log → v { ( nurl_print `.` ) }

@ run b c String a → v {
    ? c { ( mk ) } { ( log ) }
    ? c { ( log ) } { ( mk ) }
    ? c { : String z ( mk ) z } { ( log ) }
    ? c { ( pick ! c a ) } { ( log ) }
    ? c { ( pick c a ) } { ( log ) }
    ? c { ? c { ( mk ) } { ( mk ) } } { ( log ) }
    ? c { { ( mk ) } } {}
    { ( mk ) }
    { ( pick c a ) }
    { { ( pick ! c a ) } }
    ?? @ ?i { T 1 } { T n → { { ( mk ) } } F → {} }
    : ~ i k 0
    ~ < k 2 { = k + k 1 { ( mk ) } }
}

@ main → i {
    : String a ( mk )
    ( run T a )
    ( run F a )
    ( nurl_println ( string_data a ) )
    ^ 0
}
