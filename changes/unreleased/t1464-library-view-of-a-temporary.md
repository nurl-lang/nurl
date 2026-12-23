### Fixed

- **A view a standard library function hands back keeps its temporary**
  (AGORA-1464). `( nurl_println ( json_str_data ( json_str_lit … ) ) )`
  released the `Json` when `json_str_data` returned, and the text was read
  after that: a use after free in safe code. It was so for every library
  function that uses no raw memory and hands back a view of an argument.
