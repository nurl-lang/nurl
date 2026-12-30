### Changed

- **An operand left over at the end of a function that returns nothing is an
  error** (AGORA-2093), as it was everywhere else: `= . m 1 # u & # i . m 1 255 0xFC`
  masked with 255, and `0xFC` did nothing. nurlc took it for the body's value.
