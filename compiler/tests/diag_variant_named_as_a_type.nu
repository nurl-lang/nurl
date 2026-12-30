// diag_variant_named_as_a_type.nu — a variant with the name of a type. A
// name at file scope is one thing: the literal below was read as a value of
// the struct where the struct is declared after the enum, and clang refused
// the module; with the struct first the same program ran.
: | Moves { Place Turn }
: Place { i x i hub }

@ main → i {
    : Moves m @ Moves { Place }
    ^ ?? m { Place → 1 Turn → 2 }
}
