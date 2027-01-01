/*
 * Reads the files inside an installer made with Inno Setup, without running
 * it: some games (Pokemon Flame, Pokemon Ice) are only given out that way, and
 * a phone cannot start a Windows program.
 *
 * Layout, as found in installers of the version in KNOWN_ID:
 *  - a table ("rDlPtS", in the program's resources) with two positions:
 *    0 = the lists, 1 = the data;
 *  - the lists: the version's name, 53 bytes about passwords, then two blocks
 *    (each cut in pieces of 4 KB with their CRC, LZMA inside). The first has
 *    the names of the files, the second where each one's bytes are;
 *  - the data: one or more LZMA streams, each with many files one after the other.
 * Every file has its SHA-256, checked here. Another version, a password or
 * data in separate files: an error that starts with "installer:", and the app
 * explains what to download instead.
 */
#include <lzma.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include "rdx_inno.h"

#define KNOWN_ID "Inno Setup Setup Data (6.6.1)"
#define PLACE 89            /* bytes of an entry of the second block */
#define MAX_LISTS (256u << 20)
#define MAX_TWICE (64 << 20) /* a file with two names is kept in memory */
#define IN_SIZE (256 * 1024)
#define ERR 200

enum { CALLS = 4, LOCKED = 8, PACKED = 16 };

struct place {
	int64_t start, from, size;
	uint8_t sha[32];
	uint8_t flags;
	uint32_t first; /* 1 + index in names[], 0 = none */
};
struct name {
	char *path;     /* NULL = goes outside the game's folder */
	uint32_t next;  /* same place: 1 + index, 0 = none */
};

struct sha { uint32_t h[8]; uint8_t b[64]; uint64_t n; };

struct rdx_inno {
	int fd;
	int64_t data, end;   /* of the data, in the file */
	int locked;
	struct place *places;
	uint32_t count;
	struct name *names;
	uint32_t named, room;

	/* The stream being read. */
	lzma_stream z;
	int open, packed;
	int64_t start;       /* -1 = none */
	int64_t at;          /* bytes given out by the stream */
	int64_t file_at;     /* next byte to read of the file */
	uint8_t *in;

	/* The file being read. */
	uint32_t index;      /* next place */
	struct place *now;
	uint32_t alias;      /* next name of [now] */
	int64_t left, out;
	struct sha sha;
	int checked;
	uint8_t *kept;       /* its bytes, when it has another name */
	int from_kept;
	/* Undoing the change of the jump instructions of programs. */
	uint8_t ready[5];
	int ready_at, ready_n;
	uint32_t done;
};

/* ---- SHA-256 (FIPS 180-4) ---- */
static const uint32_t K[64] = {
	0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
	0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
	0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
	0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
	0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
	0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
	0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
	0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2 };
#define ROR(x, n) ((x) >> (n) | (x) << (32 - (n)))

static void sha_block(struct sha *s, const uint8_t *p)
{
	uint32_t w[64], v[8];
	for (int i = 0; i < 16; i++, p += 4)
		w[i] = (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 | p[3];
	for (int i = 16; i < 64; i++)
		w[i] = w[i - 16] + (ROR(w[i - 15], 7) ^ ROR(w[i - 15], 18) ^ w[i - 15] >> 3) + w[i - 7] +
		       (ROR(w[i - 2], 17) ^ ROR(w[i - 2], 19) ^ w[i - 2] >> 10);
	memcpy(v, s->h, sizeof(v));
	for (int i = 0; i < 64; i++) {
		uint32_t a = v[7] + (ROR(v[4], 6) ^ ROR(v[4], 11) ^ ROR(v[4], 25)) + ((v[4] & v[5]) ^ (~v[4] & v[6])) + K[i] + w[i];
		uint32_t b = (ROR(v[0], 2) ^ ROR(v[0], 13) ^ ROR(v[0], 22)) + ((v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2]));
		memmove(v + 1, v, 7 * sizeof(v[0]));
		v[4] += a;
		v[0] = a + b;
	}
	for (int i = 0; i < 8; i++)
		s->h[i] += v[i];
}

static void sha_start(struct sha *s)
{
	static const uint32_t h[8] = { 0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19 };
	memcpy(s->h, h, sizeof(h));
	s->n = 0;
}

