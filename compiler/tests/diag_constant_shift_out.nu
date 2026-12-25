// A shift by the width or more has no value (AGORA-1540).
: i WORD 64

: i TOP << 1 WORD

@ main → i { ^ TOP }
