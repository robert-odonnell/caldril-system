#include "caldril.h"
#include <caldril/caldril_host.h>
#include <caldril/caldril_native.h>
#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

using Clock = std::chrono::steady_clock;
using Milliseconds = std::chrono::milliseconds;

struct caldril_program {
    rill_program* program = nullptr;
    caldril_options options{};
    ~caldril_program() { if (program) rill_program_release(program); }
};

// A reply may arrive between the last step and the wait, or after the caller
// has freed the execution. Keep the signal alive until the last callback returns.
struct ReplySignal {
    std::mutex gate;
    std::condition_variable changed;
    bool ready = false;

    void notify() {
        std::lock_guard<std::mutex> lock(gate);
        ready = true;
        changed.notify_one();
    }
    void wait(uint32_t ms) {
        std::unique_lock<std::mutex> lock(gate);
        changed.wait_for(lock, Milliseconds(ms), [this] { return ready; });
        ready = false;
    }
};

struct caldril_execution {
    rill_machine* machine = nullptr;
    std::shared_ptr<ReplySignal> signal = std::make_shared<ReplySignal>();
    caldril_cancellation* cancellation = nullptr;
    Clock::time_point deadline;
    bool script = false;
    bool finished = false;
    ~caldril_execution() { if (machine) rill_machine_destroy(machine); }
};

struct Registration;
struct caldril_request {
    Registration* owner;
    rill_request* raw;
};

struct Registration {
    caldril_service service;
    std::shared_ptr<ReplySignal> signal;
    std::mutex gate;
    std::unordered_map<rill_request*, std::shared_ptr<caldril_request>> live;

    std::shared_ptr<caldril_request> find(rill_request* request, bool remove) {
        std::lock_guard<std::mutex> lock(gate);
        const auto it = live.find(request);
        if (it == live.end()) return {};
        auto ref = it->second;
        if (remove) live.erase(it);
        return ref;
    }
};