static void sha_add(struct sha *s, const uint8_t *p, size_t len)
{
	size_t have = s->n % 64;
	s->n += len;
	if (have) {
		size_t n = 64 - have < len ? 64 - have : len;
		memcpy(s->b + have, p, n);
		p += n;
		len -= n;
		if (have + n < 64)
			return;
		sha_block(s, s->b);
	}
	for (; len >= 64; p += 64, len -= 64)
		sha_block(s, p);
	memcpy(s->b, p, len);
}

static int sha_is(struct sha *s, const uint8_t *want)
{
	uint64_t bits = s->n * 8;
	uint8_t tail[72] = { 0x80 };
	size_t n = (s->n % 64 < 56 ? 56 : 120) - s->n % 64;
	for (int i = 0; i < 8; i++)
		tail[n + i] = (uint8_t)(bits >> (56 - 8 * i));
	sha_add(s, tail, n + 8);
	for (int i = 0; i < 32; i++)
		if ((uint8_t)(s->h[i / 4] >> (24 - 8 * (i % 4))) != want[i])
			return 0;
	return 1;
}

/* ---- the lists ---- */
static uint32_t le32(const uint8_t *p) { return p[0] | p[1] << 8 | p[2] << 16 | (uint32_t)p[3] << 24; }
static int64_t le64(const uint8_t *p) { return (int64_t)(le32(p) | (uint64_t)le32(p + 4) << 32); }

static void say(char *err, const char *what) { snprintf(err, ERR, "%s", what); }

/* Bytes read at [pos] (fewer only at the end of the file). */
static int64_t read_at(int fd, int64_t pos, void *buf, size_t len)
{
	size_t done = 0;
	while (done < len) {
		ssize_t n = pread(fd, (uint8_t *)buf + done, len - done, (off_t)(pos + (int64_t)done));
		if (n < 0)
			return -1;
		if (n == 0)
			break;
		done += (size_t)n;
	}
	return (int64_t)done;
}

static int start_lzma(lzma_stream *z, int two, const uint8_t *props)
{
	lzma_filter f[2] = { { .id = two ? LZMA_FILTER_LZMA2 : LZMA_FILTER_LZMA1 }, { .id = LZMA_VLI_UNKNOWN } };
	if (lzma_properties_decode(&f[0], NULL, props, two ? 1 : 5) != LZMA_OK)
		return 0;
	lzma_ret rc = lzma_raw_decoder(z, f);
	free(f[0].options);
	return rc == LZMA_OK;
}

/* A block of the lists at [*pos]: its bytes, or NULL. */
static uint8_t *read_block(int fd, int64_t *pos, int64_t end, size_t *len, char *err)
{
	uint8_t head[9], *raw = NULL, *out = NULL;
	say(err, "The installer is incomplete or damaged");
	if (read_at(fd, *pos, head, 9) != 9 || lzma_crc32(head + 4, 5, 0) != le32(head))
		return NULL;
	uint32_t stored = le32(head + 4);
	*pos += 9;
	if (stored > MAX_LISTS || *pos + stored > end || !(raw = malloc(stored + 1u)) || read_at(fd, *pos, raw, stored) != stored)
		goto bad;
	*pos += stored;
	size_t n = 0;
	for (uint32_t at = 0; at < stored;) {
		uint32_t piece = stored - at > 4 + 4096 ? 4096 : stored - at < 4 ? 0 : stored - at - 4;
		if (!piece || lzma_crc32(raw + at + 4, piece, 0) != le32(raw + at))
			goto bad;
		memmove(raw + n, raw + at + 4, piece);
		n += piece;
		at += 4 + piece;
	}
	if (!head[8]) {
		*len = n;
		return raw;
	}
	lzma_stream z = LZMA_STREAM_INIT;
	if (n < 5 || !start_lzma(&z, 0, raw))
		goto bad;
	z.next_in = raw + 5;
	z.avail_in = n - 5;
	size_t room = 0;
	for (;;) {
		if (z.avail_out == 0) {
			size_t more = room ? room * 2 : 1 << 20;
			uint8_t *bigger = more <= MAX_LISTS ? realloc(out, more) : NULL;
			if (!bigger)
				break;
			out = bigger;
			z.next_out = out + room;
			z.avail_out = more - room;
			room = more;
		}
		lzma_ret rc = lzma_code(&z, LZMA_RUN);
		/* No end mark: it ends when nothing more goes in or comes out. */
		if (rc == LZMA_BUF_ERROR || rc == LZMA_STREAM_END || (rc == LZMA_OK && !z.avail_in && z.avail_out)) {
			*len = room - z.avail_out;
			lzma_end(&z);
			free(raw);
			return out;
		}
		if (rc != LZMA_OK)
			break;
	}
	lzma_end(&z);
bad:
	free(raw);
	free(out);
	return NULL;
}

