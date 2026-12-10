/* Fuzz du décodeur Wire de l'assistant (libFuzzer : make fuzz, puis ./fuzz-wire -max_total_time=60).
 * Tout texte : le décodeur rend une valeur ou une erreur, sans lire hors du texte (ASan) ; une valeur
 * lue se réencode et se relit à l'identique. */
#include <stdint.h>
#include <stdlib.h>

#include "wire.h"

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  warena a, a2;
  wval v, v2;
  wbuf b;
  char err[128];
  warena_init(&a);
  if (wire_decode(data, size, &a, &v, err, sizeof err) == 0) {
    wbuf_init(&b);
    wire_value(&b, &v);
    warena_init(&a2);
    if (b.failed || wire_decode(b.p, b.len, &a2, &v2, err, sizeof err) != 0 || !wval_equal(&v, &v2)) abort();
    warena_free(&a2);
    wbuf_free(&b);
  }
  warena_free(&a);
  return 0;
}
