### Fixed

- Two TLS handshakes that hand their connections to the kernel at once no longer
  race for the flag that says SIGPIPE is ignored (AGORA-2176).