/* "{app}\Data\Map001.rxdata" (UTF-16) as "Data/Map001.rxdata"; NULL when it is
 * not inside the game's folder. [bad] = a name that must not be written. */
static char *game_path(const uint8_t *p, uint32_t len, int *bad)
{
	static const char app[] = "{app}\\";
	uint32_t n = len / 2, i = 0;
	*bad = 0;
	for (; app[i]; i++)
		if (i >= n || p[2 * i + 1] || (p[2 * i] | (i && i < 4 ? 0x20 : 0)) != (uint8_t)app[i])
			return NULL;
	char *out = malloc((n - i) * 3u + 1), *q = out;
	if (!out)
		return NULL;
	for (; i < n; i++) {
		uint32_t c = p[2 * i] | p[2 * i + 1] << 8;
		if (c >= 0xD800 && c < 0xDC00 && i + 1 < n) {
			uint32_t d = p[2 * i + 2] | p[2 * i + 3] << 8;
			c = 0x10000 + ((c - 0xD800) << 10) + ((d - 0xDC00) & 0x3FF);
			i++;
		}
		if (c == '\\')
			c = '/';
		if (c < 0x20 || c == ':' || c == '{')
			*bad = 1;
		if (c < 0x80) {
			*q++ = (char)c;
		} else if (c < 0x800) {
			*q++ = (char)(0xC0 | c >> 6);
			*q++ = (char)(0x80 | (c & 0x3F));
		} else if (c < 0x10000) {
			*q++ = (char)(0xE0 | c >> 12);
			*q++ = (char)(0x80 | (c >> 6 & 0x3F));
			*q++ = (char)(0x80 | (c & 0x3F));
		} else {
			*q++ = (char)(0xF0 | c >> 18);
			*q++ = (char)(0x80 | (c >> 12 & 0x3F));
			*q++ = (char)(0x80 | (c >> 6 & 0x3F));
			*q++ = (char)(0x80 | (c & 0x3F));
		}
	}
	*q = 0;
	for (char *s = out; s; s = strchr(s, '/')) {
		if (*s == '/' && s != out)
			s++;
		if (!strncmp(s, "..", 2) && (s[2] == '/' || !s[2]))
			*bad = 1;
		if (*s == '/' || !*s)
			*bad = 1;
	}
	return out;
}

/* The destinations of the files. The list has many other things before: an
 * entry is recognized by everything that follows its destination. */
static int read_names(struct rdx_inno *r, const uint8_t *a, size_t len, char *err)
{
	for (size_t i = 8; i + 2 <= len; i++) {
		/* Before it, the source: empty when the file is in the installer. */
		if (a[i] != '{' || a[i + 1] || le32(a + i - 8))
			continue;
		uint32_t n = le32(a + i - 4);
		if (n < 4 || n % 2 || n > 2048 || n > len - i)
			continue;
		/* 13 texts (conditions, languages...), a list of keys, a hash and its
		 * kind, two versions of Windows, then which place. */
		size_t at = i + n;
		int t = 0;
		for (; t < 14 && len - at >= 4; t++) {
			uint32_t m = le32(a + at);
			if (m > 65536 || m > len - at - 4)
				break;
			at += 4 + m;
		}
		if (t < 14 || len - at < 33 + 20 + 16)
			continue;
		at += 33 + 20;
		static const uint8_t none[10];
		uint32_t place = le32(a + at);
		if (place >= r->count || memcmp(a + at - 10, none, 10))
			continue;
		int bad;
		char *path = game_path(a + i, n, &bad);
		if (bad) {
			free(path);
			say(err, "installer: a file with a name that is not allowed");
			return 0;
		}
		uint32_t *link = &r->places[place].first;
		int twice = 0;
		while (*link) {
			const char *other = r->names[*link - 1].path;
			twice |= other && path && !strcmp(other, path);
			link = &r->names[*link - 1].next;
		}
		if (twice) {
			free(path);
			continue;
		}
		size_t back = 0;
		int in_place = link == &r->places[place].first;
		if (!in_place)
			back = (size_t)((struct name *)((char *)link - offsetof(struct name, next)) - r->names);
		if (r->named == r->room) {
			uint32_t room = r->room ? r->room * 2 : 4096;
			struct name *more = realloc(r->names, room * sizeof(*more));
			if (!more) {
				free(path);
				say(err, "Out of memory");
				return 0;
			}
			r->names = more;
			r->room = room;
		}
		r->names[r->named] = (struct name){ path, 0 };
		r->named++;
		if (in_place)
			r->places[place].first = r->named;
		else
			r->names[back].next = r->named;
		i += n - 1;
	}
	for (uint32_t i = 0; i < r->count; i++)
		if (!r->places[i].first) {
			say(err, "installer: some files have no name");
			return 0;
		}
	return 1;
}

