// A constant that divides by 0 was 0, without a word (AGORA-1540).
: i NONE 0

: i SHARE / 100 NONE

@ main → i { ^ SHARE }
