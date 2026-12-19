// A wrong count of type arguments in a struct written on one line is
// reported at the source column, under the source line (AGORA-1372). The
// layout pre-pass reparses a reconstructed body (`{ i n ( P i ) p }`),
// and the error came from there, with that text and its column.
: P [A B] { A a B b }
: H { i n ( P i ) p }

@ main → i { ^ 0 }
