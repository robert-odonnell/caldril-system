cmake_minimum_required(VERSION 3.25)
project(CaldrilEmbedding LANGUAGES C CXX)

if(NOT CMAKE_SIZEOF_VOID_P EQUAL 8)
    message(FATAL_ERROR "The Caldril native package requires an x64 compiler.")
endif()
set(components "${CMAKE_CURRENT_SOURCE_DIR}/../../components")
set(compiler "${components}/caldril-compiler/src/csharp/tools/Caldril.Compiler.Native")
add_subdirectory("${components}/caldril-vm" vm EXCLUDE_FROM_ALL)
add_library(caldril_embed STATIC src/embed.cpp)
target_compile_features(caldril_embed PRIVATE cxx_std_17)
target_link_libraries(caldril_embed PRIVATE caldril_host)
target_include_directories(caldril_embed PRIVATE include "${compiler}")
set_target_properties(caldril_embed PROPERTIES POSITION_INDEPENDENT_CODE ON)
if(MSVC)
    target_compile_options(caldril_embed PRIVATE /W4 /WX /utf-8 /EHsc)
else()
    target_compile_options(caldril_embed PRIVATE -Wall -Wextra -Werror)
endif()
install(TARGETS caldril_embed caldril_host
    RUNTIME DESTINATION native COMPONENT CaldrilEmbedding
    LIBRARY DESTINATION native COMPONENT CaldrilEmbedding
    ARCHIVE DESTINATION lib COMPONENT CaldrilEmbedding)
