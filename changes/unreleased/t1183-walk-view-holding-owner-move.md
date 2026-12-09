### Fixed

- **`--walk-decides`: a struct value that owns storage and holds a view is moved when it is stored into a container, a literal or a sink** (AGORA-1183). The walk tracked such a value (`: E x @ E { xa ( slice_from_vec z ) }`) as a borrow, for the views it holds. So `( vec_push es x )` neither moved `x` nor handed the views of `x`'s own fields to the Vec's element. A read of `x` after the push was accepted, and so was a view of `. x v` read after the element was removed (valgrind: invalid read).
  - A keeping call or a literal store now treats a borrow that owns storage of its own (`__bck_d_owner`: a struct literal whose type drops, `bty_`) as the owner it is: it becomes stored or moved. Later reads are refused, and `bck_borrow_sweep0` hands the views of its fields to the container, so a drop of that element ends them. Such a move is not reported as a borrow released as if owned.
  - A struct of views only owns nothing and is still the borrow it was.
  - The walk no longer falsely refuses such a value handed to a `sink` parameter (`( eat x )` for `@ eat sink E e`) as "a borrow released as if it owned the value". It is moved there, as the default mode already accepted.
  - The ownership engine (the default) already refused these programs; no verdict of the default mode changes.
  - Hole probes `view_of_a_field_of_a_view_holding_struct_pushed_then_removed_is_refused` and `vec_element_viewing_a_later_pushed_sibling_buffer_after_that_sibling_is_removed_is_refused` are now refused by the walk too.