struct rdx_inno *rdx_inno_open(int fd, char *err)
{
	static const uint8_t mark[12] = { 'r','D','l','P','t','S',0xcd,0xe6,0xd7,0x7b,0x0b,0x2a };
	struct stat st;
	uint8_t *a = NULL, *b = NULL, lists[121];
	struct rdx_inno *r = calloc(1, sizeof(*r));
	size_t len = 0, blen = 0;
	if (!r || fstat(fd, &st)) {
		say(err, "Cannot open the installer");
		goto bad;
	}
	r->fd = fd;
	r->start = -1;
	r->end = st.st_size;

	/* The table is among the program's own resources, before the data. */
	const size_t room = 4 << 20;
	const uint8_t *t = NULL;
	a = malloc(room);
	int64_t got = a ? read_at(fd, 0, a, room) : -1;
	for (int64_t i = 0; i + 64 <= got; i++)
		if (a[i] == mark[0] && !memcmp(a + i, mark, sizeof(mark))) {
			t = a + i;
			break;
		}
	if (!t) {
		say(err, "installer: not made with Inno Setup");
		goto bad;
	}
	uint32_t kind = le32(t + 12);
	int64_t where = kind == 2 ? le64(t + 40) : kind == 1 ? le32(t + 32) : 0;
	r->data = kind == 2 ? le64(t + 48) : kind == 1 ? le32(t + 36) : 0;
	int64_t total = kind == 2 ? le64(t + 16) : kind == 1 ? le32(t + 16) : 0;
	free(a);
	a = NULL;
	if (kind != 1 && kind != 2) {
		say(err, "installer: unknown kind of Inno Setup");
		goto bad;
	}
	if (total > r->end || where <= 0 || where >= r->end || read_at(fd, where, lists, sizeof(lists)) != (int64_t)sizeof(lists)) {
		say(err, "The installer is incomplete or damaged");
		goto bad;
	}
	if (strncmp((char *)lists, KNOWN_ID, 64)) {
		lists[63] = 0;
		for (int i = 0; lists[i]; i++)
			if (lists[i] < 32 || lists[i] > 126)
				lists[i] = '?';
		snprintf(err, ERR, "installer: another version, %s", (char *)lists);
		goto bad;
	}
	if (lists[68]) {
		r->locked = 1;
		return r;
	}
	if (r->data <= 0) {
		say(err, "installer: its data is in separate files");
		goto bad;
	}
	int64_t pos = where + 117;
	if (!(a = read_block(fd, &pos, r->end, &len, err)) || !(b = read_block(fd, &pos, r->end, &blen, err)))
		goto bad;
	r->count = (uint32_t)(blen / PLACE);
	if (blen % PLACE || !r->count || !(r->places = calloc(r->count, sizeof(*r->places))) || !(r->in = malloc(IN_SIZE))) {
		say(err, "installer: unexpected list of files");
		goto bad;
	}
	for (uint32_t i = 0; i < r->count; i++) {
		const uint8_t *e = b + (size_t)i * PLACE;
		struct place *p = &r->places[i];
		p->start = le64(e + 8);
		p->from = le64(e + 16);
		p->size = le64(e + 24);
		memcpy(p->sha, e + 40, 32);
		p->flags = e[88];
		if (p->flags & LOCKED)
			r->locked = 1;
		if (le32(e) || le32(e + 4) || p->start < 0 || p->from < 0 || p->size < 0 || p->size > (int64_t)1 << 40 || p->from > (int64_t)1 << 44) {
			say(err, le32(e) || le32(e + 4) ? "installer: its data is in separate files" : "installer: unexpected list of files");
			goto bad;
		}
	}
	if (!read_names(r, a, len, err))
		goto bad;
	free(a);
	free(b);
	err[0] = 0;
	return r;
bad:
	free(a);
	free(b);
	rdx_inno_close(r);
	return NULL;
}

