#ifndef BRIDGY_SHIM_H
#define BRIDGY_SHIM_H
#include <stddef.h>
#include <stdint.h>
#include "pkcs11_min.h"

// Re-encodes the one malformed command shape the Viettel driver emits (one-byte
// Lc followed by a two-byte Le) as a standard extended APDU. Returns the new
// length, or 0 when the input needs no change or `out` is too small.
size_t bridgy_fix_apdu(const uint8_t *in, size_t inLen, uint8_t *out, size_t outCap);

// Loads the driver at `path` and patches it so it runs from there: commands are
// passed through bridgy_fix_apdu, and the driver is told it sits at its
// install path (it refuses to initialise otherwise).
// Returns 0 on success; on failure returns non-zero and `err` (if not NULL)
// points at a static description.
int bridgy_p11_load(const char *path, bridgy_p11 *out, const char **err);

// Number of commands rewritten so far (diagnostics).
uint64_t bridgy_fixup_count(void);
#endif
