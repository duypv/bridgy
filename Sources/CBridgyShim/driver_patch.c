// Fixes applied to the Viettel PKCS#11 driver.
//
// Mechanism: after dlopen, the driver's own import pointers for SCardTransmit
// and dladdr are rewritten to the replacements below. A dyld __interpose table
// was tried first and rejected: dyld ignores one that lives in the main
// executable, and SwiftPM links this target statically.
#include "bridgy_shim.h"
#include <PCSC/winscard.h>
#include <PCSC/wintypes.h>
#include <dlfcn.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <mach/mach.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define DRIVER_INSTALL_PATH "/usr/local/lib/viettel-ca_v6.dylib"

static char *g_driver_path = NULL;
static _Atomic uint64_t g_fixups = 0;

static void bridgy_set_driver_path(const char *path) {
    // Set once and never freed: the patched dladdr may be reading it on another thread.
    if (g_driver_path || !path) return;
    g_driver_path = strdup(path);
}

uint64_t bridgy_fixup_count(void) { return atomic_load(&g_fixups); }

static int32_t bridgy_SCardTransmit(SCARDHANDLE card, const SCARD_IO_REQUEST *sendPci,
                             const unsigned char *send, uint32_t sendLen,
                             SCARD_IO_REQUEST *recvPci, unsigned char *recv, uint32_t *recvLen) {
    uint8_t fixed[512];
    size_t n = bridgy_fix_apdu(send, sendLen, fixed, sizeof fixed);
    if (n == 0) return SCardTransmit(card, sendPci, send, sendLen, recvPci, recv, recvLen);
    atomic_fetch_add(&g_fixups, 1);
    return SCardTransmit(card, sendPci, fixed, (uint32_t)n, recvPci, recv, recvLen);
}

static int bridgy_dladdr(const void *addr, Dl_info *info) {
    int rv = dladdr(addr, info);
    const char *driver = g_driver_path;
    if (rv && driver && info->dli_fname && strcmp(info->dli_fname, driver) == 0)
        info->dli_fname = DRIVER_INSTALL_PATH;
    return rv;
}

// Points every import slot for `symbol` (with leading underscore) in the image
// at `header` to `replacement`. Returns the number of slots rewritten.
static int rebind(const struct mach_header_64 *header, const char *symbol, void *replacement) {
    const struct segment_command_64 *linkedit = NULL, *text = NULL;
    const struct symtab_command *symtab = NULL;
    const struct dysymtab_command *dysymtab = NULL;
    const struct load_command *lc = (const void *)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const void *)lc;
            // segname is a fixed 16-byte field and need not be NUL-terminated.
            if (strncmp(seg->segname, SEG_LINKEDIT, sizeof seg->segname) == 0) linkedit = seg;
            else if (strncmp(seg->segname, SEG_TEXT, sizeof seg->segname) == 0) text = seg;
        } else if (lc->cmd == LC_SYMTAB) symtab = (const void *)lc;
        else if (lc->cmd == LC_DYSYMTAB) dysymtab = (const void *)lc;
    }
    if (!linkedit || !text || !symtab || !dysymtab) return 0;
    uintptr_t slide = (uintptr_t)header - text->vmaddr;
    uintptr_t linkeditBase = slide + linkedit->vmaddr - linkedit->fileoff;
    const struct nlist_64 *symbols = (const void *)(linkeditBase + symtab->symoff);
    const char *strings = (const char *)(linkeditBase + symtab->stroff);
    const uint32_t *indirect = (const void *)(linkeditBase + dysymtab->indirectsymoff);

    int count = 0;
    lc = (const void *)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *seg = (const void *)lc;
        const struct section_64 *sect = (const void *)(seg + 1);
        for (uint32_t j = 0; j < seg->nsects; j++, sect++) {
            uint32_t type = sect->flags & SECTION_TYPE;
            if (type != S_LAZY_SYMBOL_POINTERS && type != S_NON_LAZY_SYMBOL_POINTERS) continue;
            void **slots = (void **)(slide + sect->addr);
            size_t n = sect->size / sizeof(void *);
            size_t symbolLen = strlen(symbol);
            for (size_t k = 0; k < n; k++) {
                // Never trust the tables' own indices: stay inside each one.
                if ((uint64_t)sect->reserved1 + k >= dysymtab->nindirectsyms) break;
                uint32_t index = indirect[sect->reserved1 + k];
                if (index & (INDIRECT_SYMBOL_ABS | INDIRECT_SYMBOL_LOCAL)) continue;
                if (index >= symtab->nsyms) continue;
                uint32_t strx = symbols[index].n_un.n_strx;
                if (strx >= symtab->strsize || symtab->strsize - strx <= symbolLen) continue;
                if (strncmp(strings + strx, symbol, symbolLen + 1) != 0) continue;
                // __DATA_CONST is read-only after binding: open the page, patch, close it again.
                vm_address_t page = (vm_address_t)&slots[k] & ~(vm_address_t)(vm_page_size - 1);
                int readOnly = strncmp(seg->segname, "__DATA_CONST", sizeof seg->segname) == 0;
                if (vm_protect(mach_task_self(), page, vm_page_size, 0,
                               VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY) != KERN_SUCCESS) continue;
                slots[k] = replacement;
                if (readOnly) vm_protect(mach_task_self(), page, vm_page_size, 0, VM_PROT_READ);
                count++;
            }
        }
    }
    return count;
}

int bridgy_p11_load(const char *path, bridgy_p11 *out, const char **err) {
    const char *dummy;
    if (!err) err = &dummy;
    memset(out, 0, sizeof *out);
    void *h = dlopen(path, RTLD_NOW | RTLD_LOCAL);
    if (!h) { *err = dlerror(); return 1; }
    out->handle = h;
    Dl_info info;
    void *entry = dlsym(h, "C_Initialize");
    if (!entry || !dladdr(entry, &info) || !info.dli_fbase) { *err = "driver is missing C_Initialize"; dlclose(h); return 2; }
    // dladdr reports the resolved path, which is what the driver will be told too.
    bridgy_set_driver_path(info.dli_fname);
    const struct mach_header_64 *header = info.dli_fbase;
    if (header->magic != MH_MAGIC_64) { *err = "driver is not a 64-bit Mach-O image"; dlclose(h); return 3; }
    if (rebind(header, "_SCardTransmit", bridgy_SCardTransmit) == 0) { *err = "could not patch SCardTransmit in driver"; dlclose(h); return 4; }
    if (rebind(header, "_dladdr", bridgy_dladdr) == 0) { *err = "could not patch dladdr in driver"; dlclose(h); return 4; }
#define RESOLVE(name)                                                     \
    out->name = dlsym(h, #name);                                          \
    if (!out->name) { *err = "driver is missing " #name; dlclose(h); return 2; }
    RESOLVE(C_Initialize) RESOLVE(C_Finalize) RESOLVE(C_GetSlotList) RESOLVE(C_GetTokenInfo)
    RESOLVE(C_OpenSession) RESOLVE(C_CloseSession) RESOLVE(C_Login) RESOLVE(C_Logout)
    RESOLVE(C_FindObjectsInit) RESOLVE(C_FindObjects) RESOLVE(C_FindObjectsFinal)
    RESOLVE(C_GetAttributeValue) RESOLVE(C_SignInit) RESOLVE(C_Sign)
#undef RESOLVE
    return 0;
}
