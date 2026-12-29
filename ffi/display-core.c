/* Cœur de l'assistant d'affichage (display-core.h) : protocole et image, sans fenêtre. */
#include "display-core.h"

#include "wire.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define IN_FD 0
#define OUT_FD 1

uint8_t *display_image;
int display_iw, display_ih, display_scale = 1;
int display_headless;
static int opened;
static uint8_t frame[WIRE_FRAME_LIMIT];

/* Fenêtre soulevée (glissé au pixel près) : une copie de ses pixels, dessinée par l'assistant au-dessus
 * de l'image à chaque mouvement de la souris, sans aller-retour avec la VM. Ce qu'elle recouvre est
 * gardé (under) et remis avant tout message qui lit ou change l'image : l'image et son empreinte
 * restent celles de la VM, qui peint pendant ce temps le bureau sans la fenêtre. */
static uint8_t *lift_px, *lift_under;
static int lift_on, lift_drawn;
static int64_t lift_w, lift_h, lift_x0, lift_y0, lift_x, lift_y, grab_x, grab_y;
/* zone transparente de la fenêtre soulevée (version 10), relative à elle : on y voit l'image dessous */
static int64_t hole_x, hole_y, hole_w, hole_h;
static int64_t press_x, press_y;

static void present(void);

/* Bande décalée (défilement au pixel près, version 3) : le contenu du rectangle montré décalé de dy
 * pixels (la bande découverte répète la rangée du bord), par-dessus l'image, sans aller-retour ; comme
 * la fenêtre soulevée, ce qu'elle recouvre est gardé et remis avant tout message qui lit ou change
 * l'image. */
static uint8_t *nudge_under;
static int nudge_on, nudge_drawn;
static int64_t nudge_x, nudge_y, nudge_w, nudge_h, nudge_dy;
int display_vm_version = 1;
int64_t display_caret[4];
const char *const display_cursor_names[9] = {"arrow", "text", "hand", "resize", "resizeH", "resizeV", "move", "wait", "forbidden"};

/* rangées [r0, r1) du rectangle soulevé à sa place courante, coupées à l'image ; save : garde
 * d'abord ce qu'elles recouvrent ; restore : remet ce qui était dessous */
static void lift_rows(int save, int restore) {
  for (int64_t r = 0; r < lift_h; r++) {
    int64_t yy = lift_y + r;
    if (yy < 0 || yy >= display_ih) continue;
    int64_t l = lift_x < 0 ? 0 : lift_x, rr = lift_x + lift_w > display_iw ? display_iw : lift_x + lift_w;
    if (l >= rr) continue;
    uint8_t *img = display_image + ((size_t)yy * display_iw + (size_t)l) * 4;
    size_t off = ((size_t)r * lift_w + (size_t)(l - lift_x)) * 4, n = (size_t)(rr - l) * 4;
    if (restore) {
      memcpy(img, lift_under + off, n);
      continue;
    }
    if (save) memcpy(lift_under + off, img, n);
    if (hole_w > 0 && r >= hole_y && r < hole_y + hole_h) {
      /* la rangée en deux morceaux autour de la zone transparente (colonnes relatives au soulevé) */
      int64_t a = l - lift_x, e = rr - lift_x, h0 = hole_x, h1 = hole_x + hole_w;
      if (a < h0) memcpy(img, lift_px + off, (size_t)((h0 < e ? h0 : e) - a) * 4);
      if (e > h1) {
        int64_t b = h1 > a ? h1 : a;
        memcpy(img + (size_t)(b - a) * 4, lift_px + off + (size_t)(b - a) * 4, (size_t)(e - b) * 4);
      }
      continue;
    }
    memcpy(img, lift_px + off, n);
  }
}

/* rectangle de la bande coupé à l'image : [l, r) × [t, b) ; faux s'il est vide */
static int nudge_clip(int64_t *l, int64_t *t, int64_t *r, int64_t *b) {
  *l = nudge_x < 0 ? 0 : nudge_x, *t = nudge_y < 0 ? 0 : nudge_y;
  *r = nudge_x + nudge_w > display_iw ? display_iw : nudge_x + nudge_w;
  *b = nudge_y + nudge_h > display_ih ? display_ih : nudge_y + nudge_h;
  return *l < *r && *t < *b;
}

