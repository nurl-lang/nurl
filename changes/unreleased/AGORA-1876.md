### Fixed

- **Two builds of NURL on Windows started in the same second no longer fail** (AGORA-1876): `build.bat` kept its log in `%TEMP%` under a name drawn with `%RANDOM%`, which cmd seeds from the clock in whole seconds, so both had the same file and the second stopped. The logs are in the checkout's own `build\logs` now.
