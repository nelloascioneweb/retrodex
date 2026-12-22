# The window for GBA and DS games on Windows and Mac (main.cpp).
# .github/workflows/handheld.yml passes the sources:
#   -DSDL_DIR=<SDL2> -DSTB_DIR=<stb> -DXDELTA_DIR=<xdelta>/xdelta3 -DXZ_DIR=<xz>
cmake_minimum_required(VERSION 3.22)
project(handheld C CXX)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(SDL_SHARED OFF CACHE BOOL "" FORCE)
set(SDL_STATIC ON CACHE BOOL "" FORCE)
set(SDL_TEST OFF CACHE BOOL "" FORCE)
add_subdirectory(${SDL_DIR} sdl EXCLUDE_FROM_ALL)

set(XZ_NLS OFF CACHE BOOL "" FORCE)
foreach(o XZ_TOOL_XZ XZ_TOOL_XZDEC XZ_TOOL_LZMADEC XZ_TOOL_LZMAINFO XZ_TOOL_SCRIPTS
          XZ_TOOL_SYMLINKS XZ_TOOL_SYMLINKS_LZMA XZ_DOC)
  set(${o} OFF CACHE BOOL "" FORCE)
endforeach()
add_subdirectory(${XZ_DIR} xz EXCLUDE_FROM_ALL)

set(REPO ${CMAKE_CURRENT_SOURCE_DIR}/../..)
# The patch code of the phones.
add_library(patches STATIC
  ${REPO}/modules/retrodex-engine/ios/RetrodexRomPatch.c
  ${REPO}/emulators/xdelta/rdx_xdelta.c
  ${XDELTA_DIR}/xdelta3.c)
target_compile_definitions(patches PRIVATE _FILE_OFFSET_BITS=64 _DARWIN_C_SOURCE=1 _GNU_SOURCE=1
  SIZEOF_SIZE_T=8 SIZEOF_UNSIGNED_INT=4 SIZEOF_UNSIGNED_LONG=$<IF:$<BOOL:${WIN32}>,4,8> SIZEOF_UNSIGNED_LONG_LONG=8
  XD3_USE_LARGEFILE64=1 $<IF:$<BOOL:${WIN32}>,XD3_STDIO=1,XD3_POSIX=1> XD3_MAIN=0
  SECONDARY_DJW=1 SECONDARY_FGK=1 SECONDARY_LZMA=1 HAVE_LZMA_H=1)
target_include_directories(patches PRIVATE ${XDELTA_DIR} ${XZ_DIR}/src/liblzma/api)
target_compile_options(patches PRIVATE -w)
target_link_libraries(patches PRIVATE liblzma)

add_executable(handheld main.cpp ui.cpp)
target_compile_definitions(handheld PRIVATE _FILE_OFFSET_BITS=64)
target_include_directories(handheld SYSTEM PRIVATE ${STB_DIR})
target_compile_options(handheld PRIVATE -Wall -Wextra -Wno-missing-field-initializers)
if(WIN32)
  target_sources(handheld PRIVATE windows/handheld.rc)
  target_include_directories(patches PRIVATE windows)
  target_include_directories(handheld PRIVATE windows)
  target_link_libraries(handheld PRIVATE mingw32 SDL2::SDL2main)
  target_link_options(handheld PRIVATE -mwindows -static)
endif()
target_link_libraries(handheld PRIVATE patches SDL2::SDL2-static)