static void nudge_undraw(void) {
  int64_t l, t, r, b;
  if (display_target == 0 && nudge_on && nudge_drawn && nudge_clip(&l, &t, &r, &b))
    for (int64_t y = t; y < b; y++)
      memcpy(display_image + ((size_t)y * display_iw + (size_t)l) * 4, nudge_under + ((size_t)(y - t) * nudge_w) * 4, (size_t)(r - l) * 4);
  nudge_drawn = 0;
}

static void nudge_draw(void) {
  int64_t l, t, r, b;
  if (display_target != 0 || !nudge_on || nudge_drawn || !display_image || !nudge_clip(&l, &t, &r, &b)) return;
  size_t n = (size_t)(r - l) * 4;
  for (int64_t y = t; y < b; y++) memcpy(nudge_under + ((size_t)(y - t) * nudge_w) * 4, display_image + ((size_t)y * display_iw + (size_t)l) * 4, n);
  for (int64_t y = t; y < b; y++) {
    int64_t sy = y - nudge_dy;
    if (sy < t) sy = t;
    if (sy >= b) sy = b - 1;
    memcpy(display_image + ((size_t)y * display_iw + (size_t)l) * 4, nudge_under + ((size_t)(sy - t) * nudge_w) * 4, n);
  }
  nudge_drawn = 1;
}

static void nudge_end(void) {
  nudge_undraw();
  free(nudge_under);
  nudge_under = NULL;
  nudge_on = 0;
}

/* décale le contenu montré du rectangle de dy pixels (dy nul : fin) */
static void nudge_begin(int64_t x, int64_t y, int64_t w, int64_t h, int64_t dy) {
  nudge_end();
  if (!display_image || dy == 0 || w <= 0 || h <= 0 || w > DISPLAY_MAX_SIDE || h > DISPLAY_MAX_SIDE || dy < -h || dy > h) return;
  nudge_under = calloc((size_t)w * (size_t)h, 4);
  if (!nudge_under) return;
  nudge_x = x, nudge_y = y, nudge_w = w, nudge_h = h, nudge_dy = dy;
  nudge_on = 1;
}

static void lift_undraw(void) {
  if (display_target != 0) return;
  if (lift_on && lift_drawn) lift_rows(0, 1);
  lift_drawn = 0;
}

static void lift_draw(void) {
  if (display_target != 0 || !lift_on || lift_drawn || !display_image) return;
  lift_rows(1, 0);
  lift_drawn = 1;
}

/* les calques de l'assistant (bande décalée, puis fenêtre soulevée au-dessus) retirés, puis remis */
static void overlays_undraw(void) {
  lift_undraw();
  nudge_undraw();
}

static void overlays_draw(void) {
  nudge_draw();
  lift_draw();
}

static void lift_end(void) {
  lift_undraw();
  free(lift_px);
  free(lift_under);
  lift_px = lift_under = NULL;
  lift_on = 0;
}

/* soulève le rectangle (pixels de l'image) ; le point saisi est le dernier appui de bouton, ou
 * (gx, gy) si la VM le donne (tests) */
static void lift_begin(int64_t x, int64_t y, int64_t w, int64_t h, int has_grab, int64_t gx, int64_t gy) {
  lift_end();
  if (!display_image || w <= 0 || h <= 0 || w > DISPLAY_MAX_SIDE || h > DISPLAY_MAX_SIDE) return;
  lift_px = calloc((size_t)w * (size_t)h, 4);
  lift_under = calloc((size_t)w * (size_t)h, 4);
  if (!lift_px || !lift_under) {
    lift_end();
    return;
  }
  lift_w = w, lift_h = h, lift_x0 = lift_x = x, lift_y0 = lift_y = y;
  hole_x = hole_y = hole_w = hole_h = 0;
  grab_x = has_grab ? gx : press_x, grab_y = has_grab ? gy : press_y;
  for (int64_t r = 0; r < h; r++) {
    int64_t yy = y + r;
    if (yy < 0 || yy >= display_ih) continue;
    int64_t l = x < 0 ? 0 : x, rr = x + w > display_iw ? display_iw : x + w;
    if (l >= rr) continue;
    memcpy(lift_px + ((size_t)r * w + (size_t)(l - x)) * 4, display_image + ((size_t)yy * display_iw + (size_t)l) * 4,
           (size_t)(rr - l) * 4);
  }
  lift_on = 1;
  lift_draw();
}

