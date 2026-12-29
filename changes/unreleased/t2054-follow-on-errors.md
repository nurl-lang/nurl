### Fixed

- An error in an instance of a generic struct stands in the template also where
  another error came before it, not at line 1 of the file; a field named like a
  template's parameter is shown as the program writes it (AGORA-2054).
