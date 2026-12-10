/* Wire de base : lecture bornée, écriture, trames (voir wire.h). */
#include "wire.h"

#include <errno.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* --- mémoire d'un message */

struct wchunk {
  wchunk *next;
  size_t used, size;
  _Alignas(16) unsigned char data[];
};

void warena_init(warena *a) { a->chunks = NULL; }

void *warena_alloc(warena *a, size_t n) {
  n = (n + 15) & ~(size_t)15;
  if (n == 0) n = 16;
  wchunk *c = a->chunks;
  if (c == NULL || c->size - c->used < n) {
    size_t size = n > 65536 ? n : 65536;
    c = malloc(sizeof(wchunk) + size);
    if (c == NULL) return NULL;
    c->next = a->chunks;
    c->used = 0;
    c->size = size;
    a->chunks = c;
  }
  void *p = c->data + c->used;
  c->used += n;
  memset(p, 0, n);
  return p;
}

void warena_free(warena *a) {
  wchunk *c = a->chunks;
  while (c != NULL) {
    wchunk *n = c->next;
    free(c);
    c = n;
  }
  a->chunks = NULL;
}

/* --- lecture */

typedef struct {
  const uint8_t *p;
  size_t len, pos;
  long count;
  warena *a;
  char *err;
  size_t errlen;
} reader;

static int fail(reader *r, const char *msg) {
  snprintf(r->err, r->errlen, "wire: %s", msg);
  return -1;
}

static int rd_byte(reader *r, unsigned *b) {
  if (r->pos >= r->len) return fail(r, "truncated");
  *b = r->p[r->pos++];
  return 0;
}

/* LEB128 d'une taille : 5 octets au plus (comme WireReader>>varint) */
static int rd_varint(reader *r, uint64_t *out) {
  uint64_t n = 0;
  unsigned b;
  for (int k = 0;; k++) {
    if (k >= 5) return fail(r, "integer too long");
    if (rd_byte(r, &b)) return -1;
    n |= (uint64_t)(b & 127) << (7 * k);
    if (b < 128) break;
  }
  *out = n;
  return 0;
}

/* entier en zigzag : premier octet = 6 bits et le signe, puis au plus 8 octets LEB128 */
static int rd_zigzag(reader *r, int64_t *out) {
  unsigned f, b;
  if (rd_byte(r, &f)) return -1;
  uint64_t u = (f & 127) >> 1;
  if (f >= 128) {
    uint64_t n = 0;
    for (int k = 0;; k++) {
      if (k >= 8) return fail(r, "integer too long");
      if (rd_byte(r, &b)) return -1;
      n |= (uint64_t)(b & 127) << (7 * k);
      if (b < 128) break;
    }
    /* 8 × 7 = 56 bits au plus : u + n × 64 < 2^62 */
    u += n << 6;
  }
  *out = (f & 1) ? -(int64_t)u - 1 : (int64_t)u;
  return 0;
}

static int rd_bytes(reader *r, size_t n, char **out) {
  if (n > r->len - r->pos) return fail(r, "truncated");
  char *s = warena_alloc(r->a, n + 1);
  if (s == NULL) return fail(r, "out of memory");
  memcpy(s, r->p + r->pos, n);
  s[n] = 0;
  r->pos += n;
  *out = s;
  return 0;
}

static uint64_t gcd64(uint64_t a, uint64_t b) {
  while (b != 0) {
    uint64_t t = a % b;
    a = b;
    b = t;
  }
  return a;
}