/* le pointeur est en (x, y) : la fenêtre soulevée le suit, et l'écran est mis à jour tout de suite */
static void lift_pointer(int64_t x, int64_t y) {
  if (!lift_on) return;
  int64_t nx = lift_x0 + (x - grab_x), ny = lift_y0 + (y - grab_y);
  if (nx == lift_x && ny == lift_y) return;
  lift_undraw();
  lift_x = nx, lift_y = ny;
  lift_draw();
  present();
}

/* --- envoi d'un message */

/* fenêtres du système (version 7) : 0 = la fenêtre principale (display_image) ; les autres, ouvertes
 * par la VM ({#openWindow. id. titre. l. h}), gardent leur image ici quand elles ne sont pas la cible
 * des messages de dessin ({#target. id}) */
static struct {
  uint8_t *image;
  int iw, ih, open, scale; /* scale : échelle du moniteur de la fenêtre (0 : celle de la principale) */
} wins[DISPLAY_MAX_WINDOWS];
int display_target;
int display_from;
static int sent_from;

static void write_frame(wbuf *b) {
  if (b->failed || wire_write_frame(OUT_FD, b->p, b->len) != 0) exit(0);
}

/* un événement d'une autre fenêtre que le précédent est précédé de {#from. id} */
static void send_buf(wbuf *b) {
  if (display_from != sent_from) {
    wbuf f;
    wbuf_init(&f);
    wire_array(&f, 2);
    wire_sym(&f, "from");
    wire_int(&f, display_from);
    write_frame(&f);
    wbuf_free(&f);
    sent_from = display_from;
  }
  write_frame(b);
}

/* les messages de dessin vont à la fenêtre id (ouverte, ou 0) */
static void select_target(int id) {
  if (id == display_target) return;
  wins[display_target].image = display_image, wins[display_target].iw = display_iw, wins[display_target].ih = display_ih;
  display_target = id;
  display_image = wins[id].image, display_iw = wins[id].iw, display_ih = wins[id].ih;
}

int display_window_open(int id) { return id == 0 || (id > 0 && id < DISPLAY_MAX_WINDOWS && wins[id].open); }

const uint8_t *display_window_image(int id, int *iw, int *ih) {
  if (id == display_target) {
    *iw = display_iw, *ih = display_ih;
    return display_image;
  }
  *iw = wins[id].iw, *ih = wins[id].ih;
  return wins[id].image;
}

void display_send_event(const char *kind, int n, const int64_t *ints) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, (size_t)n + 1);
  wire_sym(&b, kind);
  for (int i = 0; i < n; i++) wire_int(&b, ints[i]);
  send_buf(&b);
  wbuf_free(&b);
}

/* réglage du système « réduire les animations » (version 9) : envoyé après hello et à chaque
 * changement ; en --headless, ST_DISPLAY_REDUCED_MOTION=1 */
int display_reduced_motion = -1;
static void send_motion(void) {
  int64_t v[1] = {display_reduced_motion > 0};
  if (display_vm_version >= 9) display_send_event("motion", 1, v);
}
void display_send_motion(int reduced) {
  reduced = reduced != 0;
  if (reduced == display_reduced_motion) return;
  display_reduced_motion = reduced;
  send_motion();
}

void display_send_size(void) {
  int64_t v[3] = {display_iw, display_ih, display_scale};
  display_send_event("size", 3, v);
}

void display_send_key(const char *name, int64_t codepoint, int mods, int down) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 5);
  wire_sym(&b, "key");
  wire_str(&b, name ? name : "");
  wire_int(&b, codepoint);
  wire_int(&b, mods);
  wire_bool(&b, down);
  send_buf(&b);
  wbuf_free(&b);
}

void display_send_mouse(const char *what, int64_t x, int64_t y, int button, int mods) {
  if (strcmp(what, "down") == 0) press_x = x, press_y = y;
  if (strcmp(what, "move") == 0) lift_pointer(x, y);
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 6);
  wire_sym(&b, "mouse");
  wire_sym(&b, what);
  wire_int(&b, x);
  wire_int(&b, y);
  wire_int(&b, button);
  wire_int(&b, mods);
  send_buf(&b);
  wbuf_free(&b);
}

void display_send_focus(int in) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 2);
  wire_sym(&b, "focus");
  wire_bool(&b, in);
  send_buf(&b);
  wbuf_free(&b);
}

/* saisie composée (version 5) : texte en cours de composition (vide : fin) et place du curseur dedans
 * (en caractères), puis texte final */
