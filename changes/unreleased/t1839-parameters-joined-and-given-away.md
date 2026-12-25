### Fixed

- **Two parameters joined under a name, each by a second name, and given away**
  (AGORA-1839). `@ f b c String a String o → … { : String p a  : String q o
  : String v ? c p q  ( set z v ) }`, `set` storing its `sink` in an `inout`: the
  function released the value that `z` held from then on. `set` is handed a copy.
