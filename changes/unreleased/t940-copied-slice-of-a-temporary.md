### Fixed

- **A function that hands back a copy of its slice parameter can be
  called on a temporary** (AGORA-940). `@ dups [s t → [s { ^ ( mem_dup
  t ) }` called as `: [s s ( dups ( mks ) )` was refused with "the result
  of 'dups' may view its argument 1, a temporary this statement made".
  The borrow walk knew better (`^0`: the copy holds what the elements
  view), but the raw provenance graph read the returned copy as pointing
  into the parameter and could not tell it from a view of the
  parameter's buffer. A returned `( mem_dup p )` of a parameter of safe
  code now reaches p only through what p holds (`retptre##`). A
  temporary is released after the call when that is all the result
  reaches and the argument's elements own nothing: a `[s`, or a slice of
  numbers. A copy of a slice whose elements own something (`[String`),
  and one whose views point into another temporary, are refused as
  before. Hole probe
  `mem_dup_of_a_temporary_slice_of_views_handed_back_runs_clean`.
