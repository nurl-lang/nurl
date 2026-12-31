### Performance

- **SHA-256 on several threads** (AGORA-2193). The tables that the library builds
  once and all threads read (SHA-2's and Keccak's constants, CRC, base64, P-256,
  X25519, ML-KEM, inflate) lay in the heap of the thread that came first, on cache
  lines with whatever else it has there. Where that thread writes its neighbour all
  the time, each write takes the line from all who read the table: on four threads
  a SHA-256 took 1.7 times as long for each as on one, a SHA3-256 1.4 times. Each
  table has lines of its own now, and it takes the same.
