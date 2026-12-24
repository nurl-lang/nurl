// src/ops_int.nu — integer helpers the instruction table's semantics use.

// the low 32 bits, sign-extended and zero-extended
inline @ sx32 i x → i { ^ >> << x 32 32 }

inline @ zx32 i x → i { ^ & x 4294967295 }

// ── a loaded value, zero-extended, brought to its instruction's form ──

inline @ ext1s i x → i { ^ >> << x 56 56 }

inline @ ext1u i x → i { ^ x }

inline @ ext2s i x → i { ^ >> << x 48 48 }

inline @ ext2u i x → i { ^ x }

inline @ ext4s i x → i { ^ ( sx32 x ) }

inline @ ext4u i x → i { ^ x }

inline @ ext8s i x → i { ^ x }