void display_send_preedit(const char *text, int64_t cursor) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 3);
  wire_sym(&b, "preedit");
  wire_str(&b, text ? text : "");
  wire_int(&b, cursor);
  send_buf(&b);
  wbuf_free(&b);
}

void display_send_commit(const char *text) {
  if (!text || !*text) return;
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 2);
  wire_sym(&b, "commit");
  wire_str(&b, text);
  send_buf(&b);
  wbuf_free(&b);
}

/* fichiers déposés depuis le système (version 6) : chemins, en (x, y) pixels de l'image ; au plus
 * DISPLAY_MAX_DROP chemins de moins de 4096 octets (les autres sont laissés) */
void display_send_drop(int64_t x, int64_t y, int n, const char *const *paths) {
  int k = 0;
  for (int i = 0; i < n && k < DISPLAY_MAX_DROP; i++)
    if (paths[i] && strlen(paths[i]) < 4096) k++;
  if (k == 0) return;
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 4);
  wire_sym(&b, "files");
  wire_int(&b, x);
  wire_int(&b, y);
  wire_array(&b, (size_t)k);
  for (int i = 0, j = 0; i < n && j < k; i++)
    if (paths[i] && strlen(paths[i]) < 4096) wire_str(&b, paths[i]), j++;
  send_buf(&b);
  wbuf_free(&b);
}

void display_send_clipboard(const char *text) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 2);
  wire_sym(&b, "clipboard");
  if (text) wire_str(&b, text);
  else wire_nil(&b);
  send_buf(&b);
  wbuf_free(&b);
}

/* --- l'image de l'écran */

void display_resize_image(int w, int h) {
  if (w < 1) w = 1;
  if (h < 1) h = 1;
  if (w > DISPLAY_MAX_SIDE) w = DISPLAY_MAX_SIDE;
  if (h > DISPLAY_MAX_SIDE) h = DISPLAY_MAX_SIDE;
  if (w == display_iw && h == display_ih && display_image) return;
  if (display_target == 0) {
    lift_end(); /* la VM repeint tout à la nouvelle taille */
    nudge_end();
  }
  uint8_t *n = calloc((size_t)w * (size_t)h, 4);
  if (!n) {
    fprintf(stderr, "st-display: no memory\n");
    exit(1);
  }
  if (display_image) {
    int cw = w < display_iw ? w : display_iw, chh = h < display_ih ? h : display_ih;
    for (int y = 0; y < chh; y++) memcpy(n + (size_t)y * w * 4, display_image + (size_t)y * display_iw * 4, (size_t)cw * 4);
  }
  free(display_image);
  display_image = n;
  display_iw = w;
  display_ih = h;
}

/* une fenêtre du système a changé de taille (dorsal) : son image suit, la VM l'apprend */
/* échelle par moniteur (épique #522, étape 12) : chaque fenêtre du système a la sienne, envoyée
 * dans son événement size */
int display_scale_of(int id) {
  if (id <= 0 || id >= DISPLAY_MAX_WINDOWS || wins[id].scale <= 0) return display_scale;
  return wins[id].scale;
}

void display_resize_window_scaled(int id, int w, int h, int scale) {
  if (!display_window_open(id)) return;
  if (scale >= 1 && scale <= 8) wins[id].scale = scale;
  int old = display_target;
  select_target(id);
  display_resize_image(w, h);
  display_from = id;
  int64_t v[3] = {display_iw, display_ih, display_scale_of(id)};
  display_send_event("size", 3, v);
  select_target(old);
}

void display_resize_window(int id, int w, int h) { display_resize_window_scaled(id, w, h, 0); }

/* copie d'un rectangle reçu, coupé aux bords de l'image */
static void damage(int64_t x, int64_t y, int64_t w, int64_t h, const uint8_t *p, size_t len) {
  if (w <= 0 || h <= 0 || w > DISPLAY_MAX_SIDE || h > DISPLAY_MAX_SIDE || (size_t)(w * h * 4) != len) return;
  for (int64_t r = 0; r < h; r++) {
    int64_t yy = y + r;
    if (yy < 0 || yy >= display_ih) continue;
    int64_t l = x < 0 ? 0 : x, rr = x + w > display_iw ? display_iw : x + w;
    if (l >= rr) continue;
    memcpy(display_image + ((size_t)yy * display_iw + (size_t)l) * 4, p + ((size_t)r * w + (size_t)(l - x)) * 4, (size_t)(rr - l) * 4);
  }
}

