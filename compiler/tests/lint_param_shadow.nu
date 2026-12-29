// lint_param_shadow.nu — `--lint` reports a binding that takes a parameter's
// name, in a function and in a closure; not one that takes a local's.

@ shadowing i z → i {
    : i z + z 7
    ^ z
}

@ of_a_local i n → i {
    : ~ i sum 0
    ? > n 1 { : i k 1 = sum + sum k } {}
    ? > n 2 { : i k 2 = sum + sum k } {}
    ^ sum
}

@ main → i {
    : ( @ i i ) f \ i q → i { : i q * q 2 ^ q }
    ^ + + ( shadowing 1 ) ( of_a_local 3 ) ( f 2 )
}
