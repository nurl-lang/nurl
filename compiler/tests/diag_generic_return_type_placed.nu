// diag_generic_return_type_placed.nu — a generic function's return type is read
// where it is called, before its instance is made: an error in it stands in the
// file, at the word that is wrong (AGORA-2185).
@ wraps [T : Send]
T x
i k → ( Nowhere T ) { ( nurl_panic `x` ) }

@ main → i { ( wraps [i] 1 2 ) ^ 0 }
