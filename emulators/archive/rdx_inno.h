#ifndef RDX_INNO_H
#define RDX_INNO_H
#include <stddef.h>
#include <stdint.h>
struct rdx_inno;
/* [err] (at least 200 bytes) says why NULL came back. */
struct rdx_inno *rdx_inno_open(int fd, char *err);
/* Like rdx_next, rdx_read and rdx_position. */
int rdx_inno_next(struct rdx_inno *r, const char **name, int64_t *size, int *encrypted, char *err);
int64_t rdx_inno_read(struct rdx_inno *r, void *buf, size_t len, char *err);
int64_t rdx_inno_position(struct rdx_inno *r);
void rdx_inno_close(struct rdx_inno *r);
#endif
