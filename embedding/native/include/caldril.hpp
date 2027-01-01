#pragma once
#include "caldril.h"
#include <chrono>
#include <memory>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace caldril {

class reader {
    caldril_reader input_;
    template<class T> T read() {
        T result;
        if (!caldril_read_scalar(&input_, &result, sizeof(T))) throw std::invalid_argument("Truncated request");
        return result;
    }

public:
    reader(const uint8_t* bytes, size_t size) : input_{bytes, size} {}
    int32_t i32() { return read<int32_t>(); }
    int64_t i64() { return read<int64_t>(); }
    float f32() { return read<float>(); }
    double f64() { return read<double>(); }
    std::string_view string() {
        caldril_string value;
        if (!caldril_read_string(&input_, &value)) throw std::invalid_argument("Truncated string");
        return {value.data, value.size};
    }
    std::vector<uint8_t> bytes() {
        caldril_bytes value;
        if (!caldril_read_bytes(&input_, &value)) throw std::invalid_argument("Truncated bytes");
        return {value.data, value.data + value.size};
    }
    void finish() const {
        if (input_.remaining) throw std::invalid_argument("Unexpected request data");
    }
};

inline void reply_string(caldril_request* r, std::string_view value) {
    caldril_reply_string(r, value.data(), value.size());
}
inline void reply_bytes(caldril_request* r, const std::vector<uint8_t>& value) {
    caldril_reply_bytes(r, value.data(), value.size());
}
inline void reply_i32(caldril_request* r, int32_t value) { caldril_reply_i32(r, value); }
inline void reply_i64(caldril_request* r, int64_t value) { caldril_reply_i64(r, value); }
inline void reply_f32(caldril_request* r, float value) { caldril_reply_f32(r, value); }
inline void reply_f64(caldril_request* r, double value) { caldril_reply_f64(r, value); }

using program = std::unique_ptr<caldril_program, decltype(&caldril_program_free)>;
using execution = std::unique_ptr<caldril_execution, decltype(&caldril_execution_free)>;

class host {
    caldril_options options_ = caldril_defaults();

    static uint32_t milliseconds(std::chrono::milliseconds duration) {
        if (duration.count() <= 0 || duration.count() > INT32_MAX)
            throw std::invalid_argument("Expected a positive millisecond duration within int32");
        return static_cast<uint32_t>(duration.count());
    }

public:
    host& expose(caldril_service service) {
        if (!caldril_expose(&options_, service)) throw std::invalid_argument("Invalid or duplicate service");
        return *this;
    }
    host& grant(const char* permission) {
        if (!caldril_grant(&options_, permission)) throw std::invalid_argument("Unknown grant");
        return *this;
    }
    host& level(int value) {
        if (value < 2 || value > 4) throw std::invalid_argument("Choose Caldril level 2, 3 or 4");
        options_.compiler.level = value;
        return *this;
    }
    host& limit_steps(uint64_t value) { options_.steps = value; return *this; }
    host& limit_memory(uint32_t bytes) {
        if (!bytes) throw std::invalid_argument("Empty guest heap");
        options_.heap_bytes = bytes;
        return *this;
    }
    host& timeout(std::chrono::milliseconds duration) {
        options_.timeout_ms = milliseconds(duration);
        return *this;
    }
    host& compile_timeout(std::chrono::milliseconds duration) {
        options_.compiler.timeout_ms = milliseconds(duration);
        return *this;
    }
    host& limit_compiler_allocations(int64_t bytes) {
        if (bytes <= 0) throw std::invalid_argument("Empty compiler budget");
        options_.compiler.max_allocated_bytes = bytes;
        return *this;
    }
    host& cancellation(caldril_cancellation* handle) { options_.compiler.cancellation = handle; return *this; }
    host& script(bool enabled = true) { options_.compiler.script = enabled ? 1 : 0; return *this; }
    caldril_result execute(std::string_view source) const {
        return caldril_execute_n(source.data(), source.size(), &options_);
    }
    program prepare(std::string_view source) const {
        caldril_program* handle = nullptr;
        const auto result = caldril_prepare(source.data(), source.size(), &options_, &handle);
        if (result.status != CALDRIL_OK) throw std::runtime_error(result.message);
        return {handle, caldril_program_free};
    }
};
} // namespace caldril
