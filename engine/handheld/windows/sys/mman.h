/* The little of mmap that the patch code needs, on Windows. */
#pragma once
#include <io.h>
#include <stddef.h>
#include <windows.h>
#undef min
#undef max

#define PROT_READ 1
#define PROT_WRITE 2
#define MAP_SHARED 1
#define MAP_PRIVATE 2
#define MAP_FAILED ((void *)-1)
#define MS_SYNC 4
#define fsync _commit

static inline void *mmap(void *at, size_t size, int prot, int flags, int fd, long long offset) {
  (void)at; (void)flags; (void)offset;
  HANDLE file = (HANDLE)_get_osfhandle(fd);
  HANDLE map = file == INVALID_HANDLE_VALUE ? NULL
    : CreateFileMappingW(file, NULL, prot & PROT_WRITE ? PAGE_READWRITE : PAGE_READONLY, 0, 0, NULL);
  if (!map) return MAP_FAILED;
  void *p = MapViewOfFile(map, prot & PROT_WRITE ? FILE_MAP_WRITE : FILE_MAP_READ, 0, 0, size);
  CloseHandle(map); /* the view keeps it */
  return p ? p : MAP_FAILED;
}
static inline int munmap(void *p, size_t size) { (void)size; return UnmapViewOfFile(p) ? 0 : -1; }
static inline int msync(void *p, size_t size, int flags) { (void)flags; return FlushViewOfFile(p, size) ? 0 : -1; }
