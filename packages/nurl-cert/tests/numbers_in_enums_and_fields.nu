// (AGORA-1317) An enum whose variants carry numbers alone (`Rect f f`),
// built and matched with its payloads bound, and numbers written into the
// fields of a struct taken `inout`: none of it is memory the model tracks
// (a number each), and the program is proved whole.
: | Shape {
    Circle f
    Rect f f
    Dot
}

: Acc { i count f total }

@ area Shape s → f {
    ^ ?? s {
        Circle r → * 3.0 * r r
        Rect w h → * w h
        Dot → 0.0
    }
}

@ add inout Acc a Shape s → v {
    = . a count + . a count 1
    = . a total + . a total ( area s )
}

@ main → i {
    : ~ Acc a @ Acc { 0 0.0 }
    : f side 2.0
    ( add a @ Shape { Circle 1.0 } )
    ( add a @ Shape { Rect side 3.0 } )
    ( add a @ Shape { Dot } )
    ^ - . a count 3
}