/* ---- the data ---- */

/* Starts the stream at [start]. */
static int open_stream(struct rdx_inno *r, int64_t start, int packed, char *err)
{
	uint8_t head[9];
	if (r->open)
		lzma_end(&r->z);
	r->z = (lzma_stream)LZMA_STREAM_INIT;
	r->open = 0;
	r->start = -1;
	r->file_at = r->data + start;
	if (read_at(r->fd, r->file_at, head, 9) != 9 || memcmp(head, "zlb\x1a", 4)) {
		say(err, "The installer is incomplete or damaged");
		return 0;
	}
	r->file_at += 4;
	if (packed) {
		/* LZMA (5 bytes of settings, always 0x5d first) or LZMA2 (1 byte, up to 40). */
		int two = head[4] <= 40;
		if (!two && head[4] != 0x5d) {
			say(err, "installer: unknown compression");
			return 0;
		}
		if (!start_lzma(&r->z, two, head + 4)) {
			say(err, "Out of memory");
			return 0;
		}
		r->open = 1;
		r->file_at += two ? 1 : 5;
	}
	r->packed = packed;
	r->start = start;
	r->at = 0;
	return 1;
}

/* The next [len] bytes of the stream, all of them, or 0. */
static int pull(struct rdx_inno *r, uint8_t *out, size_t len, char *err)
{
	r->at += (int64_t)len;
	if (!r->packed) {
		if (read_at(r->fd, r->file_at, out, len) != (int64_t)len)
			goto cut;
		r->file_at += (int64_t)len;
		return 1;
	}
	r->z.next_out = out;
	r->z.avail_out = len;
	while (r->z.avail_out) {
		if (!r->z.avail_in) {
			int64_t n = read_at(r->fd, r->file_at, r->in, IN_SIZE);
			if (n <= 0)
				goto cut;
			r->file_at += n;
			r->z.next_in = r->in;
			r->z.avail_in = (size_t)n;
		}
		lzma_ret rc = lzma_code(&r->z, LZMA_RUN);
		if (rc != LZMA_OK && !(rc == LZMA_STREAM_END && !r->z.avail_out))
			goto cut;
	}
	return 1;
cut:
	say(err, "The installer is incomplete or damaged");
	return 0;
}

/* Programs are stored with the targets of their jumps (E8, E9) counted from the
 * start of the file, which packs better: this counts them from the jump again.
 * Jumps across a multiple of 64 KB were left alone. */
static int pull_calls(struct rdx_inno *r, uint8_t *out, size_t len, int64_t left, char *err)
{
	while (len) {
		if (r->ready_at < r->ready_n) {
			*out++ = r->ready[r->ready_at++];
			len--;
			left--;
			continue;
		}
		uint8_t *q = r->ready;
		if (!pull(r, q, 1, err))
			return 0;
		r->ready_at = 0;
		r->ready_n = 1;
		uint32_t room = 0x10000 - r->done % 0x10000;
		r->done++;
		if ((q[0] != 0xE8 && q[0] != 0xE9) || room < 5 || left < 5)
			continue;
		if (!pull(r, q + 1, 4, err))
			return 0;
		r->ready_n = 5;
		r->done += 4;
		if (q[4] != 0 && q[4] != 0xFF)
			continue;
		uint32_t to = (q[1] | q[2] << 8 | (uint32_t)q[3] << 16) - (r->done & 0xFFFFFF);
		q[1] = (uint8_t)to;
		q[2] = (uint8_t)(to >> 8);
		q[3] = (uint8_t)(to >> 16);
		if (to & 0x800000)
			q[4] = (uint8_t)~q[4];
	}
	return 1;
}

