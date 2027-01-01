#!/usr/bin/env bash
# Builds and runs native and .NET hosts against bin/sdk, then compiles and runs
# a TypeScript program with the .NET compiler packages. Run after the package build;
# on Windows in Git Bash, where CMake finds Visual C++ itself.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
windows=""
case "$(uname -s)" in MINGW*|MSYS*) windows=1; root="$(cygpath -m "$root")" ;; esac
bin="$root/bin"
sdk="$bin/sdk"
vm="$root/components/caldril-vm"

run() {
  printf '>'
  printf ' %q' "$@"
  printf '\n'
  "$@"
}

[[ -f "$sdk/lib/cmake/CaldrilHost/CaldrilHostConfig.cmake" ]] || { echo "error: no host SDK in $sdk: run package.build first" >&2; exit 1; }

work="$(mktemp -d)"
[[ -z "$windows" ]] || work="$(cygpath -m "$work")"
trap 'rm -rf "$work"' EXIT

# Native: the conformance program, outside the VM's tree, finding only the SDK.
mkdir -p "$work/native/abi" "$work/native/support"
cp "$vm/tests/abi/caldril_host_conformance.c" "$vm/tests/abi/host_clause_scenarios.h" "$work/native/abi/"
cp "$vm/tests/support/native_isolate_probe.h" "$work/native/support/"
cat > "$work/native/CMakeLists.txt" <<'EOF'
cmake_minimum_required(VERSION 3.25)
project(rill_sdk_consumer LANGUAGES C CXX)
find_package(CaldrilHost 5.0 CONFIG REQUIRED)
add_executable(conformance abi/caldril_host_conformance.c)
set_target_properties(conformance PROPERTIES LINKER_LANGUAGE CXX BUILD_RPATH "$ORIGIN")
if(MSVC)
  target_compile_definitions(conformance PRIVATE _CRT_SECURE_NO_WARNINGS)
  target_compile_options(conformance PRIVATE /utf-8)
endif()
target_link_libraries(conformance PRIVATE Caldril::rill_stdhost)
add_custom_command(TARGET conformance POST_BUILD
  COMMAND "${CMAKE_COMMAND}" -E copy_if_different "$<TARGET_FILE:Caldril::caldril_host>" "$<TARGET_FILE_DIR:conformance>")
EOF
if [[ -n "$windows" ]]; then
  run cmake -S "$work/native" -B "$work/native/build" -A x64 "-DCMAKE_PREFIX_PATH=$sdk"
  run cmake --build "$work/native/build" --config Release
  run "$work/native/build/Release/conformance.exe"
else
  run cmake -S "$work/native" -B "$work/native/build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_COMPILER=gcc-15 -DCMAKE_CXX_COMPILER=g++-15 "-DCMAKE_PREFIX_PATH=$sdk"
  run cmake --build "$work/native/build"
  run "$work/native/build/conformance"
fi

