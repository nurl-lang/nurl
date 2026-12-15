// pick answers per call: its parameter (lent) or a fresh String (owned, `retost`), nurlc's per-call ownership bit. A2 reads it through an owner cell the caller hands it (A2/DynCell.lean): the fresh answer goes into the cell, the result lends the cell's payload or the parameter, and the cell's scope end in the caller is nurlc's release under the bit. pick and main are translated (AGORA-1286; until then pick was refused, AGORA-1197). keep hands pick's result back: a move of a borrow by main's reading, and an answer per call of its own neither fresh nor a parameter's: left untranslated, not refused.
$ `stdlib/core/string.nu`

@ pick String p b c → String {
    ? c { ^ p } {}
    ^ ( string_from `fresh` )
}

@ keep String p → String {
    ^ ( pick p T )
}

@ main → i {
    : String a ( string_from `x` )
    : String r ( pick a F )
    : String k ( keep a )
    ^ + ( string_len r ) ( string_len k )
}
