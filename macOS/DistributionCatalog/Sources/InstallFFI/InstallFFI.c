#include "InstallFFI.h"

#ifdef CROWNOS_CATALOG_PUBLIC_KEY

#define STRINGIFY_VALUE(value) #value
#define STRINGIFY(macro) STRINGIFY_VALUE(macro)

/* crownos-install-common: crates/install-ffi/include/crownos_install.h */
int crownos_catalog_select(const char *catalog_json, const char *signature_hex,
                           const char *public_key_hex, const char *host,
                           const char *architecture, const char *model,
                           char *output, size_t capacity);

bool crownos_install_ffi_is_linked(void) { return true; }

int crownos_install_ffi_select(const char *catalog_json, const char *signature_hex,
                               const char *host, const char *architecture,
                               const char *model, char *output, size_t capacity) {
  return crownos_catalog_select(catalog_json, signature_hex,
                                STRINGIFY(CROWNOS_CATALOG_PUBLIC_KEY), host,
                                architecture, model, output, capacity);
}

#else

bool crownos_install_ffi_is_linked(void) { return false; }

int crownos_install_ffi_select(const char *catalog_json, const char *signature_hex,
                               const char *host, const char *architecture,
                               const char *model, char *output, size_t capacity) {
  (void)catalog_json;
  (void)signature_hex;
  (void)host;
  (void)architecture;
  (void)model;
  (void)output;
  (void)capacity;
  return 4;
}

#endif
