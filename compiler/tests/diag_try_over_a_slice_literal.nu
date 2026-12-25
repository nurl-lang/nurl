// `\ [ i | … ]` was read as a closure whose first parameter has no name.
@ first → !i i {
    : r \ [i | 1 2 3]
    ^ @ !i i { T . r 0 }
}

@ main → i { ^ 0 }