namespace {
caldril_result error(caldril_status status, const char* message) {
    caldril_result result{};
    result.status = status;
    std::snprintf(result.message, sizeof(result.message), "%s", message);
    return result;
}

bool valid(const caldril_service& service) {
    return service.name && *service.name && service.client && *service.client && service.dispatch &&
           service.kind >= RILL_SERVICE_FIRST_HOST_DEFINED && service.kind <= 255 &&
           service.contract && service.version && service.operations && service.count;
}

uint32_t domain(const caldril_service& service) {
    uint32_t mask = 0;
    for (uint32_t i = 0; i < service.count; ++i) mask |= service.operations[i].any_right;
    return mask;
}

// The VM owns the registered state through its final request. Copy the signal
// before completing, since rill_request_complete can release that last reference.
int complete(caldril_request* request, int32_t code, const uint8_t* bytes, size_t size) noexcept {
    if (!request) return 0;
    try {
        auto& owner = *request->owner;
        const auto ref = owner.find(request->raw, true);
        if (!ref) return 0;
        const auto signal = owner.signal;
        const auto status = rill_request_complete(ref->raw,
            code ? RILL_COMPLETE_ERROR : RILL_COMPLETE_RESPONSE, code, bytes, size);
        signal->notify();
        return status == RILL_OK;
    } catch (...) { return 0; }
}

void dispatch(void* data, rill_request* raw, const rill_request_info* info) noexcept {
    auto& owner = *static_cast<Registration*>(data);
    std::shared_ptr<caldril_request> request;
    try {
        request = std::make_shared<caldril_request>(caldril_request{&owner, raw});
        std::lock_guard<std::mutex> lock(owner.gate);
        owner.live.emplace(raw, request);
    } catch (...) {
        (void)rill_request_complete(raw, RILL_COMPLETE_DROP, 0, nullptr, 0);
        return;
    }
    try {
        owner.service.dispatch(owner.service.context, request.get(), info->op, info->bytes, info->len);
    } catch (...) {
        caldril_fail(request.get(), CALDRIL_UNHANDLED);
    }
}

void cancel(void* data, rill_request* raw) noexcept {
    try {
        auto& owner = *static_cast<Registration*>(data);
        if (const auto request = owner.find(raw, false))
            owner.service.cancel(owner.service.context, request.get());
    } catch (...) { /* The guest already stopped waiting. */ }
}

rill_status bind_service(caldril_execution& run, const caldril_service& service, uint32_t rights) {
    std::vector<rill_service_operation> operations;
    std::vector<uint32_t> waiting;
    for (uint32_t i = 0; i < service.count; ++i) {
        const auto op = service.operations[i];
        operations.push_back({op.op, op.any_right});
        if (op.waits) waiting.push_back(op.op);
    }
    const rill_service_contract contract = {sizeof(rill_service_contract), service.contract, service.version,
        domain(service) | RILL_RIGHT_DELEGATE, service.count, operations.data(),
        static_cast<uint32_t>(waiting.size()), waiting.data()};
    auto state = std::make_unique<Registration>();
    state->service = service;
    state->signal = run.signal;
    rill_service_vtable table{};
    table.struct_size = sizeof(table);
    table.on_request = dispatch;
    if (service.cancel) table.on_cancel = cancel;
    table.release = [](void* data) { delete static_cast<Registration*>(data); };
    const auto status = rill_service_register_contract(run.machine, static_cast<uint8_t>(service.kind),
                                                       &contract, &table, state.get());
    if (status != RILL_OK) return status;
    state.release(); // The VM now owns the registration, including after a timeout.
    if (!rights) return RILL_OK;
    return rill_grant_root(run.machine, static_cast<rill_service_kind>(service.kind), rights);
}

caldril_result compile_error(caldril_compile_status code, const uint8_t* data, size_t length) {
    const char* message = "Compiler refused the input.";
    switch (code) {
        case CALDRIL_COMPILE_TIMEOUT: message = "Compilation deadline expired."; break;
        case CALDRIL_COMPILE_CANCELLED: message = "Compilation cancelled."; break;
        case CALDRIL_COMPILE_LIMIT: message = "Compilation budget exhausted."; break;
        case CALDRIL_COMPILER_BUSY: message = "Compiler queue is full."; break;
        case CALDRIL_COMPILER_ERROR: message = "Native compiler failure."; break;
        default: break;
    }
    auto result = error(code == CALDRIL_COMPILE_CANCELLED ? CALDRIL_CANCELLED : CALDRIL_COMPILE, message);
    result.compilation = code;
    if (data && length) {
        auto copy = std::min(length, sizeof(result.message) - 1);
        while (copy && copy < length && (data[copy] & 0xc0u) == 0x80u) --copy;
        std::memcpy(result.message, data, copy);
        result.message[copy] = 0;
    }
    return result;
}

caldril_result outcome(rill_machine* vm, bool script) {
    rill_exit_record ended{};
    ended.struct_size = sizeof(ended);
    if (rill_machine_exit(vm, &ended) != RILL_OK) return error(CALDRIL_INTERNAL, "No VM exit record.");
    if (ended.status != RILL_EXIT_RETURNED) {
        auto result = error(CALDRIL_TRAP, "The guest trapped.");
        size_t used = 0;
        (void)rill_exit_trap_name(vm, result.message, sizeof(result.message), &used);
        return result;
    }
    if (script) return {};
    rill_exit_result value{};
    value.struct_size = sizeof(value);
    if (rill_machine_result(vm, &value) != RILL_OK) return error(CALDRIL_RESULT, "Cannot read main's result.");
    if (value.kind == RILL_RESULT_NONE) return {};
    caldril_result result{};
    if (value.kind == RILL_RESULT_SCALAR && value.value_kind == RILL_TYPE_F64) {
        result.kind = CALDRIL_NUMBER;
        std::memcpy(&result.value, &value.value, sizeof(result.value));
    } else if (value.kind == RILL_RESULT_SCALAR && value.value_kind == RILL_TYPE_BOOL) {
        result.kind = CALDRIL_BOOLEAN;
        uint64_t cell = 0;
        std::memcpy(&cell, &value.value, sizeof(cell));
        result.value = (cell & 1u) ? 1.0 : 0.0;
    } else return error(CALDRIL_RESULT, "Return a number, a boolean or void from main.");
    return result;
}
} // namespace

