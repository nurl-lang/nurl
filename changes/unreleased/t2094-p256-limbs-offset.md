### Fixed

- **`_p256_be32_to_limbs` read past its buffer for an offset near 2^63**
  (AGORA-2094): `off + 32` wrapped below the length (`stdlib/std/p256_field.nu`).
  Such an offset reads zeros, as every other one past the end does.
