#include "catalog.h"
#include <stdio.h>
#include <string.h>

#define CHECK(condition) do { if (!(condition)) { \
    fprintf(stderr, "failed at line %d: %s\n", __LINE__, #condition); return 1; } ++passed; } while (0)

static void price(void* state, caldril_request* request, uint32_t op, const uint8_t* bytes, size_t size) {
    (*(int*)state)++;
    if (op == CALDRIL_CATALOG_PRICE && size == 10 && !memcmp(bytes + 4, "SKU-42", 6))
        caldril_reply_i32(request, 21);
    else
        caldril_fail(request, 1);
}

typedef struct pending_call {
    caldril_request* request;
    int cancelled;
} pending_call;

static void hold(void* state, caldril_request* request, uint32_t op, const uint8_t* bytes, size_t size) {
    (void)bytes;
    (void)op;
    (void)size;
    ((pending_call*)state)->request = request;
}

static void cancel(void* state, caldril_request* request) {
    pending_call* call = (pending_call*)state;
    if (call->request == request) call->cancelled++;
}

int main(void) {
    const char* source = "import {catalog} from './host.ts'; export function main():number{return catalog.price('SKU-42')*2;}";
    int passed = 0, calls = 0;
    caldril_options host = caldril_defaults();
    CHECK(caldril_compiler_warm() == CALDRIL_COMPILED);
    CHECK(caldril_expose(&host, caldril_service_catalog(&calls, price, NULL)));
    caldril_result result = caldril_execute(source, &host);
    CHECK(result.status == CALDRIL_TRAP && strstr(result.message, "GrantMissing") && calls == 0);
    CHECK(caldril_grant(&host, "catalog:read"));
    result = caldril_execute(source, &host);
    CHECK(result.status == CALDRIL_OK && result.kind == CALDRIL_NUMBER && result.value == 42 &&
          result.steps > 0 && result.peak_heap > 0 && calls == 1);
    host.steps = 1;
    result = caldril_execute(source, &host);
    CHECK(result.status == CALDRIL_STEPS && calls == 1);
    CHECK(!caldril_grant(&host, "catalog:write"));
    CHECK(caldril_execute(source, &host).status == CALDRIL_CONFIG);
    result = caldril_execute("export function main():number{return 22.125;}", NULL);
    CHECK(result.status == CALDRIL_OK && result.value == 22.125);
    result = caldril_execute("export function main():boolean{return true;}", NULL);
    CHECK(result.status == CALDRIL_OK && result.kind == CALDRIL_BOOLEAN && result.value == 1);
    result = caldril_execute("export function main():number{return 'broken';}", NULL);
    CHECK(result.status == CALDRIL_COMPILE && result.compilation == CALDRIL_REFUSED && strstr(result.message, "guest.ts("));
    host = caldril_defaults();
    host.heap_bytes = 1u << 20;
    result = caldril_execute("export function main():number{const v=new Uint8Array(2097152);return v.length;}", &host);
    CHECK(result.status == CALDRIL_TRAP && strstr(result.message, "BudgetExhausted"));
    host = caldril_defaults();
    host.compiler.max_allocated_bytes = 1;
    CHECK(caldril_execute("export function main():number{return 0;}", &host).compilation == CALDRIL_COMPILE_LIMIT);
    host = caldril_defaults();
    host.timeout_ms = 5;
    host.steps = 100000000;
    result = caldril_execute("export function main():number{let x=0;for(let i=0;i<100000000;i++){x+=i;}return x;}", &host);
    CHECK(result.status == CALDRIL_TIMEOUT);
    CHECK(caldril_execute_n(NULL, 0, NULL).status == CALDRIL_CONFIG);
    host = caldril_defaults();
    host.compiler.script = 1;
    CHECK(caldril_execute("const x = 5;", &host).status == CALDRIL_OK);
    host = caldril_defaults();
    pending_call call = {0};
    caldril_cancellation* stop = caldril_cancel_create();
    host.compiler.cancellation = stop;
    CHECK(stop && !caldril_cancel_requested(stop));
    CHECK(caldril_expose(&host, caldril_service_catalog(&call, hold, cancel)));
    CHECK(caldril_grant(&host, "catalog:read"));
    caldril_program* program = NULL;
    result = caldril_prepare(source, strlen(source), &host, &program);
    CHECK(result.status == CALDRIL_OK && program);
    for (int i = 0; i < 2; ++i) {
        caldril_execution* execution = NULL;
        CHECK(caldril_start(program, &execution).status == CALDRIL_OK);
        uint32_t delay = 0;
        CHECK(caldril_step(execution, &delay, &result) == CALDRIL_WAITING);
        CHECK(delay > 0 && call.request && !caldril_request_ended(call.request));
        if (i == 0) {
            CHECK(caldril_reply_i32(call.request, 21));
            call.request = NULL;
            CHECK(caldril_step(execution, &delay, &result) == CALDRIL_FINISHED);
            CHECK(result.status == CALDRIL_OK && result.value == 42);
            CHECK(caldril_step(execution, &delay, &result) == CALDRIL_FINISHED && result.status == CALDRIL_CONFIG);
        } else {
            CHECK(caldril_cancel_request(stop) == CALDRIL_COMPILED);
            CHECK(caldril_step(execution, &delay, &result) == CALDRIL_FINISHED && result.status == CALDRIL_CANCELLED);
        }
        caldril_execution_free(execution);
    }
    caldril_program_free(program);
    CHECK(call.cancelled == 1 && caldril_request_ended(call.request));
    CHECK(!caldril_reply_i32(call.request, 21));
    CHECK(caldril_execute(source, &host).compilation == CALDRIL_COMPILE_CANCELLED);
    caldril_cancel_free(stop);
    printf("PASS %d C checks\n", passed);
    return 0;
}
