#ifndef RDX_ARCHIVE_H
#define RDX_ARCHIVE_H
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
struct rdx_archive;
struct rdx_archive *rdx_open_fd(int fd);
struct rdx_archive *rdx_open_fd_block(int fd, size_t block);
int rdx_next(struct rdx_archive *r, const char **name, int64_t *size, int *is_dir, int *encrypted);
int64_t rdx_read(struct rdx_archive *r, void *buf, size_t len);
int64_t rdx_position(struct rdx_archive *r);
const char *rdx_error(struct rdx_archive *r);
void rdx_close(struct rdx_archive *r);
#endif
