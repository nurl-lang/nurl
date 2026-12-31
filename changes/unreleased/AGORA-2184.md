### Fixed

- An error in an instance of a generic struct points at the word of the template
  that is wrong; it stood some columns to the left, and where the line began
  inside a string it was replaced by "unterminated string". Three messages show
  an instance's type as the program writes it (AGORA-2184).