# .NET: the Greeter host with a package reference in place of its project reference, restored
# from bin/sdk/nuget into a private package folder. The version is the packed one, which names
# its caldril-vm commit (CONTRACT-HOST-010(5)).
greeter="$vm/hosting/dotnet/examples/Greeter"
mkdir -p "$work/dotnet/host"
cp -R "$greeter/host/Program.cs" "$greeter/host/Services" "$work/dotnet/host/"
shopt -s nullglob
hosting_packages=("$sdk/nuget"/Caldril.Hosting.*.nupkg)
shopt -u nullglob
[[ ${#hosting_packages[@]} -eq 1 ]] || { echo "error: expected one Caldril.Hosting package in $sdk/nuget, found ${#hosting_packages[@]}" >&2; exit 1; }
version="$(basename "${hosting_packages[0]}" .nupkg)"
version="${version#Caldril.Hosting.}"
cat > "$work/dotnet/host/Greeter.Host.csproj" <<EOF
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net10.0</TargetFramework>
    <Nullable>enable</Nullable>
    <ImplicitUsings>enable</ImplicitUsings>
    <RootNamespace>Greeter.Host</RootNamespace>
    <NuGetAudit>false</NuGetAudit>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Caldril.Hosting" Version="$version" />
  </ItemGroup>
</Project>
EOF
run dotnet restore "$work/dotnet/host/Greeter.Host.csproj" --source "$sdk/nuget" --packages "$work/dotnet/packages"
run dotnet build "$work/dotnet/host/Greeter.Host.csproj" --configuration Release --no-restore --output "$work/dotnet/out"
mkdir -p "$work/dotnet/program"
cp "$greeter/program/"* "$work/dotnet/program/"
run "$bin/caldril-compile" compile --level 4 "$work/dotnet/program/greeter.rproj" --output "$work/dotnet/greeter.rmod"
run dotnet "$work/dotnet/out/Greeter.Host.dll" "$work/dotnet/greeter.rmod"

echo "The host SDK builds and runs a native and a .NET host."

# Compiler: restore the TypeScript frontend, the module writer and their full
# dependency graph from the same local feed, using their public APIs.
shopt -s nullglob
frontend_packages=("$sdk/nuget"/Caldril.TypeScript.Frontend.*.nupkg)
shopt -u nullglob
if [[ ${#frontend_packages[@]} -eq 0 ]] && \
   [[ -n "$(git -C "$root/components/caldril-shapes" status --porcelain)" || \
      -n "$(git -C "$root/components/caldril-compiler" status --porcelain)" || \
      -n "$(git -C "$root/components/caldril-rdpg" status --porcelain)" ]]; then
  echo "warning: compiler SDK not tested: its packages are built only from clean caldril-compiler, caldril-shapes and caldril-rdpg trees" >&2
  exit 0
fi
if [[ ${#frontend_packages[@]} -ne 1 ]]; then
  echo "error: expected exactly one Caldril.TypeScript.Frontend package in $sdk/nuget" >&2
  exit 1
fi
version="${frontend_packages[0]##*/Caldril.TypeScript.Frontend.}"
version="${version%.nupkg}"
mkdir -p "$work/compiler"
cp "$root/components/caldril-compiler/global.json" "$work/compiler/"
cat > "$work/compiler/Consumer.csproj" <<EOF_PROJECT
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>net10.0</TargetFramework>
    <ImplicitUsings>enable</ImplicitUsings>
    <NuGetAudit>false</NuGetAudit>
  </PropertyGroup>
  <ItemGroup>
    <PackageReference Include="Caldril.TypeScript.Frontend" Version="[$version]" />
  </ItemGroup>
</Project>
EOF_PROJECT
cat > "$work/compiler/Program.cs" <<'EOF_CS'
using Caldril.Compiler.Driver;
using Caldril.TypeScript.Frontend;

var compiler = new TypeScriptLevel(4, Path.Combine(args[0], "typescript"));
var ts = compiler.Compile(new TypeScriptProject("PackageTs",
    [new("main.ts", """console.log(Number.parseInt("2a", 16));""")], "main.ts", [])
{
    RuntimeLibrary = TypeScriptLibrary.Load(Path.Combine(args[0], "std", "Caldril.TypeScript.Runtime.rhil")),
});
if (!ts.Succeeded)
    throw new InvalidOperationException(string.Join(Environment.NewLine, ts.Diagnostics.Items));
await new RmodV6ArtifactWriter().WriteAsync("PackageTs.rmod", ts.Image!, CancellationToken.None);
EOF_CS

(
  cd "$work/compiler"
  run dotnet restore Consumer.csproj --source "$sdk/nuget" --packages "$work/compiler-packages"
  run dotnet run --project Consumer.csproj --configuration Release --no-restore -- "$bin"
  output=$("$bin/caldril-run" PackageTs.rmod --allow console)
  if [[ "$output" != "42" ]]; then
    echo "error: PackageTs printed '$output', expected '42'" >&2
    exit 1
  fi
  echo "PackageTs printed '$output'"
)

echo "The compiler SDK builds and runs a TypeScript program."
