/*
 * librdxarchive: reads .rar (RAR4 and RAR5) and .7z archives for Retrodex,
 * entry by entry, through libarchive (BSD-2-Clause) with liblzma (0BSD).
 * Java side: io.github.nelloascioneweb.retrodex.engine.NativeArchive.
 * The app turns such an archive into a plain zip in its cache, so the rest
 * of the import reads it like any other zip.
 */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <archive.h>
#include <archive_entry.h>
#include "rdx_archive.h"

struct rdx_archive {
	struct archive *a;
	struct archive_entry *entry;
	char error[512];
};

static void keep_error(struct rdx_archive *r, const char *fallback)
{
	const char *msg = r->a ? archive_error_string(r->a) : NULL;
	snprintf(r->error, sizeof(r->error), "%s", msg ? msg : fallback);
}

struct rdx_archive *rdx_open_fd(int fd)
{
	return rdx_open_fd_block(fd, 1024 * 1024);
}

/* [block] = bytes per read(); the host test uses tiny blocks to make every
 * header cross a read boundary (libarchive 3.8.9's RAR5 reader failed there:
 * "Unsupported block header size" on real archives). */
struct rdx_archive *rdx_open_fd_block(int fd, size_t block)
{
	struct rdx_archive *r = calloc(1, sizeof(*r));
	if (!r)
		return NULL;
	r->a = archive_read_new();
	archive_read_support_format_rar(r->a);
	archive_read_support_format_rar5(r->a);
	archive_read_support_format_7zip(r->a);
	archive_read_support_filter_all(r->a);
	if (archive_read_open_fd(r->a, fd, block) != ARCHIVE_OK)
		keep_error(r, "Cannot open the archive");
	return r;
}

/* 1 = entry, 0 = end, -1 = error. */
int rdx_next(struct rdx_archive *r, const char **name, int64_t *size, int *is_dir, int *encrypted)
{
	if (r->error[0])
		return -1;
	int rc = archive_read_next_header(r->a, &r->entry);
	if (rc == ARCHIVE_EOF)
		return 0;
	if (rc < ARCHIVE_WARN) {
		keep_error(r, "Cannot read the archive");
		return -1;
	}
	const char *n = archive_entry_pathname_utf8(r->entry);
	if (!n)
		n = archive_entry_pathname(r->entry);
	*name = n ? n : "";
	*size = archive_entry_size_is_set(r->entry) ? archive_entry_size(r->entry) : -1;
	*is_dir = archive_entry_filetype(r->entry) == AE_IFDIR;
	*encrypted = archive_entry_is_encrypted(r->entry);
	return 1;
}

/* Bytes read (0 at the end of the entry), or -1 on error. */
int64_t rdx_read(struct rdx_archive *r, void *buf, size_t len)
{
	la_ssize_t n = archive_read_data(r->a, buf, len);
	if (n < 0) {
		keep_error(r, "Cannot read the archive data");
		return -1;
	}
	return n;
}

/* Compressed bytes consumed so far (for the progress bar). */
int64_t rdx_position(struct rdx_archive *r)
{
	return archive_filter_bytes(r->a, -1);
}

const char *rdx_error(struct rdx_archive *r)
{
	return r->error;
}

void rdx_close(struct rdx_archive *r)
{
	if (!r)
		return;
	if (r->a)
		archive_read_free(r->a);
	free(r);
}
