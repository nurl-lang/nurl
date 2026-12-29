// diag_generic_fn_holds_the_next.nu — a template with an open '{' and a
// function after it with a '}' too many: the braces come out even, and `main`
// was text of the template: no error, and no `main` (AGORA-2027).

@ pick [T] T a T b i which → T {
    ? > which 0 {
        ^ a
        ^ b
    }

    @ main → i
    ^ ( pick [i] 1 2 0 )
}
