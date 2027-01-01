#ifndef CALDRIL_EMBED_H
#define CALDRIL_EMBED_H
#include "caldril_compiler.h"

#ifdef __cplusplus
extern "C" {
#endif

/* Source and diagnostics are UTF-8. The caller owns the result, including its message. */
typedef enum caldril_status {
    CALDRIL_OK = 0, CALDRIL_CONFIG, CALDRIL_COMPILE, CALDRIL_LOAD, CALDRIL_TRAP,
    CALDRIL_STEPS, CALDRIL_TIMEOUT, CALDRIL_STALLED, CALDRIL_RESULT, CALDRIL_INTERNAL,
    CALDRIL_CANCELLED
} caldril_status;

typedef enum caldril_value_kind {
    CALDRIL_VOID = 0, CALDRIL_NUMBER, CALDRIL_BOOLEAN
} caldril_value_kind;

typedef struct caldril_result {
    caldril_status status;
    caldril_compile_status compilation;
    caldril_value_kind kind;
    double value; /* A boolean is 0 or 1. */
    uint64_t steps;
    uint64_t peak_heap;
    char message[1536];
} caldril_result;

typedef struct caldril_request caldril_request;
typedef struct caldril_program caldril_program;
typedef struct caldril_execution caldril_execution;

/* Typed callbacks borrow these views until they complete the request.
 * Text is UTF-8 with a byte count. It can contain embedded NULs. */
typedef struct caldril_string { const char* data; size_t size; } caldril_string;
typedef struct caldril_bytes { const uint8_t* data; size_t size; } caldril_bytes;
typedef struct caldril_reader { const uint8_t* cursor; size_t remaining; } caldril_reader;

/* Helpers shared by the generated C and C++ bindings. */
int caldril_read_scalar(caldril_reader* input, void* result, size_t bytes);
int caldril_read_string(caldril_reader* input, caldril_string* result);
int caldril_read_bytes(caldril_reader* input, caldril_bytes* result);

#define CALDRIL_UNHANDLED INT32_MAX
#define CALDRIL_SERVICE_COUNT 240u /* Host-defined service kinds 16 through 255. */

/* Dispatch must return promptly. Complete the request once, during the callback
 * or later from any thread. The bytes remain valid only until completion. A cancel
 * callback signals that nobody is waiting. It can race a reply and does not take
 * ownership of the request. Do not throw across the C ABI. */
typedef void (*caldril_dispatch)(void* context, caldril_request* request, uint32_t op,
                                 const uint8_t* bytes, size_t size);
typedef void (*caldril_on_cancel)(void* context, caldril_request* request);

typedef struct caldril_operation {
    uint32_t op, any_right;
    int waits;
} caldril_operation;

/* Generated from a service contract by caldril-servicegen --embedding.
 * Keep the callback context and descriptors valid through the last call.
 * A cancellation handle, when supplied, must also outlive all executions. */
typedef struct caldril_service {
    const char* name;
    uint32_t kind, contract, version;
    const char* client;
    const caldril_operation* operations;
    uint32_t count;
    void* context;
    caldril_dispatch dispatch;
    caldril_on_cancel cancel;
} caldril_service;

/* Completion consumes the request, even for a response discarded after a
 * timeout. A return of 1 means the VM accepted it, 0 means it was discarded. */
int caldril_reply(caldril_request* request, const uint8_t* bytes, size_t size);
int caldril_reply_i32(caldril_request* request, int32_t value);
int caldril_reply_i64(caldril_request* request, int64_t value);
int caldril_reply_f32(caldril_request* request, float value);
int caldril_reply_f64(caldril_request* request, double value);
int caldril_reply_string(caldril_request* request, const char* data, size_t size);
int caldril_reply_bytes(caldril_request* request, const uint8_t* data, size_t size);
int caldril_fail(caldril_request* request, int32_t code);
int caldril_request_ended(const caldril_request* request);

typedef struct caldril_options {
    uint64_t steps;
    uint32_t heap_bytes, timeout_ms;
    caldril_compile_options compiler;
    /* Set these fields via caldril_expose and caldril_grant. */
    uint32_t count;
    int invalid;
    caldril_service services[CALDRIL_SERVICE_COUNT];
    uint32_t rights[CALDRIL_SERVICE_COUNT];
} caldril_options;

caldril_options caldril_defaults(void);
int caldril_expose(caldril_options* host, caldril_service service);
int caldril_grant(caldril_options* host, const char* permission);
caldril_result caldril_execute(const char* source, const caldril_options* host);
caldril_result caldril_execute_n(const char* source, size_t bytes, const caldril_options* host);

/* Prepare once with fixed services and permissions. Each run starts a fresh VM.
 * Dispose the program after the last run. NULL options use the default policy. */
caldril_result caldril_prepare(const char* source, size_t bytes, const caldril_options* host,
                                caldril_program** program);
caldril_result caldril_run(const caldril_program* program);
void caldril_program_free(caldril_program* program);

/* To integrate with a host event loop, start a run and advance it on one thread
 * at a time. Schedule another slice when runnable. While waiting, step again on
 * service completion, cancellation or after wait_ms. Step once more to observe a
 * deadline. Freeing the execution cancels its outstanding requests. */
typedef enum caldril_state {
    CALDRIL_FINISHED = 0, CALDRIL_RUNNABLE, CALDRIL_WAITING
} caldril_state;

caldril_result caldril_start(const caldril_program* program, caldril_execution** execution);
caldril_state caldril_step(caldril_execution* execution, uint32_t* wait_ms, caldril_result* result);
void caldril_execution_free(caldril_execution* execution);

#ifdef __cplusplus
}
#endif
#endif
