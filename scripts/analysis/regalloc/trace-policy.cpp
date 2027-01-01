// Reuse the benchmark's prepared-program path, exact native facade and result check.
#define main benchmark_main
#include "../../../components/caldril-vm/hosting/dotnet/benchmarks/prepared-program/benchmark.cpp"
#undef main

namespace {
void printBoundary(void*, const rill_trace_step* event) {
  std::cerr << event->module_name << '!' << event->function_name << " pc=0x"
            << std::hex << event->pc << std::dec << ' ' << event->opcode_name << '\n';
}
}

int main(int argc, char** argv) {
  if (argc < 3)
    fail("usage: trace-policy set|3|30 POLICY.rmod [DEPENDENCY.rmod ...]");
  const std::string_view scenario = argv[1];
  if (scenario != "set" && scenario != "3" && scenario != "30")
    fail("unknown request");
  ScopeRequest request(scenario == "30" ? 30 : 3);
  auto* scopes = scenario == "set" ? nullptr : &request;
  rill_program* program = nullptr;
  require(rill_program_create(nullptr, &program), "create program");
  if (scopes)
    require(rill_program_native_register(program, &library), "register scope facade", nullptr, program);
  for (int index = 2; index < argc; ++index) {
    std::ifstream file(argv[index], std::ios::binary);
    if (!file)
      fail(argv[index]);
    const Bytes bytes{std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>()};
    require(rill_program_load_module(program, bytes.data(), bytes.size()), "load module", nullptr, program);
  }
  require(rill_program_prepare(program, scopes ? "scopes.ts.check" : nullptr), "prepare", nullptr, program);
  auto* machine = create(program);
  bindRequest(machine, scopes);
  require(rill_machine_set_trace(machine, printBoundary, nullptr), "set trace", machine);
  begin(machine);
  while (step(machine, 1).state != RILL_DRIVE_EXITED) {}
  const auto result = collectResult(machine);
  checkDecision(result, scopes);
  const auto used = accounting(machine);
  if (used.native_calls != (scopes ? 3u : 0u))
    fail("unexpected native-call count");
  std::cout << "kind=" << result.kind << " value=" << result.value << " library="
            << result.library << " host_id=" << result.host_id << '\n';
  std::cerr << "charged_units=" << used.steps << " native_calls=" << used.native_calls << '\n';
  rill_machine_destroy(machine);
  rill_program_release(program);
}
