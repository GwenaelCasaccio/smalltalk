/* Wire de base (st/kernel/88-wire.st) : le sous-ensemble que l'assistant du FFI lit et écrit.
 *
 * Octet de type, puis :
 *   0 nil, 1 true, 2 false,
 *   3 entier (zigzag sur 6 bits puis LEB128 : un SmallInteger de la VM, |n| < 2^62),
 *   4 chaîne, 5 symbole, 8 octets (longueur LEB128 puis les octets),
 *   6 tableau (nombre LEB128 puis les valeurs),
 *   7 caractère (point de code LEB128, au plus 0x10FFFF),
 *   9 flottant (longueur puis son écriture, au plus 64 octets),
 *  10 grand entier (LEB128 de 2 × taille + signe, magnitude petit-boutiste ; ici : seulement ce
 *     qui tient sur 64 bits),
 *  11 fraction (numérateur, dénominateur > 1, premiers entre eux ; ici : sur 64 bits).
 * Trames : longueur sur 4 octets gros-boutiste, puis le contenu (au plus WIRE_FRAME_LIMIT).
 *
 * Le décodage est borné comme celui de la VM (octets non fiables) : profondeur 64, 100 000
 * valeurs, chaque taille lue au plus ce qui reste ; toute erreur rend -1 et un message, jamais un
 * accès hors du texte. */
#ifndef ST_FFI_WIRE_H
#define ST_FFI_WIRE_H

#include <stddef.h>
#include <stdint.h>

#define WIRE_MAX_DEPTH 64
#define WIRE_MAX_VALUES 100000
#define WIRE_FRAME_LIMIT 262144

enum {
  WV_NIL,
  WV_TRUE,
  WV_FALSE,
  WV_INT,
  WV_STR,
  WV_SYM,
  WV_ARR,
  WV_CHAR,
  WV_BYTES,
  WV_FLOAT,
  WV_FRAC
};

typedef struct wval {
  int type;
  int64_t i;           /* WV_INT, WV_CHAR, numérateur de WV_FRAC */
  int64_t den;         /* WV_FRAC */
  double f;            /* WV_FLOAT */
  char *s;             /* WV_STR, WV_SYM, WV_BYTES : terminé par un 0 (en plus de len) */
  size_t len;
  struct wval *items;  /* WV_ARR */
  size_t n;
} wval;

/* mémoire d'un message, rendue d'un coup */
typedef struct wchunk wchunk;
typedef struct {
  wchunk *chunks;
} warena;

void warena_init(warena *a);
void *warena_alloc(warena *a, size_t n);
void warena_free(warena *a);

/* décode len octets en *out ; 0, ou -1 et err (message) */
int wire_decode(const uint8_t *p, size_t len, warena *a, wval *out, char *err, size_t errlen);

/* tampon d'encodage */
typedef struct {
  uint8_t *p;
  size_t len, cap;
  int failed; /* mémoire épuisée */
} wbuf;

void wbuf_init(wbuf *b);
void wbuf_free(wbuf *b);
void wbuf_reset(wbuf *b);
void wire_nil(wbuf *b);
void wire_bool(wbuf *b, int v);
void wire_int(wbuf *b, int64_t v);
void wire_uint(wbuf *b, uint64_t v);
void wire_double(wbuf *b, double v);
void wire_str(wbuf *b, const char *s);
void wire_strn(wbuf *b, const char *s, size_t n);
void wire_sym(wbuf *b, const char *s);
void wire_bytes(wbuf *b, const uint8_t *p, size_t n);
void wire_array(wbuf *b, size_t n); /* puis les n valeurs */
void wire_value(wbuf *b, const wval *v);
/* octets déjà encodés (une valeur écrite dans un autre tampon) */
void wire_raw(wbuf *b, const wbuf *encoded);

/* égalité de structure (le fuzz : décodé, réencodé, redécodé) */
int wval_equal(const wval *a, const wval *b);

/* trames sur un descripteur : 1 trame lue (*len octets, dans buf de WIRE_FRAME_LIMIT octets),
 * 0 à la fin, -1 si invalide ou coupée ; écriture : 0 ou -1 */
int wire_read_frame(int fd, uint8_t *buf, size_t *len);
int wire_write_frame(int fd, const uint8_t *p, size_t len);

#endif
