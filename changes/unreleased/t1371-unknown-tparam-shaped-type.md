### Fixed

- **A type spelled like a type parameter that nothing declares is an unknown type** (AGORA-1371). Consider `: B { ( Vec Q ) a }` or `: B { Q a }`, outside any generic, with no struct, enum or generic parameter named `Q`. nurlc took `Q` for a still-abstract type parameter, so it neither checked nor instantiated the type, and the module referenced a type nothing defines. clang then failed with "invalid indices for extractvalue". Now it is refused where it is written: `unknown type 'Q' — no struct or enum named 'Q' is declared, and no generic declares a type parameter of that name`.
  - nurlc records every name a generic declares as a type parameter: a generic function's, a generic struct's or enum's, a trait's. Each is recorded as its list is read.
  - Once every declaration's header is read, a parameter-shaped name that is neither a declared type nor any generic's parameter is an unknown type. This applies to a generic's type argument (`parse_type_paren`) and to a bare type (`check_type_known`).
  - The names inside a compound argument (`*Q`, `?Q`) are checked the same way.
  - A generic's own parameters stay abstract in its text, and a struct named like a parameter (`Q2`) is a type, as before.

  In-repo code needed no change: the corpus, the 86 package entries and every example compile as before. Tests: `diag_unknown_type_spelled_like_a_type_parameter`, `diag_unknown_bare_type_spelled_like_a_type_parameter`, `diag_unknown_type_spelled_like_a_type_parameter_behind_a_pointer`, `generic_parameter_names_stay_abstract_in_their_templates`.
