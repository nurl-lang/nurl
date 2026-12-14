// pick answers per call and its owned answer is a fresh String (`retost`): A2's results are owned or lent, so it is not translated (AGORA-1197).
$ `stdlib/core/string.nu`

@ pick String p b c → String {
    ? c { ^ p } {}
    ^ ( string_from `fresh` )
}

@ main → i {
    : String a ( string_from `x` )
    : String r ( pick a F )
    ^ ( string_len r )
}
