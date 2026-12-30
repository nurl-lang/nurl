### Fixed

- **`get-nurl.sh` beside another run that ends just then** no longer stops with "holds files
  that are not this installer's". It listed the working directory, and read whose it was
  only after that; the other run had taken its own away in between. It looks again now.
