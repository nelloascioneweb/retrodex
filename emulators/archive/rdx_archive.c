/*
 * librdxarchive: reads .rar (RAR4 and RAR5) and .7z archives for Retrodex,
 * entry by entry, through libarchive (BSD-2-Clause) with liblzma (0BSD), and
 * the installers (.exe) made with Inno Setup (rdx_inno.c), never run.
 * Java side: io.github.nelloascioneweb.retrodex.engine.NativeArchive.
 * The app turns such an archive into a plain zip in its cache, so the rest
 * of the import reads it like any other zip.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <archive.h>
#include <archive_entry.h>
#include <unistd.h>
#include "rdx_archive.h"
#include "rdx_inno.h"

struct rdx_archive {
	struct rdx_inno *inno; /* an installer: libarchive is not used */
	struct archive *a;
	struct archive_entry *entry;
	/* Current libarchive block, served to rdx_read() piece by piece. */
	const uint8_t *block;
	size_t block_len;   /* bytes of [block] not handed out yet */
	int64_t block_off;  /* entry offset of block[0] */
	int64_t out_off;    /* entry offset of the next byte to hand out */
	int at_end;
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
	uint8_t head[2];
	if (pread(fd, head, 2, 0) == 2 && head[0] == 'M' && head[1] == 'Z') {
		r->inno = rdx_inno_open(fd, r->error);
		return r;
	}
	r->a = archive_read_new();
	archive_read_support_format_rar(r->a);
	archive_read_support_format_rar5(r->a);
	archive_read_support_format_7zip(r->a);
	archive_read_support_filter_all(r->a);
	if (archive_read_open_fd(r->a, fd, block) != ARCHIVE_OK)
		keep_error(r, "Cannot open the archive");
	return r;
}

/* A zip read through libarchive (iOS: zips whose entries use LZMA or XZ,
 * which the app's own zip reader cannot decode). [fd] must be a regular
 * file: the zip index is at its end. */
struct rdx_archive *rdx_open_fd_zip(int fd)
{
	struct rdx_archive *r = calloc(1, sizeof(*r));
	if (!r)
		return NULL;
	r->a = archive_read_new();
	archive_read_support_format_zip_seekable(r->a);
	if (archive_read_open_fd(r->a, fd, 1024 * 1024) != ARCHIVE_OK)
		keep_error(r, "Cannot open the archive");
	return r;
}

/* 1 = entry, 0 = end, -1 = error. */
int rdx_next(struct rdx_archive *r, const char **name, int64_t *size, int *is_dir, int *encrypted)
{
	if (r->error[0])
		return -1;
	if (r->inno) {
		*is_dir = 0;
		return rdx_inno_next(r->inno, name, size, encrypted, r->error);
	}
	r->block = NULL;
	r->block_len = 0;
	r->block_off = r->out_off = 0;
	r->at_end = 0;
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

/* Bytes read (0 at the end of the entry), or -1 on error.
 * Built on archive_read_data_block(), not archive_read_data(): with RAR5
 * files that use the DELTA filter (8-bit audio, for example), libarchive's
 * archive_read_data() hands out the whole, correct file and then fails with
 * "Block checksum error" while looking past its end; the block reader stops
 * cleanly there (the file CRC is checked by libarchive either way). */
int64_t rdx_read(struct rdx_archive *r, void *buf, size_t len)
{
	if (r->inno)
		return rdx_inno_read(r->inno, buf, len, r->error);
	uint8_t *out = buf;
	size_t done = 0;
	while (done < len) {
		if (r->block_len == 0 || r->block_off > r->out_off) {
			if (r->block_off > r->out_off) {
				/* Sparse hole before the current block: zeros. */
				int64_t gap = r->block_off - r->out_off;
				size_t n = gap < (int64_t)(len - done) ? (size_t)gap : len - done;
				memset(out + done, 0, n);
				done += n;
				r->out_off += n;
				continue;
			}
			if (r->at_end)
				break;
			const void *b;
			size_t s;
			la_int64_t off;
			int rc = archive_read_data_block(r->a, &b, &s, &off);
			if (rc == ARCHIVE_EOF) {
				r->at_end = 1;
				break;
			}
			if (rc < ARCHIVE_WARN) {
				keep_error(r, "Cannot read the archive data");
				return -1;
			}
			if (off < r->out_off) {
				snprintf(r->error, sizeof(r->error), "Out-of-order data blocks");
				return -1;
			}
			r->block = b;
			r->block_len = s;
			r->block_off = off;
			continue;
		}
		size_t n = r->block_len < len - done ? r->block_len : len - done;
		memcpy(out + done, r->block, n);
		r->block += n;
		r->block_len -= n;
		r->block_off += n;
		r->out_off += n;
		done += n;
	}
	return (int64_t)done;
}

/* Compressed bytes consumed so far (for the progress bar). */
int64_t rdx_position(struct rdx_archive *r)
{
	return r->inno ? rdx_inno_position(r->inno) : r->a ? archive_filter_bytes(r->a, -1) : 0;
}

const char *rdx_error(struct rdx_archive *r)
{
	return r->error;
}

void rdx_close(struct rdx_archive *r)
{
	if (!r)
		return;
	rdx_inno_close(r->inno);
	if (r->a)
		archive_read_free(r->a);
	free(r);
}