static int rd_value(reader *r, wval *v, int depth) {
  unsigned t;
  uint64_t n;
  if (depth > WIRE_MAX_DEPTH) return fail(r, "too deep");
  if (++r->count > WIRE_MAX_VALUES) return fail(r, "too many values");
  if (rd_byte(r, &t)) return -1;
  memset(v, 0, sizeof *v);
  switch (t) {
  case 0: v->type = WV_NIL; return 0;
  case 1: v->type = WV_TRUE; return 0;
  case 2: v->type = WV_FALSE; return 0;
  case 3: v->type = WV_INT; return rd_zigzag(r, &v->i);
  case 4:
  case 5:
  case 8:
    v->type = t == 4 ? WV_STR : t == 5 ? WV_SYM : WV_BYTES;
    if (rd_varint(r, &n)) return -1;
    if (n > r->len - r->pos) return fail(r, "truncated");
    v->len = (size_t)n;
    return rd_bytes(r, v->len, &v->s);
  case 7:
    v->type = WV_CHAR;
    if (rd_varint(r, &n)) return -1;
    if (n > 0x10FFFF) return fail(r, "bad character");
    v->i = (int64_t)n;
    return 0;
  case 9: {
    char *s, *end;
    v->type = WV_FLOAT;
    if (rd_varint(r, &n)) return -1;
    if (n == 0 || n > 64) return fail(r, "invalid float");
    if (rd_bytes(r, (size_t)n, &s)) return -1;
    for (size_t k = 0; k < n; k++)
      /* comme la VM (Rust) : ni blancs, ni hexadécimal, ni nan(…) */
      if (s[k] == 0 || s[k] == ' ' || s[k] == '\t' || s[k] == '\n' || s[k] == '\r' || s[k] == '\f' || s[k] == '\v' ||
          s[k] == 'x' || s[k] == 'X' || s[k] == '(' || s[k] == 'p' || s[k] == 'P')
        return fail(r, "invalid float");
    errno = 0;
    v->f = strtod(s, &end);
    if (end != s + n) return fail(r, "invalid float");
    return 0;
  }
  case 10: {
    /* grand entier : seulement ce qui tient sur 64 bits */
    uint64_t m = 0;
    unsigned b;
    v->type = WV_INT;
    if (rd_varint(r, &n)) return -1;
    size_t k = (size_t)(n / 2);
    if (k > 32768) return fail(r, "integer too large");
    if (k > r->len - r->pos) return fail(r, "truncated");
    for (size_t j = 0; j < k; j++) {
      if (rd_byte(r, &b)) return -1;
      if (j >= 8) {
        if (b != 0) return fail(r, "integer too large for the assistant");
      } else {
        m |= (uint64_t)b << (8 * j);
      }
    }
    if (n & 1) {
      if (m > (uint64_t)INT64_MAX + 1) return fail(r, "integer too large for the assistant");
      v->i = m == (uint64_t)INT64_MAX + 1 ? INT64_MIN : -(int64_t)m;
    } else {
      if (m > (uint64_t)INT64_MAX) return fail(r, "integer too large for the assistant");
      v->i = (int64_t)m;
    }
    return 0;
  }
  case 11: {
    wval num, den;
    v->type = WV_FRAC;
    if (rd_value(r, &num, depth + 1)) return -1;
    if (rd_value(r, &den, depth + 1)) return -1;
    if (num.type != WV_INT || den.type != WV_INT || den.i <= 1) return fail(r, "invalid fraction");
    uint64_t an = num.i < 0 ? (uint64_t)0 - (uint64_t)num.i : (uint64_t)num.i;
    if (gcd64(an, (uint64_t)den.i) != 1) return fail(r, "invalid fraction");
    v->i = num.i;
    v->den = den.i;
    return 0;
  }
  case 6:
    v->type = WV_ARR;
    if (rd_varint(r, &n)) return -1;
    if (n > r->len - r->pos) return fail(r, "array too long");
    v->n = (size_t)n;
    if (n > 0) {
      v->items = warena_alloc(r->a, sizeof(wval) * (size_t)n);
      if (v->items == NULL) return fail(r, "out of memory");
    }
    for (size_t k = 0; k < v->n; k++)
      if (rd_value(r, &v->items[k], depth + 1)) return -1;
    return 0;
  default: {
    char msg[40];
    snprintf(msg, sizeof msg, "unknown type %u", t);
    return fail(r, msg);
  }
  }
}

int wire_decode(const uint8_t *p, size_t len, warena *a, wval *out, char *err, size_t errlen) {
  reader r = {p, len, 0, 0, a, err, errlen};
  if (rd_value(&r, out, 0)) return -1;
  if (r.pos != len) return fail(&r, "trailing bytes");
  return 0;
}

