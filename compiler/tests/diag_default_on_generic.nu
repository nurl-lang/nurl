// A default on a generic function's parameter is refused where it is written.
@ pick [T] T a
i n = 3 → T { ^ a }

@ main → i { ^ ( pick [i] 1 2 ) }
