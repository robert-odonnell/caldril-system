#include "catalog.h"
#include <stdio.h>
#include <string.h>

static void price(void* context, caldril_request* request, caldril_string sku) {
    (void)context;
    const int matches = sku.size == 6 && memcmp(sku.data, "SKU-42", 6) == 0;
    caldril_reply_i32(request, matches ? 21 : 0);
}

int main(void) {
    const char* source =
        "import { catalog } from './host.ts';\n"
        "export function main(): number { return catalog.price('SKU-42') * 2; }";
    caldril_catalog_handlers catalog = { .on_price = price };
    caldril_options host = caldril_defaults();
    if (!caldril_expose(&host, caldril_bind_catalog(&catalog)) ||
        !caldril_grant(&host, "catalog:read")) return 2;
    const caldril_result result = caldril_execute(source, &host);
    if (result.status != CALDRIL_OK) {
        fprintf(stderr, "%s\n", result.message);
        return 1;
    }
    printf("C total = %.0f (%llu units)\n", result.value, (unsigned long long)result.steps);
    return result.value == 42 ? 0 : 3;
}
