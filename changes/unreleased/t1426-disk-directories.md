### Performance

- **Files whose names begin alike are made on a FAT disk in time that grows with
  the directory, not with its cube** (AGORA-1426). The short name `NAME~1.EXT` was
  looked for in the whole directory for every number tried, so two hundred such
  files took 474 times as long as fifty. One walk finds the first free number
  now: fifteen times. Making forty files took 32 000 M instructions and takes 9 M.
- **Listing a FAT directory goes on where the last call stopped** (AGORA-1426),
  where each name was looked for from the start, and a byte of the sector read
  last is found at once.
- **An ext4 directory gets an index when its first block is full** (AGORA-1426),
  as Linux gives it one on a volume with `dir_index`, if the volume has a
  journal. A name was looked for, and room for it, in every block. The
  two-thousandth file of a directory is made in 270 000 instructions instead of
  1 150 000, however many come after it.
