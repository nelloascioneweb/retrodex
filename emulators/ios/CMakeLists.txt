# librdxtools.a for iOS: the xdelta3 patch decoder (rdx_xdelta.c) and the
# .rar/.7z reader (rdx_archive.c) of the Android build, in one static
# library with a single liblzma (both need it). Built by
# .github/workflows/emulators-ios.yml:
#   -DXDELTA_DIR=<xdelta>/xdelta3 -DXZ_DIR=<xz> -DLIBARCHIVE_DIR=<libarchive>
cmake_minimum_required(VERSION 3.22)
project(rdxtools C)

set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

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

foreach(o ENABLE_TAR ENABLE_CPIO ENABLE_CAT ENABLE_UNZIP ENABLE_TEST ENABLE_INSTALL
          ENABLE_OPENSSL ENABLE_MBEDTLS ENABLE_NETTLE ENABLE_LIBB2 ENABLE_LZ4 ENABLE_LZO
          ENABLE_ZSTD ENABLE_BZip2 ENABLE_LIBXML2 ENABLE_EXPAT ENABLE_PCREPOSIX ENABLE_PCRE2POSIX
          ENABLE_LIBGCC ENABLE_CNG ENABLE_XATTR ENABLE_ACL ENABLE_ICONV ENABLE_WERROR)
  set(${o} OFF CACHE BOOL "" FORCE)
endforeach()
set(ENABLE_LZMA ON CACHE BOOL "" FORCE)
set(ENABLE_ZLIB ON CACHE BOOL "" FORCE)
# iOS has libbz2: zips with BZip2 entries can be read too.
set(ENABLE_BZip2 ON CACHE BOOL "" FORCE)
add_subdirectory(${LIBARCHIVE_DIR} libarchive EXCLUDE_FROM_ALL)

add_library(rdxtools STATIC
  ${CMAKE_CURRENT_SOURCE_DIR}/../archive/rdx_archive.c
  ${CMAKE_CURRENT_SOURCE_DIR}/../archive/rdx_inno.c
  ${CMAKE_CURRENT_SOURCE_DIR}/../xdelta/rdx_xdelta.c
  ${XDELTA_DIR}/xdelta3.c)
set_source_files_properties(${CMAKE_CURRENT_SOURCE_DIR}/../xdelta/rdx_xdelta.c ${XDELTA_DIR}/xdelta3.c
  PROPERTIES COMPILE_DEFINITIONS
  "_DARWIN_C_SOURCE=1;SIZEOF_SIZE_T=8;SIZEOF_UNSIGNED_INT=4;SIZEOF_UNSIGNED_LONG=8;SIZEOF_UNSIGNED_LONG_LONG=8;XD3_USE_LARGEFILE64=1;XD3_POSIX=1;XD3_MAIN=0;SECONDARY_DJW=1;SECONDARY_FGK=1;SECONDARY_LZMA=1;HAVE_LZMA_H=1")
target_include_directories(rdxtools PRIVATE ${LIBARCHIVE_DIR}/libarchive ${XDELTA_DIR} ${XZ_DIR}/src/liblzma/api)
target_compile_options(rdxtools PRIVATE -O2 -w)
# Built so that the workflow can merge them into librdxtools.a.
add_dependencies(rdxtools archive_static liblzma)
