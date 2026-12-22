### Performance

- **`mapped_willneed` asks for the pages of its range, not for the 64 KiB
  around them** (std/mmap, AGORA-1467): the start is rounded down to the
  machine's page (`posix_const `PAGESIZE``), where it was rounded to a
  granule that is a page everywhere. Rows of 136 bytes scattered over a
  21 GB table cost the disk 4 KiB each instead of up to 64, and the page
  cache as much less. `mapped_dontneed` lets go of whole pages likewise.
