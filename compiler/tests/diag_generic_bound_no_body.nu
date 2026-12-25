// diag_generic_bound_no_body.nu — a BOUNDED generic function whose body
// brace is missing.
//
// diag_generic_fn_no_body.nu is the plain form (`@ f [T] → T`). The
// signature pre-pass knows both as templates and names the missing brace,
// since the next declaration, a function, would be read as the body.
// diag_generic_fn_no_body_before_a_struct.nu is the case it lets pass:
// the '{' it finds there is a struct's, and the parser's own report
// says which brace is missing. (The bounded spelling reached a bug of
// the collector once that no hand-written program had used.)

@ ship [T : Send] T v → i
^ 0
}

@ main → i {
    ^ 0
}
