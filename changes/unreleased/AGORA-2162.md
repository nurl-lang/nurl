### Fixed

- **`regex_compile` refuses a pattern whose groups nest more than 1 000 deep** (AGORA-2162), with `BadFormat`. It read them by calls, without a bound, and a pattern of 200 000 open parentheses ended the process.
