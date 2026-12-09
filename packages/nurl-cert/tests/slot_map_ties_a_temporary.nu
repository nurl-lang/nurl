// (AGORA-1195) A call's result held in a temporary is tied to its core
// variable by id: nurlc's --slot-names notes `; nurl.slot %rN #<id> <line>`,
// for one line can hold several temporaries of one type and a temporary has
// no name. Both Strings of line 12 are dropped in the `if` arm. Each
// register slot names its own temporary in A2's numbering, below main's `nvars`;
// before, both were given numbers past it, tied to nothing.

$ `stdlib/core/string.nu`

@ main → i {
    : ~ i n 0
    ? > 1 0 { = n + ( string_len ( string_from `xy` ) ) ( string_len ( string_from `abc` ) ) } {}
    ^ n
}