/* --- écriture */

void wbuf_init(wbuf *b) {
  b->p = NULL;
  b->len = b->cap = 0;
  b->failed = 0;
}
void wbuf_free(wbuf *b) {
  free(b->p);
  wbuf_init(b);
}
void wbuf_reset(wbuf *b) {
  b->len = 0;
  b->failed = 0;
}

static void put(wbuf *b, const void *p, size_t n) {
  if (b->failed) return;
  if (b->len + n > b->cap) {
    size_t c = b->cap ? b->cap : 256;
    while (c < b->len + n) c *= 2;
    uint8_t *q = realloc(b->p, c);
    if (q == NULL) {
      b->failed = 1;
      return;
    }
    b->p = q;
    b->cap = c;
  }
  memcpy(b->p + b->len, p, n);
  b->len += n;
}

static void put_byte(wbuf *b, unsigned v) {
  uint8_t c = (uint8_t)v;
  put(b, &c, 1);
}

static void put_varint(wbuf *b, uint64_t v) {
  while (v >= 128) {
    put_byte(b, (unsigned)(v & 127) | 128);
    v >>= 7;
  }
  put_byte(b, (unsigned)v);
}

void wire_nil(wbuf *b) { put_byte(b, 0); }
void wire_bool(wbuf *b, int v) { put_byte(b, v ? 1 : 2); }

/* grand entier (type 10) : magnitude petit-boutiste, sans octet nul de poids fort */
static void put_large(wbuf *b, uint64_t m, int negative) {
  unsigned k = 0;
  uint64_t t = m;
  while (t != 0) {
    k++;
    t >>= 8;
  }
  put_byte(b, 10);
  put_varint(b, (uint64_t)k * 2 + (negative ? 1 : 0));
  for (unsigned j = 0; j < k; j++) put_byte(b, (unsigned)(m >> (8 * j)) & 255);
}

#define SMALL_MAX ((int64_t)1 << 62)

void wire_int(wbuf *b, int64_t v) {
  if (v >= SMALL_MAX || v < -SMALL_MAX) {
    uint64_t m = v < 0 ? (uint64_t)0 - (uint64_t)v : (uint64_t)v;
    put_large(b, m, v < 0);
    return;
  }
  uint64_t u = v < 0 ? (uint64_t)(-(v + 1)) : (uint64_t)v;
  unsigned first = (unsigned)(u & 63) * 2 + (v < 0 ? 1 : 0);
  uint64_t rest = u >> 6;
  put_byte(b, 3);
  if (rest == 0) {
    put_byte(b, first);
    return;
  }
  put_byte(b, first + 128);
  put_varint(b, rest);
}

void wire_uint(wbuf *b, uint64_t v) {
  if (v > (uint64_t)INT64_MAX) {
    put_large(b, v, 0);
    return;
  }
  wire_int(b, (int64_t)v);
}

/* l'écriture la plus courte qui se relit à l'identique ; NaN, inf, -inf comme la VM */
void wire_double(wbuf *b, double v) {
  char s[64];
  if (isnan(v)) {
    snprintf(s, sizeof s, "NaN");
  } else if (isinf(v)) {
    snprintf(s, sizeof s, v < 0 ? "-inf" : "inf");
  } else {
    for (int prec = 1; prec <= 17; prec++) {
      snprintf(s, sizeof s, "%.*g", prec, v);
      if (strtod(s, NULL) == v) break;
    }
  }
  put_byte(b, 9);
  put_varint(b, strlen(s));
  put(b, s, strlen(s));
}

void wire_strn(wbuf *b, const char *s, size_t n) {
  put_byte(b, 4);
  put_varint(b, n);
  put(b, s, n);
}
void wire_str(wbuf *b, const char *s) { wire_strn(b, s, strlen(s)); }
void wire_sym(wbuf *b, const char *s) {
  put_byte(b, 5);
  put_varint(b, strlen(s));
  put(b, s, strlen(s));
}
void wire_bytes(wbuf *b, const uint8_t *p, size_t n) {
  put_byte(b, 8);
  put_varint(b, n);
  put(b, p, n);
}
void wire_array(wbuf *b, size_t n) {
  put_byte(b, 6);
  put_varint(b, n);
}

