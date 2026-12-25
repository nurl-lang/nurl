### Fixed

- **An option of an element, bound whole and handed back, leaves its Vec**
  (AGORA-1803). `: ( Vec String ) v ( names )  : ?String e ( vec_get [String] v 0 )  ^ e`
  handed back a String that `v` released on the way out: use after free.
- **An element handed back out of a name that only borrows its Vec stays in it**
  (AGORA-1803). With `: ~ ( Vec String ) v p  = v p`, or `v` bound to `? c p ( mk )`,
  `?? ( vec_get [String] v 0 ) { T x → { ^ x } … }` emptied the caller's Vec at
  that place and called the element the caller's own as well.
- **`^ @ ?T { T ( vec_at [T] v k ) }` lends the element under every name of the
  Vec** (AGORA-1803), as it does when the Vec is read out of a parameter's field
  directly. Under a name it was a silent copy, and a push into it was lost.
