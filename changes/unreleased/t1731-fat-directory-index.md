### Performance

- **FAT: a directory that is looked into again and again has an index in memory** (AGORA-1731). A lookup, a create, a rename and a remove read the directory from its start, and a create did so once more for every short name that was taken. 40 files made in one directory cost 101 million instructions and take 2 million; 2000 are made in 20 ms. The index is made when the walks over a directory have read twice what it holds, points at places that are read and compared before they are used, and goes with the volume. What is on the disk is written as before.

### Fixed

- **FAT: the number in a `NAME~N` short name is the number** (AGORA-1731). Its digits went to the wrong places, always as `0`: `REP~ 000TXT`. The names ran out after 465 files that begin alike, and a create then answered ENOSPC on an empty volume. Files made so keep their names, long and short.