extern "C" {
// Both target architectures use the wire's little-endian order. A field
// following a variable-width string may be unaligned.
int caldril_read_scalar(caldril_reader* input, void* result, size_t bytes) {
    if (!input || !input->cursor || !result || input->remaining < bytes) return 0;
    std::memcpy(result, input->cursor, bytes);
    input->cursor += bytes;
    input->remaining -= bytes;
    return 1;
}
int caldril_read_bytes(caldril_reader* input, caldril_bytes* result) {
    uint32_t n;
    if (!result || !caldril_read_scalar(input, &n, sizeof(n)) || input->remaining < n) return 0;
    *result = {input->cursor, n};
    input->cursor += n;
    input->remaining -= n;
    return 1;
}
int caldril_read_string(caldril_reader* input, caldril_string* result) {
    caldril_bytes value;
    if (!result || !caldril_read_bytes(input, &value)) return 0;
    *result = {reinterpret_cast<const char*>(value.data), value.size};
    return 1;
}
int caldril_reply(caldril_request* request, const uint8_t* data, size_t size) {
    if (!data && size) return caldril_fail(request, CALDRIL_UNHANDLED);
    return complete(request, 0, data, size);
}
int caldril_reply_i32(caldril_request* request, int32_t value) {
    return caldril_reply(request, reinterpret_cast<const uint8_t*>(&value), sizeof(value));
}
int caldril_reply_i64(caldril_request* request, int64_t value) {
    return caldril_reply(request, reinterpret_cast<const uint8_t*>(&value), sizeof(value));
}
int caldril_reply_f32(caldril_request* request, float value) {
    return caldril_reply(request, reinterpret_cast<const uint8_t*>(&value), sizeof(value));
}
int caldril_reply_f64(caldril_request* request, double value) {
    return caldril_reply(request, reinterpret_cast<const uint8_t*>(&value), sizeof(value));
}
int caldril_reply_bytes(caldril_request* request, const uint8_t* data, size_t size) {
    if (size > UINT32_MAX || (!data && size)) return caldril_fail(request, CALDRIL_UNHANDLED);
    try {
        const auto length = static_cast<uint32_t>(size);
        std::vector<uint8_t> output(size + 4);
        std::memcpy(output.data(), &length, 4);
        if (size) std::memcpy(output.data() + 4, data, size);
        return caldril_reply(request, output.data(), output.size());
    } catch (...) { return caldril_fail(request, CALDRIL_UNHANDLED); }
}
int caldril_reply_string(caldril_request* request, const char* data, size_t size) {
    return caldril_reply_bytes(request, reinterpret_cast<const uint8_t*>(data), size);
}
int caldril_fail(caldril_request* request, int32_t code) {
    return complete(request, code > 0 ? code : CALDRIL_UNHANDLED, nullptr, 0);
}
int caldril_request_ended(const caldril_request* request) {
    return !request || rill_request_is_ended(request->raw);
}

caldril_options caldril_defaults(void) {
    caldril_options host{};
    host.steps = 500000;
    host.heap_bytes = 32u * 1024 * 1024;
    host.timeout_ms = 1000;
    host.compiler = {sizeof(caldril_compile_options), 4, 0, 30000, 1024LL * 1024 * 1024, nullptr};
    return host;
}

int caldril_expose(caldril_options* host, caldril_service service) {
    if (!host) return 0;
    if (host->count < CALDRIL_SERVICE_COUNT && valid(service) && !host->invalid) {
        for (uint32_t i = 0; i < host->count; ++i) {
            const auto& existing = host->services[i];
            if (service.kind == existing.kind || service.contract == existing.contract ||
                std::strcmp(service.name, existing.name) == 0) {
                host->invalid = 1;
                return 0;
            }
        }
        host->services[host->count++] = service;
        return 1;
    }
    host->invalid = 1;
    return 0;
}

int caldril_grant(caldril_options* host, const char* permission) {
    if (!host) return 0;
    if (permission && host->count <= CALDRIL_SERVICE_COUNT && !host->invalid) {
        for (uint32_t i = 0; i < host->count; ++i) {
            const auto& service = host->services[i];
            const auto n = std::strlen(service.name);
            if (std::strncmp(permission, service.name, n) != 0 || permission[n] != ':') continue;
            const char* name = permission + n + 1;
            const uint32_t right = std::strcmp(name, "read") == 0 ? RILL_RIGHT_READ :
                                   std::strcmp(name, "write") == 0 ? RILL_RIGHT_WRITE :
                                   std::strcmp(name, "invoke") == 0 ? RILL_RIGHT_INVOKE : 0;
            if (!(domain(service) & right)) break;
            host->rights[i] |= right;
            return 1;
        }
    }
    host->invalid = 1;
    return 0;
}

caldril_result caldril_prepare(const char* source, size_t size, const caldril_options* options,
                               caldril_program** output) {
    if (!output) return error(CALDRIL_CONFIG, "Missing program output.");
    *output = nullptr;
    try {
        auto prepared = std::make_unique<caldril_program>();
        auto& host = prepared->options;
        host = options ? *options : caldril_defaults();
        if (!source || !size || host.invalid || host.count > CALDRIL_SERVICE_COUNT ||
            !host.heap_bytes || !host.timeout_ms || host.compiler.level < 2 || host.compiler.level > 4 ||
            host.compiler.struct_size != sizeof(caldril_compile_options) || !host.compiler.timeout_ms ||
            host.compiler.timeout_ms > INT32_MAX || host.compiler.max_allocated_bytes <= 0 ||
            (host.compiler.script != 0 && host.compiler.script != 1))
            return error(CALDRIL_CONFIG, "Invalid source, grant or option.");
        if (caldril_compiler_abi() != CALDRIL_COMPILER_ABI || rill_abi_version() != RILL_ABI_VERSION)
            return error(CALDRIL_CONFIG, "Incompatible Caldril compiler or VM.");
        std::string client;
        for (uint32_t i = 0; i < host.count; ++i) {
            const auto& service = host.services[i];
            if (!valid(service) || (host.rights[i] & ~domain(service)) != 0)
                return error(CALDRIL_CONFIG, "Invalid service or grant.");
            client += service.client;
            client += '\n';
        }
        uint8_t* bytes = nullptr;
        size_t length = 0;
        const auto status = caldril_compile_utf8(reinterpret_cast<const uint8_t*>(source), size,
            reinterpret_cast<const uint8_t*>(client.data()), client.size(), &host.compiler, &bytes, &length);
        std::unique_ptr<uint8_t, decltype(&caldril_compiler_free)> buffer(bytes, caldril_compiler_free);
        if (status != CALDRIL_COMPILED) return compile_error(status, bytes, length);
        if (rill_program_create(nullptr, &prepared->program) != RILL_OK)
            return error(CALDRIL_INTERNAL, "Could not create a program.");
        if (rill_program_load_module(prepared->program, bytes, length) != RILL_OK ||
            rill_program_prepare(prepared->program, host.compiler.script ? nullptr : "guest.ts.main") != RILL_OK) {
            auto result = error(CALDRIL_LOAD, "Could not load the entry.");
            size_t used = 0;
            (void)rill_program_diagnostic(prepared->program, result.message, sizeof(result.message), &used);
            return result;
        }
        *output = prepared.release();
        return {};
    } catch (...) { return error(CALDRIL_INTERNAL, "Failed to prepare the program."); }
}

void caldril_program_free(caldril_program* program) { delete program; }

caldril_result caldril_start(const caldril_program* program, caldril_execution** output) {
    if (!output) return error(CALDRIL_CONFIG, "Missing execution output.");
    *output = nullptr;
    if (!program) return error(CALDRIL_CONFIG, "Missing program.");
    try {
        const auto& host = program->options;
        auto run = std::make_unique<caldril_execution>();
        run->cancellation = host.compiler.cancellation;
        if (run->cancellation && caldril_cancel_requested(run->cancellation))
            return error(CALDRIL_CANCELLED, "Run cancelled.");
        run->script = host.compiler.script != 0;
        if (rill_machine_create_from_program(program->program, nullptr, &run->machine) != RILL_OK)
            return error(CALDRIL_INTERNAL, "Could not create a machine.");
        rill_budget budget{};
        budget.struct_size = sizeof(budget);
        budget.isolates = 0;
        budget.fibers = 64;
        budget.queue_capacity = 256;
        budget.inflight_requests = 16;
        budget.max_heap_bytes = host.heap_bytes;
        budget.max_single_allocation_bytes = std::min(host.heap_bytes, 64u * 1024 * 1024);
        if (rill_machine_set_budget(run->machine, &budget) != RILL_OK)
            return error(CALDRIL_CONFIG, "Invalid guest budget.");
        for (uint32_t i = 0; i < host.count; ++i) {
            if (bind_service(*run, host.services[i], host.rights[i]) != RILL_OK)
                return error(CALDRIL_CONFIG, "Cannot register a service or grant.");
        }
        if (rill_machine_begin_with_step_limit(run->machine, host.steps) != RILL_OK)
            return error(CALDRIL_LOAD, "Cannot start the program.");
        run->deadline = Clock::now() + Milliseconds(host.timeout_ms);
        *output = run.release();
        return {};
    } catch (...) { return error(CALDRIL_INTERNAL, "Failed to start the program."); }
}

caldril_state caldril_step(caldril_execution* run, uint32_t* wait_ms, caldril_result* result) {
    if (wait_ms) *wait_ms = 0;
    if (!result) return CALDRIL_FINISHED;
    if (!run || run->finished) {
        *result = error(CALDRIL_CONFIG, "Expected a live execution.");
        return CALDRIL_FINISHED;
    }
    try {
        const auto finish = [&](caldril_result outcome_value) {
            run->finished = true;
            *result = outcome_value;
            rill_accounting usage{};
            usage.struct_size = sizeof(usage);
            if (rill_machine_accounting(run->machine, &usage) == RILL_OK) {
                result->steps = usage.steps;
                result->peak_heap = usage.peak_heap_bytes;
            }
            return CALDRIL_FINISHED;
        };
        if (run->cancellation && caldril_cancel_requested(run->cancellation))
            return finish(error(CALDRIL_CANCELLED, "Run cancelled."));
        if (Clock::now() >= run->deadline)
            return finish(error(CALDRIL_TIMEOUT, "Execution deadline expired."));
        rill_drive_result drive{};
        drive.struct_size = sizeof(drive);
        if (rill_machine_step(run->machine, 4096, &drive) != RILL_OK)
            return finish(error(CALDRIL_INTERNAL, "VM step failed."));
        switch (drive.state) {
            case RILL_DRIVE_EXITED:
                return finish(outcome(run->machine, run->script));
            case RILL_DRIVE_EXHAUSTED:
                return finish(error(CALDRIL_STEPS, "Step limit reached."));
            case RILL_DRIVE_RUNNABLE:
                return CALDRIL_RUNNABLE;
            case RILL_DRIVE_IDLE:
                if (drive.deadline_ms < 0) return finish(error(CALDRIL_STALLED, "No remaining wake-up source."));
                [[fallthrough]];
            case RILL_DRIVE_BLOCKED: {
                auto left = std::chrono::ceil<Milliseconds>(run->deadline - Clock::now()).count();
                if (left <= 0) return finish(error(CALDRIL_TIMEOUT, "Execution deadline expired."));
                if (drive.state == RILL_DRIVE_IDLE)
                    left = std::min<int64_t>(left, std::max<int64_t>(drive.deadline_ms, 1));
                if (run->cancellation) left = std::min<int64_t>(left, 10);
                if (wait_ms) *wait_ms = static_cast<uint32_t>(left);
                return CALDRIL_WAITING;
            }
            default: return finish(error(CALDRIL_INTERNAL, "Unknown drive state."));
        }
    } catch (...) {
        run->finished = true;
        *result = error(CALDRIL_INTERNAL, "Could not drive the machine.");
        return CALDRIL_FINISHED;
    }
}

void caldril_execution_free(caldril_execution* run) { delete run; }

caldril_result caldril_run(const caldril_program* program) {
    caldril_execution* raw = nullptr;
    auto result = caldril_start(program, &raw);
    if (!raw) return result;
    std::unique_ptr<caldril_execution> run(raw);
    try {
        for (;;) {
            uint32_t delay = 0;
            switch (caldril_step(run.get(), &delay, &result)) {
                case CALDRIL_RUNNABLE: break;
                case CALDRIL_WAITING: run->signal->wait(delay); break;
                case CALDRIL_FINISHED: return result;
            }
        }
    } catch (...) { return error(CALDRIL_INTERNAL, "Could not wait for a service."); }
}

caldril_result caldril_execute(const char* source, const caldril_options* host) {
    return caldril_execute_n(source, source ? std::strlen(source) : 0, host);
}

caldril_result caldril_execute_n(const char* source, size_t bytes, const caldril_options* host) {
    caldril_program* program = nullptr;
    auto result = caldril_prepare(source, bytes, host, &program);
    if (program) {
        result = caldril_run(program);
        caldril_program_free(program);
    }
    return result;
}
} // extern "C"
