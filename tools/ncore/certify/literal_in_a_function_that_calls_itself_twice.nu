// AGORA-1296: a recursive function that binds a literal and calls itself
// twice. The second call's block premises come back with the first call's
// frame (F.Frame's bound clause, #2960).

$ `stdlib/core/string.nu`

@ r2 i n → i {
    : s a `ab`
    ? <= n 0 { ^ 0 } {}
    ^ + ( r2 - n 1 ) ( r2 - n 2 )
}

@ main → i { ^ ( r2 3 ) }