static int read_file(struct rdx_inno *r, uint8_t *out, size_t len, char *err)
{
	if (!(r->now->flags & CALLS ? pull_calls(r, out, len, r->left, err) : pull(r, out, len, err)))
		return 0;
	sha_add(&r->sha, out, len);
	r->left -= (int64_t)len;
	if (r->left == 0 && !r->checked) {
		r->checked = 1;
		if (!sha_is(&r->sha, r->now->sha)) {
			say(err, "The installer is damaged: a file is not the one it was made with");
			return 0;
		}
	}
	return 1;
}

/* What is left of the last file, or a file that is not the game's: thrown away. */
static int skip(struct rdx_inno *r, int64_t n, int file, char *err)
{
	uint8_t junk[16384];
	while (n > 0) {
		size_t k = n < (int64_t)sizeof(junk) ? (size_t)n : sizeof(junk);
		if (!(file ? read_file(r, junk, k, err) : pull(r, junk, k, err)))
			return 0;
		n -= (int64_t)k;
	}
	return 1;
}

/* The next name of the file being read that is in the game's folder. */
static const char *next_name(struct rdx_inno *r)
{
	while (r->alias) {
		struct name *n = &r->names[r->alias - 1];
		r->alias = n->next;
		if (n->path)
			return n->path;
	}
	return NULL;
}

int rdx_inno_next(struct rdx_inno *r, const char **name, int64_t *size, int *encrypted, char *err)
{
	*encrypted = r->locked;
	if (r->locked) {
		*name = "";
		*size = -1;
		return 1;
	}
	if (r->now && !r->from_kept && !skip(r, r->left, 1, err))
		return -1;
	if (r->now && (*name = next_name(r))) {
		r->from_kept = 1;
		r->left = *size = r->now->size;
		r->out = 0;
		return 1;
	}
	for (;;) {
		free(r->kept);
		r->kept = NULL;
		r->from_kept = 0;
		r->now = NULL;
		if (r->index == r->count)
			return 0;
		struct place *p = &r->places[r->index++];
		if (r->start != p->start || r->packed != !!(p->flags & PACKED) || p->from < r->at)
			if (!open_stream(r, p->start, !!(p->flags & PACKED), err))
				return -1;
		if (!skip(r, p->from - r->at, 0, err))
			return -1;
		r->now = p;
		r->alias = p->first;
		r->left = p->size;
		r->out = 0;
		r->checked = 0;
		r->ready_at = r->ready_n = 0;
		r->done = 0;
		sha_start(&r->sha);
		*name = next_name(r);
		if (!*name) {
			if (!skip(r, r->left, 1, err))
				return -1;
			continue;
		}
		*size = p->size;
		uint32_t rest = r->alias;
		while (rest && !r->names[rest - 1].path)
			rest = r->names[rest - 1].next;
		if (rest) {
			/* Another name for the same bytes: they pass only once. */
			if (p->size > MAX_TWICE || !(r->kept = malloc((size_t)p->size + 1))) {
				say(err, "installer: a big file with two names");
				return -1;
			}
			if (p->size && !read_file(r, r->kept, (size_t)p->size, err))
				return -1;
			r->from_kept = 1;
			r->left = p->size;
		}
		return 1;
	}
}

int64_t rdx_inno_read(struct rdx_inno *r, void *buf, size_t len, char *err)
{
	if (!r->now || r->locked)
		return 0;
	size_t n = r->left < (int64_t)len ? (size_t)r->left : len;
	if (!n)
		return 0;
	if (r->from_kept) {
		memcpy(buf, r->kept + r->out, n);
		r->left -= (int64_t)n;
	} else if (!read_file(r, buf, n, err)) {
		return -1;
	}
	r->out += (int64_t)n;
	return (int64_t)n;
}

int64_t rdx_inno_position(struct rdx_inno *r)
{
	return r->file_at;
}

void rdx_inno_close(struct rdx_inno *r)
{
	if (!r)
		return;
	if (r->open)
		lzma_end(&r->z);
	for (uint32_t i = 0; i < r->named; i++)
		free(r->names[i].path);
	free(r->names);
	free(r->places);
	free(r->kept);
	free(r->in);
	free(r);
}
