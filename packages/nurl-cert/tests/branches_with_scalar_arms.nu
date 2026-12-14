// AGORA-1263: branches whose arms only change numbers. The binary's
// branches make no drop operation, an empty diamond each, which the
// positions pass straight through; the term's branches are placed in place,
// both arms from the same point (`EmbE.ite` with walks of no step).

@ pick i s → i {
    : ~ i r 0
    ? == s 0 { = r 5 } {}
    ? == s 1 { = r 7 } { = r 9 }
    ^ r
}

@ main → i { ^ ( pick 1 ) }
