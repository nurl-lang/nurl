// A constant is computed in `i`: a result past it wrapped (AGORA-1540).
: i FAR 99999999999

: i FARTHER * FAR FAR

@ main → i { ^ FARTHER }
