#include <stdint.h>
int VaultStart(const char *resources, const char *storage, const char *device, int preferredPort);
char *VaultRequest(const char *input, const char *lanInterfaces);
typedef void (*VaultProgress)(void *context, int64_t done, int64_t total);
int VaultImport(const char *path, const char *game, const char *name, const char *mimeType,
                int64_t date, VaultProgress callback, void *context);
