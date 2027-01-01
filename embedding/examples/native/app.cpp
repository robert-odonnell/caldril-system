#include "catalog.h"
#include <iostream>
using namespace std::chrono_literals;

struct Catalog {
    int price(std::string_view sku) const { return sku == "SKU-42" ? 21 : 0; }
};

int main() {
    Catalog catalog;
    constexpr auto source = R"ts(
        import { catalog } from "./host.ts";
        export function main(): number { return catalog.price("SKU-42") * 2; }
    )ts";
    const auto program = caldril::host{}
        .expose(caldril_bind_catalog(catalog))
        .grant("catalog:read")
        .limit_steps(500'000)
        .limit_memory(32u * 1024 * 1024)
        .timeout(1s)
        .prepare(source);
    const auto result = caldril_run(program.get());
    if (result.status != CALDRIL_OK) {
        std::cerr << result.message << '\n';
        return 1;
    }
    std::cout << "C++ total = " << result.value << " (" << result.steps << " units)\n";
    return result.value == 42 ? 0 : 2;
}
