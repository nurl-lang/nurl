### Fixed

- A connection that one fiber or thread reads and another writes: the reader
  could be told of the writer's last call instead of its own. A read that had
  nothing to read yet then looked like a dead connection, and the two raced
  over one word (AGORA-1987).