/* déplace le contenu du rectangle de (dx, dy) sans sortir du rectangle (comme Form>>scroll:dx:dy:) ;
 * la bande découverte garde l'ancien contenu (la VM la redessine). Lignes dans le bon ordre : memmove */
static void scroll(int64_t x, int64_t y, int64_t w, int64_t h, int64_t dx, int64_t dy) {
  const int64_t M = DISPLAY_MAX_SIDE;
  if (w <= 0 || h <= 0 || w > M || h > M || dx < -M || dx > M || dy < -M || dy > M) return;
  /* r = rectangle coupé à l'image ; source = r décalé de (-dx, -dy), coupé à r */
  int64_t rx0 = x < 0 ? 0 : x, ry0 = y < 0 ? 0 : y;
  int64_t rx1 = x + w > display_iw ? display_iw : x + w, ry1 = y + h > display_ih ? display_ih : y + h;
  int64_t sx0 = rx0 - dx > rx0 ? rx0 - dx : rx0, sy0 = ry0 - dy > ry0 ? ry0 - dy : ry0;
  int64_t sx1 = rx1 - dx < rx1 ? rx1 - dx : rx1, sy1 = ry1 - dy < ry1 ? ry1 - dy : ry1;
  if (sx0 >= sx1 || sy0 >= sy1) return;
  size_t n = (size_t)(sx1 - sx0) * 4;
  size_t iw = (size_t)display_iw;
  if (dy > 0)
    for (int64_t r = sy1 - 1; r >= sy0; r--)
      memmove(display_image + ((size_t)(r + dy) * iw + (size_t)(sx0 + dx)) * 4, display_image + ((size_t)r * iw + (size_t)sx0) * 4, n);
  else
    for (int64_t r = sy0; r < sy1; r++)
      memmove(display_image + ((size_t)(r + dy) * iw + (size_t)(sx0 + dx)) * 4, display_image + ((size_t)r * iw + (size_t)sx0) * 4, n);
}

static uint32_t checksum(void) {
  uint32_t h = 2166136261u;
  for (size_t i = 0; i < (size_t)display_iw * display_ih * 4; i++) {
    if (i % 4 == 3) continue; /* l'octet x n'est pas une couleur */
    h = (h ^ display_image[i]) * 16777619u;
  }
  return h;
}

static void present(void) {
  if (!display_headless && opened) backend_present();
}

static const wval *arg(const wval *m, size_t i, int type);
static int64_t int_arg(const wval *m, size_t i, int *ok);

/* --- arbre d'accessibilité (version 8) : nœuds posés et retirés par la VM, par différences ; le
 * dorsal le montre au lecteur d'écran (backend_a11y) */
display_a11y_node display_a11y[DISPLAY_A11Y_MAX];
int display_a11y_count;
int64_t display_a11y_focus;
const char *const display_a11y_roles[DISPLAY_A11Y_ROLES] = {"group", "window", "label", "button", "checkbox", "radio",  "combo",
                                                            "text",  "list",   "item",  "progress", "slider", "tabs", "tab", "menu"};

display_a11y_node *display_a11y_find(int64_t id) {
  for (int i = 0; i < display_a11y_count; i++)
    if (display_a11y[i].id == id) return &display_a11y[i];
  return NULL;
}

static char *a11y_text(const wval *v) {
  if (!v || v->type != WV_STR) return NULL;
  size_t n = v->len > DISPLAY_A11Y_TEXT ? DISPLAY_A11Y_TEXT : v->len;
  char *s = malloc(n + 1);
  if (!s) return NULL;
  memcpy(s, v->s, n);
  s[n] = 0;
  return s;
}

static void a11y_free(display_a11y_node *n) {
  free(n->name);
  free(n->value);
  n->name = n->value = NULL;
}

static void a11y_remove(int64_t id) {
  display_a11y_node *n = display_a11y_find(id);
  if (!n) return;
  a11y_free(n);
  *n = display_a11y[--display_a11y_count];
}

