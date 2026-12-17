// (AGORA-1317) An enum whose variants carry numbers alone (`Rect f f`),
// built with its payloads from constants and number variables and matched
// with them bound: none of it is memory the model tracks (a number each),
// and the program is proved whole.
: | Shape {
    Circle f
    Rect f f
    Dot
}

@ area Shape s → f {
    ^ ?? s {
        Circle r → * 3.0 * r r
        Rect w h → * w h
        Dot → 0.0
    }
}

@ count_nonzero Shape a Shape b Shape c → i {
    : ~ i n 0
    ? > ( area a ) 0.0 { = n + n 1 } {}
    ? > ( area b ) 0.0 { = n + n 1 } {}
    ? > ( area c ) 0.0 { = n + n 1 } {}
    ^ n
}

@ main → i {
    : f side 2.0
    ^ - ( count_nonzero @ Shape { Circle 1.0 } @ Shape { Rect side 3.0 } @ Shape { Dot } ) 2
}
