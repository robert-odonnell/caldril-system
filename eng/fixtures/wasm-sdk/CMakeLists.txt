cmake_minimum_required(VERSION 3.25)
project(rill_sdk_browser_consumer LANGUAGES CXX)
find_package(CaldrilHost 5.0 CONFIG REQUIRED)

# Use the SDK's compile requirements for the service while leaving the browser
# host object to the final executable.
add_library(consumer_service_sdk INTERFACE)
target_link_libraries(consumer_service_sdk INTERFACE Caldril::rill_browser_host)
add_library(consumer_service STATIC service.cpp)
target_link_libraries(consumer_service PRIVATE consumer_service_sdk)
add_executable(sdk_consumer consumer.cpp)
rill_vm_browser_module(sdk_consumer sdk-consumer createSdkConsumer sdk_register_service)
target_link_libraries(sdk_consumer PRIVATE consumer_service)
target_link_options(sdk_consumer PRIVATE
  "-sENVIRONMENT=web,worker,node"
  "-sINITIAL_MEMORY=64MB"
  "-sMAXIMUM_MEMORY=2GB"
  "SHELL:--embed-file \"${CMAKE_CURRENT_SOURCE_DIR}/program@/program\"")