void wire_value(wbuf *b, const wval *v) {
  switch (v->type) {
  case WV_NIL: wire_nil(b); break;
  case WV_TRUE: wire_bool(b, 1); break;
  case WV_FALSE: wire_bool(b, 0); break;
  case WV_INT: wire_int(b, v->i); break;
  case WV_STR: wire_strn(b, v->s, v->len); break;
  case WV_SYM:
    put_byte(b, 5);
    put_varint(b, v->len);
    put(b, v->s, v->len);
    break;
  case WV_BYTES: wire_bytes(b, (const uint8_t *)v->s, v->len); break;
  case WV_CHAR:
    put_byte(b, 7);
    put_varint(b, (uint64_t)v->i);
    break;
  case WV_FLOAT: wire_double(b, v->f); break;
  case WV_FRAC:
    put_byte(b, 11);
    wire_int(b, v->i);
    wire_int(b, v->den);
    break;
  case WV_ARR:
    wire_array(b, v->n);
    for (size_t k = 0; k < v->n; k++) wire_value(b, &v->items[k]);
    break;
  }
}

void wire_raw(wbuf *b, const wbuf *encoded) {
  if (encoded->failed) {
    b->failed = 1;
    return;
  }
  put(b, encoded->p, encoded->len);
}

int wval_equal(const wval *a, const wval *b) {
  if (a->type != b->type) return 0;
  switch (a->type) {
  case WV_INT:
  case WV_CHAR: return a->i == b->i;
  case WV_FRAC: return a->i == b->i && a->den == b->den;
  case WV_FLOAT: return (isnan(a->f) && isnan(b->f)) || memcmp(&a->f, &b->f, sizeof a->f) == 0;
  case WV_STR:
  case WV_SYM:
  case WV_BYTES: return a->len == b->len && memcmp(a->s, b->s, a->len) == 0;
  case WV_ARR:
    if (a->n != b->n) return 0;
    for (size_t k = 0; k < a->n; k++)
      if (!wval_equal(&a->items[k], &b->items[k])) return 0;
    return 1;
  default: return 1;
  }
}

/* --- trames */

/* n octets lus ; 0 à la fin avant le premier, -1 si coupé ou erreur */
static int read_full(int fd, uint8_t *p, size_t n) {
  size_t got = 0;
  while (got < n) {
    ssize_t k = read(fd, p + got, n - got);
    if (k < 0 && errno == EINTR) continue;
    if (k <= 0) return got == 0 && k == 0 ? 0 : -1;
    got += (size_t)k;
  }
  return 1;
}

int wire_read_frame(int fd, uint8_t *buf, size_t *len) {
  uint8_t h[4];
  int r = read_full(fd, h, 4);
  if (r <= 0) return r;
  size_t n = ((size_t)h[0] << 24) | ((size_t)h[1] << 16) | ((size_t)h[2] << 8) | h[3];
  if (n > WIRE_FRAME_LIMIT) return -1;
  if (n > 0 && read_full(fd, buf, n) != 1) return -1;
  *len = n;
  return 1;
}

static int write_full(int fd, const uint8_t *p, size_t n) {
  while (n > 0) {
    ssize_t k = write(fd, p, n);
    if (k < 0 && errno == EINTR) continue;
    if (k <= 0) return -1;
    p += k;
    n -= (size_t)k;
  }
  return 0;
}

int wire_write_frame(int fd, const uint8_t *p, size_t len) {
  if (len > WIRE_FRAME_LIMIT) return -1;
  uint8_t h[4] = {(uint8_t)(len >> 24), (uint8_t)(len >> 16), (uint8_t)(len >> 8), (uint8_t)len};
  if (write_full(fd, h, 4)) return -1;
  return write_full(fd, p, len);
}
