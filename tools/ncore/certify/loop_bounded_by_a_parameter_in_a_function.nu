// AGORA-1296: a numeric function whose loop is bounded by its parameter.
// The loop's relation states the function's frame of variables (b + nvars
// <= nv), so a round's bound checks on them decide; the rounds' proof
// gets the body's simp budget.

@ sum i limit → i {
    : ~ i n 0
    : ~ i acc 0
    ~ < n limit {
        = acc + acc n
        = n + n 1
    }
    ^ acc
}

@ main → i { ^ ( sum 10 ) }