/* {id. parent. rôle. nom. valeur. états. x. y. l. h} ; mal formé : laissé */
static void a11y_set(const wval *v) {
  int ok = 1;
  if (v->type != WV_ARR || v->n != 10) return;
  int64_t id = int_arg(v, 0, &ok), parent = int_arg(v, 1, &ok), flags = int_arg(v, 5, &ok);
  int64_t x = int_arg(v, 6, &ok), y = int_arg(v, 7, &ok), w = int_arg(v, 8, &ok), h = int_arg(v, 9, &ok);
  const wval *role = arg(v, 2, WV_SYM);
  if (!ok || !role || id <= 0) return;
  int r = 0;
  for (int i = 0; i < DISPLAY_A11Y_ROLES; i++)
    if (strcmp(role->s, display_a11y_roles[i]) == 0) r = i;
  display_a11y_node *n = display_a11y_find(id);
  if (!n) {
    if (display_a11y_count >= DISPLAY_A11Y_MAX) return;
    n = &display_a11y[display_a11y_count++];
    memset(n, 0, sizeof *n);
  } else
    a11y_free(n);
  n->id = id, n->parent = parent, n->role = r, n->flags = flags, n->x = x, n->y = y, n->w = w < 0 ? 0 : w, n->h = h < 0 ? 0 : h;
  n->name = a11y_text(&v->items[3]);
  n->value = a11y_text(&v->items[4]);
}

/* --- messages de la VM */

static const wval *arg(const wval *m, size_t i, int type) {
  if (m->type != WV_ARR || i >= m->n || m->items[i].type != type) return NULL;
  return &m->items[i];
}

static int64_t int_arg(const wval *m, size_t i, int *ok) {
  const wval *v = arg(m, i, WV_INT);
  if (!v) {
    *ok = 0;
    return 0;
  }
  return v->i;
}

