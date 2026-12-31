# librdxarchive.so: .rar (RAR4/RAR5) and .7z reader for Retrodex, built on
# libarchive (BSD-2-Clause) with liblzma (0BSD) and the system zlib.
# Sources are passed in by .github/workflows/emulators.yml:
#   -DLIBARCHIVE_DIR=<libarchive checkout>  -DXZ_DIR=<xz checkout>
cmake_minimum_required(VERSION 3.22)
project(rdxarchive C)

set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# liblzma, built here and handed to libarchive's find_package(LibLZMA).
set(XZ_NLS OFF CACHE BOOL "" FORCE)
foreach(o XZ_TOOL_XZ XZ_TOOL_XZDEC XZ_TOOL_LZMADEC XZ_TOOL_LZMAINFO XZ_TOOL_SCRIPTS
          XZ_TOOL_SYMLINKS XZ_TOOL_SYMLINKS_LZMA XZ_DOC)
  set(${o} OFF CACHE BOOL "" FORCE)
endforeach()
add_subdirectory(${XZ_DIR} xz EXCLUDE_FROM_ALL)
set(LIBLZMA_FOUND TRUE CACHE BOOL "" FORCE)
set(LIBLZMA_INCLUDE_DIR ${XZ_DIR}/src/liblzma/api CACHE PATH "" FORCE)
set(LIBLZMA_INCLUDE_DIRS ${XZ_DIR}/src/liblzma/api CACHE PATH "" FORCE)
set(LIBLZMA_LIBRARY liblzma CACHE STRING "" FORCE)
set(LIBLZMA_LIBRARIES liblzma CACHE STRING "" FORCE)
set(LIBLZMA_HAS_AUTO_DECODER TRUE CACHE BOOL "" FORCE)
set(LIBLZMA_HAS_EASY_ENCODER TRUE CACHE BOOL "" FORCE)
set(LIBLZMA_HAS_LZMA_PRESET TRUE CACHE BOOL "" FORCE)

# libarchive: reading only, no tools, no optional libraries but zlib and lzma.
foreach(o ENABLE_TAR ENABLE_CPIO ENABLE_CAT ENABLE_UNZIP ENABLE_TEST ENABLE_INSTALL
          ENABLE_OPENSSL ENABLE_MBEDTLS ENABLE_NETTLE ENABLE_LIBB2 ENABLE_LZ4 ENABLE_LZO
          ENABLE_ZSTD ENABLE_BZip2 ENABLE_LIBXML2 ENABLE_EXPAT ENABLE_PCREPOSIX ENABLE_PCRE2POSIX
          ENABLE_LIBGCC ENABLE_CNG ENABLE_XATTR ENABLE_ACL ENABLE_ICONV ENABLE_WERROR)
  set(${o} OFF CACHE BOOL "" FORCE)
endforeach()
set(ENABLE_LZMA ON CACHE BOOL "" FORCE)
set(ENABLE_ZLIB ON CACHE BOOL "" FORCE)
add_subdirectory(${LIBARCHIVE_DIR} libarchive EXCLUDE_FROM_ALL)

if(ANDROID)
  add_library(rdxarchive SHARED rdx_archive.c rdx_inno.c rdx_archive_jni.c)
  target_link_options(rdxarchive PRIVATE -Wl,-z,max-page-size=16384 -Wl,--gc-sections)
else()
  add_executable(rdx-list rdx_archive.c rdx_inno.c test_main.c)
endif()
foreach(t rdxarchive rdx-list)
  if(TARGET ${t})
    target_include_directories(${t} PRIVATE ${LIBARCHIVE_DIR}/libarchive ${XZ_DIR}/src/liblzma/api)
    target_compile_options(${t} PRIVATE -O2)
    target_link_libraries(${t} PRIVATE archive_static liblzma z)
  endif()
endforeach()
