// A function named like one that every program has takes its place, for the
// library too, so it is to hand back the same (AGORA-1552; one that does:
// function_named_like_a_runtime_string_function.nu).
@ free i a → i { ^ a }

@ main → i { ^ ( free 3 ) }
