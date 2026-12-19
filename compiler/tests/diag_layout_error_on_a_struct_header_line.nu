// An error the layout pre-pass raises in a struct body is reported on the
// source line, at the source column (AGORA-1372). The pass reparses the
// body from its `{`, so on the declaration's own line the column is
// counted from there: the caret marks the `[`, not a token as many places
// from the line's start.
: Wrap [A] { A v }
: Holder { ( Wrap [i ) field }

@ main → i { ^ 0 }
