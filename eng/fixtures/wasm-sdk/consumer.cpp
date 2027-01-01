#include "caldril/caldril_host.h"
#include "caldril/caldril_native.h"
#include "caldril/caldril_stdhost.h"

int register_service();

extern "C" int sdk_register_service() {
  return register_service();
}

int main() { return 0; }
