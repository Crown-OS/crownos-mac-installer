#ifndef CROWNOS_INSTALL_FFI_SHIM_H
#define CROWNOS_INSTALL_FFI_SHIM_H

#include <stdbool.h>
#include <stddef.h>

/// Whether this build contains the CrownOS catalog verifier and its key.
bool crownos_install_ffi_is_linked(void);

/// Verifies the catalog with the key of this build and selects the entry.
/// 0 = success, 1 = invalid input, 2 = refused, 3 = buffer too short,
/// 4 = this build has no verifier.
int crownos_install_ffi_select(const char *catalog_json, const char *signature_hex,
                               const char *host, const char *architecture,
                               const char *model, char *output, size_t capacity);

#endif