static void serve(const wval *m) {
  const wval *k = arg(m, 0, WV_SYM);
  int ok = 1;
  if (!k) {
    fprintf(stderr, "st-display: message without a name, ignored\n");
    return;
  }
  const char *s = k->s;
  if (strcmp(s, "hello") == 0) {
    wbuf b;
    wbuf_init(&b);
    wire_array(&b, 3);
    wire_sym(&b, "hello");
    int vm = 1;
    int64_t v = int_arg(m, 1, &vm);
    if (vm) display_vm_version = (int)v;
    wire_int(&b, 10); /* 2 : lift, drop, pointer ; 3 : nudge, shown, molette fine ; 4 : cursor ; 5 : saisie composée ; 6 : fichiers
                         déposés ; 7 : fenêtres du système ; 8 : arbre d'accessibilité ; 9 : réduire les animations ; 10 :
                         liftHole */
    wire_str(&b, "st-display");
    send_buf(&b);
    wbuf_free(&b);
    if (display_reduced_motion < 0) {
      const char *e = getenv("ST_DISPLAY_REDUCED_MOTION");
      display_reduced_motion = display_headless ? (e && strcmp(e, "1") == 0) : 0;
    }
    send_motion();
  } else if (strcmp(s, "open") == 0) {
    const wval *t = arg(m, 1, WV_STR);
    int64_t w = int_arg(m, 2, &ok), h = int_arg(m, 3, &ok);
    if (!ok || !t || w <= 0 || h <= 0 || w > DISPLAY_MAX_SIDE || h > DISPLAY_MAX_SIDE) return;
    if (display_headless) {
      display_scale = 1;
      display_resize_image((int)w, (int)h);
      display_send_size();
    } else if (!opened) {
      opened = 1;
      backend_open(t->s, (int)w, (int)h);
    }
  } else if (strcmp(s, "openWindow") == 0) {
    int64_t id = int_arg(m, 1, &ok), w = int_arg(m, 3, &ok), h = int_arg(m, 4, &ok);
    const wval *t = arg(m, 2, WV_STR);
    if (!ok || !t || id <= 0 || id >= DISPLAY_MAX_WINDOWS || wins[id].open || w <= 0 || h <= 0 || w > DISPLAY_MAX_SIDE ||
        h > DISPLAY_MAX_SIDE)
      return;
    wins[id].open = 1;
    if (display_headless || !opened) {
      display_resize_window((int)id, (int)w, (int)h);
      display_from = 0;
    } else
      backend_open_window((int)id, t->s, (int)w, (int)h);
  } else if (strcmp(s, "closeWindow") == 0) {
    int64_t id = int_arg(m, 1, &ok);
    if (!ok || id <= 0 || id >= DISPLAY_MAX_WINDOWS || !wins[id].open) return;
    if (display_target == id) select_target(0);
    if (!display_headless && opened) backend_close_window((int)id);
    free(wins[id].image);
    wins[id].image = NULL, wins[id].iw = wins[id].ih = wins[id].open = 0;
  } else if (strcmp(s, "target") == 0) {
    int64_t id = int_arg(m, 1, &ok);
    if (ok && id >= 0 && id < DISPLAY_MAX_WINDOWS && display_window_open((int)id)) select_target((int)id);
  } else if (strcmp(s, "a11y") == 0) {
    const wval *sets = arg(m, 1, WV_ARR), *removes = arg(m, 2, WV_ARR);
    int64_t focus = int_arg(m, 3, &ok);
    if (!sets || !removes || !ok) return;
    for (size_t i = 0; i < removes->n; i++)
      if (removes->items[i].type == WV_INT) a11y_remove(removes->items[i].i);
    for (size_t i = 0; i < sets->n; i++) a11y_set(&sets->items[i]);
    int moved = focus != display_a11y_focus;
    display_a11y_focus = focus;
    if (!display_headless && opened) backend_a11y(moved);
  } else if (strcmp(s, "a11yDump") == 0) {
    /* les nœuds gardés (tests) : {#a11yDump. focus. {{id. parent. rôle. nom. valeur. états. x. y. l. h}…}} */
    wbuf b;
    wbuf_init(&b);
    wire_array(&b, 3);
    wire_sym(&b, "a11yDump");
    wire_int(&b, display_a11y_focus);
    wire_array(&b, (size_t)display_a11y_count);
    for (int i = 0; i < display_a11y_count; i++) {
      display_a11y_node *n = &display_a11y[i];
      wire_array(&b, 10);
      wire_int(&b, n->id);
      wire_int(&b, n->parent);
      wire_sym(&b, display_a11y_roles[n->role]);
      if (n->name) wire_str(&b, n->name);
      else wire_nil(&b);
      if (n->value) wire_str(&b, n->value);
      else wire_nil(&b);
      wire_int(&b, n->flags);
      wire_int(&b, n->x);
      wire_int(&b, n->y);
      wire_int(&b, n->w);
      wire_int(&b, n->h);
    }
    send_buf(&b);
    wbuf_free(&b);
  } else if (strcmp(s, "title") == 0) {
    const wval *t = arg(m, 1, WV_STR);
    if (t && !display_headless && opened) backend_title(t->s);
  } else if (strcmp(s, "damage") == 0) {
    int64_t x = int_arg(m, 1, &ok), y = int_arg(m, 2, &ok), w = int_arg(m, 3, &ok), h = int_arg(m, 4, &ok);
    const wval *p = arg(m, 5, WV_BYTES);
    if (ok && p && display_image) {
      overlays_undraw();
      damage(x, y, w, h, (const uint8_t *)p->s, p->len);
      overlays_draw();
    }
  } else if (strcmp(s, "scroll") == 0) {
    int64_t x = int_arg(m, 1, &ok), y = int_arg(m, 2, &ok), w = int_arg(m, 3, &ok), h = int_arg(m, 4, &ok);
    int64_t dx = int_arg(m, 5, &ok), dy = int_arg(m, 6, &ok);
    if (ok && display_image) {
      overlays_undraw();
      scroll(x, y, w, h, dx, dy);
      overlays_draw();
    }
  } else if (strcmp(s, "present") == 0) {
    present();
  } else if (strcmp(s, "sync") == 0) {
    int64_t n = int_arg(m, 1, &ok);
    present();
    int64_t v[1] = {n};
    display_send_event("synced", 1, v);
  } else if (strcmp(s, "checksum") == 0) {
    overlays_undraw();
    int64_t v[1] = {checksum()};
    overlays_draw();
    display_send_event("checksum", 1, v);
  } else if (strcmp(s, "shown") == 0) {
    int64_t v[1] = {checksum()};
    display_send_event("shown", 1, v);
  } else if (strcmp(s, "nudge") == 0) {
    int64_t x = int_arg(m, 1, &ok), y = int_arg(m, 2, &ok), w = int_arg(m, 3, &ok), h = int_arg(m, 4, &ok), dy = int_arg(m, 5, &ok);
    if (ok) {
      lift_undraw();
      nudge_begin(x, y, w, h, dy);
      overlays_draw();
      present();
    }
  } else if (strcmp(s, "lift") == 0) {
    int64_t x = int_arg(m, 1, &ok), y = int_arg(m, 2, &ok), w = int_arg(m, 3, &ok), h = int_arg(m, 4, &ok);
    int g = 1;
    int64_t gx = int_arg(m, 5, &g), gy = int_arg(m, 6, &g);
    if (ok) lift_begin(x, y, w, h, g && m->n == 7, gx, gy);
  } else if (strcmp(s, "liftHole") == 0) {
    /* {#liftHole. x. y. l. h} (version 10) : en pixels de l'image, à la place du lift ; bornée au soulevé */
    int64_t x = int_arg(m, 1, &ok), y = int_arg(m, 2, &ok), w = int_arg(m, 3, &ok), h = int_arg(m, 4, &ok);
    if (ok && lift_on && w > 0 && h > 0 && w <= DISPLAY_MAX_SIDE && h <= DISPLAY_MAX_SIDE && x > -(1LL << 40) && x < (1LL << 40) &&
        y > -(1LL << 40) && y < (1LL << 40)) {
      int64_t x0 = x - lift_x0, y0 = y - lift_y0, x1 = x0 + w, y1 = y0 + h;
      if (x0 < 0) x0 = 0;
      if (y0 < 0) y0 = 0;
      if (x1 > lift_w) x1 = lift_w;
      if (y1 > lift_h) y1 = lift_h;
      lift_undraw();
      if (x0 < x1 && y0 < y1) hole_x = x0, hole_y = y0, hole_w = x1 - x0, hole_h = y1 - y0;
      else hole_w = hole_h = 0;
      lift_draw();
      present();
    }
  } else if (strcmp(s, "drop") == 0) {
    lift_end();
  } else if (strcmp(s, "pointer") == 0) {
    int64_t x = int_arg(m, 1, &ok), y = int_arg(m, 2, &ok);
    if (ok) lift_pointer(x, y);
  } else if (strcmp(s, "cursor") == 0) {
    const wval *n = arg(m, 1, WV_SYM);
    int known = 0;
    for (size_t i = 0; n && i < sizeof display_cursor_names / sizeof display_cursor_names[0]; i++)
      if (strcmp(n->s, display_cursor_names[i]) == 0) known = 1;
    if (known && !display_headless && opened) backend_cursor(n->s);
  } else if (strcmp(s, "caret") == 0) {
    int64_t x = int_arg(m, 1, &ok), y = int_arg(m, 2, &ok), w = int_arg(m, 3, &ok), h = int_arg(m, 4, &ok);
    if (ok && w >= 0 && h >= 0 && w <= DISPLAY_MAX_SIDE && h <= DISPLAY_MAX_SIDE && x >= -DISPLAY_MAX_SIDE && x <= DISPLAY_MAX_SIDE &&
        y >= -DISPLAY_MAX_SIDE && y <= DISPLAY_MAX_SIDE) {
      display_caret[0] = x, display_caret[1] = y, display_caret[2] = w, display_caret[3] = h;
      if (!display_headless && opened) backend_caret();
    }
  } else if (strcmp(s, "clipboardSet") == 0) {
    const wval *t = arg(m, 1, WV_STR);
    if (t && !display_headless && opened) backend_clipboard_set(t->s);
  } else if (strcmp(s, "clipboardGet") == 0) {
    if (display_headless || !opened) display_send_clipboard(NULL);
    else backend_clipboard_get();
  } else if (strcmp(s, "echo") == 0) {
    if (m->n == 2) {
      wbuf b;
      wbuf_init(&b);
      wire_value(&b, &m->items[1]);
      send_buf(&b);
      wbuf_free(&b);
    }
  } else if (strcmp(s, "close") == 0) {
    exit(0);
  } else {
    fprintf(stderr, "st-display: unknown message %s, ignored\n", s);
  }
}

int display_serve_next(void) {
  size_t len;
  warena a;
  wval msg;
  char err[128];
  int r = wire_read_frame(IN_FD, frame, &len);
  if (r <= 0) return r;
  warena_init(&a);
  if (wire_decode(frame, len, &a, &msg, err, sizeof err) != 0) {
    fprintf(stderr, "st-display: %s\n", err);
    warena_free(&a);
    return -1;
  }
  serve(&msg);
  warena_free(&a);
  return 1;
}

int display_run_headless(void) {
  display_headless = 1;
  for (;;) {
    int r = display_serve_next();
    if (r == 0) return 0;
    if (r < 0) return 1;
  }
}
