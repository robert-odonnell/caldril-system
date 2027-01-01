#include "caldril/caldril_browser_host.h"
#include "caldril/services.h"

int register_service() {
  static const rill_service_operation operations[] = {{1, RILL_RIGHT_INVOKE}};
  rill_service_contract contract{};
  contract.struct_size = sizeof(contract);
  contract.contract_id = 4242;
  contract.version = 1;
  contract.rights_domain = RILL_RIGHT_INVOKE;
  contract.operation_count = 1;
  contract.operations = operations;

  rill_service_vtable vtable{};
  vtable.struct_size = sizeof(vtable);
  vtable.on_request = [](void*, rill_request* request, const rill_request_info*) {
    rill_request_complete(request, RILL_COMPLETE_ERROR, 1, nullptr, 0);
  };
  return rill_browser_add_native_service(128, &contract, &vtable, nullptr, 0);
}
