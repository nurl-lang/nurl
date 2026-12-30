### Fixed

- **The payload of a parameter's option, pushed by a changeable name, is released once** (AGORA-2113). `?? o { T p → { : ~ X b p  ? c { = b ( mk ) } {}  ( vec_push [X] v b ) } F → {} }` of a value that cannot be copied released it twice: use after free in safe code. The function takes the option over, as it does when the payload is pushed by its own name, and a program that uses the option after the call is refused.
