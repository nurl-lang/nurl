// A `% Drop` belongs to a struct or an enum. A number has no release of its
// own: a `drop` declared for one ran for some bindings and not for others,
// and a field or a trait object of it did not compile (AGORA-1442).
% Drop u32 { @ drop u32 self → v {} }

: Tag { u32 id }

% Drop Tag { @ drop Tag self → v { ( nurl_println_int # i . self id ) } }

@ main → i {
    : Tag a @ Tag { # u32 7 }
    ^ 0
}
