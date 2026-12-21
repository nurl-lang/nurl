// An error the layout pre-pass raises in a struct body is reported at its
// own column also when the declaration's line begins inside a multi-line
// string (AGORA-1417): the caret marks the `[`.
: Wrap [A] { A v }
: s greeting `first
second` : Pair { i n } : Holder { ( Wrap [i ) field }

@ main → i { ^ 0 }
