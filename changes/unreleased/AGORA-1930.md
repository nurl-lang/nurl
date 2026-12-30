### Performance

- **The compiler in the Linux archives runs 18 % fewer instructions on its own source, and 13 to 16 % fewer on other programs** (AGORA-1930). It is compiled by a profile of its own work (`tools/profile-nurlc.sh`), with the runtime's short functions in its code. It is also held to the fixed point: after the relink it must compile `nurlc.nu` to the bytes that the build proved.
