#include "bridgy_shim.h"
#include <string.h>

size_t bridgy_fix_apdu(const uint8_t *in, size_t inLen, uint8_t *out, size_t outCap) {
    if (inLen <= 7) return 0;
    size_t lc = in[4];
    // No valid ISO 7816-4 APDU has this length: short case 4 is 5+Lc+1, and an
    // extended APDU starts its length field with 00 (handled by inLen <= 7).
    if (inLen != 5 + lc + 2) return 0;
    size_t outLen = 4 + 3 + lc + 2;
    if (outCap < outLen) return 0;
    memcpy(out, in, 4);
    out[4] = 0;
    out[5] = 0;
    out[6] = (uint8_t)lc;
    memcpy(out + 7, in + 5, lc);
    out[7 + lc] = in[inLen - 2];
    out[8 + lc] = in[inLen - 1];
    return outLen;
}
