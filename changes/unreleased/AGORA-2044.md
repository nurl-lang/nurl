### Fixed

- **A closure that makes a raw string and is given to a library function that keeps its result is refused** (AGORA-2044). `vec_map`, `iter_map`, `par_map_index`, `vec_clone_with`, `vec_filter_with`, `map_clone_with`, `box_clone_with` and `res_map_err` stored the string where nothing owns it, and each one leaked. The error is at the closure. **To migrate:** let the closure hand back a `String` (`\ s x → String { ^ ( string_from ( nurl_str_cat x y ) ) }`, with `String` as the type argument). One that hands back a view of a string that something else owns compiles as before.
