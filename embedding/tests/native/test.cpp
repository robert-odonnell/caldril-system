#include "catalog.h"
#include <iostream>
#include <thread>

using namespace std::chrono_literals;

namespace {
constexpr auto source = "import {catalog} from './host.ts'; export function main():number {return catalog.price('x')*2;}";
struct Catalog {
    int32_t price(std::string_view) { throw std::runtime_error("service failed"); }
};

void async_price(void* context, caldril_request* request, uint32_t, const uint8_t*, size_t) {
    auto& worker = *static_cast<std::thread*>(context);
    worker = std::thread([request] {
        std::this_thread::sleep_for(8ms);
        caldril_reply_i32(request, 21);
    });
}
}

int main() {
    std::thread worker;
    auto host = caldril::host{}.expose(caldril_service_catalog(&worker, async_price, nullptr)).grant("catalog:read");
    auto program = host.prepare(source);
    for (int i = 0; i < 3; ++i) {
        const auto r = caldril_run(program.get());
        if (worker.joinable()) worker.join();
        if (r.status != CALDRIL_OK || r.value != 42) return 1;
    }
    Catalog catalog;
    const auto trapped = caldril::host{}.expose(caldril_bind_catalog(catalog)).grant("catalog:read").execute(source);
    if (trapped.status != CALDRIL_TRAP) return 2;
    try {
        host.grant("catalog:write");
        return 3;
    } catch (const std::invalid_argument&) {}
    std::cout << "PASS asynchronous completion, prepared reuse, host exception and grant rejection\n";
}
