/* Host test: rdx-list <archive> prints "name size crc32" per file, then "ok".
 * Exit codes: 0 ok, 1 read error, 3 encrypted entry.
 * RDX_BLOCK=<n> reads the archive n bytes at a time. */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <zlib.h>
#include "rdx_archive.h"

int main(int argc, char **argv)
{
	int fd = open(argv[1], O_RDONLY);
	if (fd < 0) { perror(argv[1]); return 2; }
	const char *bs = getenv("RDX_BLOCK");
	struct rdx_archive *r = bs ? rdx_open_fd_block(fd, (size_t)atoi(bs)) : rdx_open_fd(fd);
	const char *name; int64_t size; int dir, enc; int rc;
	static unsigned char buf[1 << 16];
	while ((rc = rdx_next(r, &name, &size, &dir, &enc)) == 1) {
		if (dir) { printf("%s/ dir\n", name); continue; }
		if (enc) { printf("%s encrypted\n", name); rdx_close(r); return 3; }
		uLong crc = crc32(0, Z_NULL, 0); int64_t total = 0, n;
		while ((n = rdx_read(r, buf, sizeof(buf))) > 0) { crc = crc32(crc, buf, (uInt)n); total += n; }
		if (n < 0) { printf("error: %s\n", rdx_error(r)); rdx_close(r); return 1; }
		printf("%s %lld %08lx\n", name, (long long)total, crc);
	}
	if (rc < 0) { printf("error: %s\n", rdx_error(r)); rdx_close(r); return 1; }
	printf("ok position=%lld\n", (long long)rdx_position(r));
	rdx_close(r);
	return 0;
}
