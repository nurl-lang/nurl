### Fixed

- **An error in a function whose parameters have an aliased library type is told as it is** (AGORA-2063). For `@ f ( zq::Vec s ) v` nurlc took the `::` for another language's `name: type`, and in place of the error in the body it advised to write the parameters otherwise.
