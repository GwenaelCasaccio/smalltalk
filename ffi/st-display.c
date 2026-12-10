/* Écran natif de l'IHM native (design/ihm-native/PLAN.md, étape 5) : un programme à part, de la
 * même famille que st-ffi (codec Wire de wire.c, trames sur stdin/stdout). Il ouvre une fenêtre
 * GTK 4, garde l'image de l'écran (pixels B G R x, ceux des Form de la VM), y copie les rectangles
 * de dommages reçus et renvoie les événements (touches, souris, molette, taille, échelle, focus,
 * fermeture, presse-papiers).
 *
 * GTK 4, GLib et Cairo sont chargés par dlopen, sans leurs en-têtes : le programme se construit
 * avec un compilateur C seul, et il ne lui faut à l'exécution que libgtk-4.so.1. --headless garde
 * l'image en mémoire sans fenêtre (tests du protocole sans écran).
 *
 * Messages de la VM (tableaux du Wire de base, premier élément un symbole) :
 *   {#hello. version}                      → {#hello. version. 'st-display'}
 *   {#open. titre. largeur. hauteur}       fenêtre de cette taille (pixels logiques)
 *   {#title. titre}
 *   {#damage. x. y. l. h. octets}          rectangle de l × h pixels (l × h × 4 octets B G R x)
 *   {#scroll. x. y. l. h. dx. dy}          défilement : le contenu du rectangle bouge, sans en sortir
 *   {#present}                             affiche les dommages reçus depuis le dernier
 *   {#sync. n}                             → {#synced. n} une fois tout ce qui précède affiché
 *   {#checksum}                            → {#checksum. empreinte FNV-1a 32 bits de l'image}
 *   {#clipboardSet. texte}   {#clipboardGet} → {#clipboard. texte|nil}
 *   {#echo. événement}                     renvoie l'événement tel quel (tests du chemin retour)
 *   {#close}                               ferme la fenêtre et finit
 * Événements vers la VM (coordonnées en pixels de l'image, échelle de l'écran comprise) :
 *   {#size. largeur. hauteur. échelle}     au départ et à chaque redimensionnement
 *   {#key. nom. point de code|0. modificateurs. appuyée?}
 *   {#mouse. #down|#up|#move. x. y. bouton. modificateurs}
 *   {#wheel. dx. dy. x. y. modificateurs}  (dx, dy en crans × 100)
 *   {#focus. bool}   {#close}   {#synced. n}   {#checksum. n}   {#clipboard. texte}
 * modificateurs : 1 Maj, 2 Ctrl, 4 Alt, 8 Super. */
#include "wire.h"

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define IN_FD 0
#define OUT_FD 1
#define MAX_SIDE 16384

typedef void *gp;
typedef int gboolean;
typedef unsigned int guint;
typedef unsigned long gulong;

/* fonctions de GLib, GObject, GTK, GDK, Cairo prises par dlsym */
static struct {
  void (*gtk_init)(void);
  gp (*gtk_window_new)(void);
  void (*gtk_window_set_title)(gp, const char *);
  void (*gtk_window_set_default_size)(gp, int, int);
  void (*gtk_window_set_child)(gp, gp);
  void (*gtk_window_present)(gp);
  void (*gtk_window_destroy)(gp);
  gp (*gtk_drawing_area_new)(void);
  void (*gtk_drawing_area_set_draw_func)(gp, void (*)(gp, gp, int, int, gp), gp, gp);
  void (*gtk_widget_queue_draw)(gp);
  void (*gtk_widget_set_focusable)(gp, gboolean);
  gboolean (*gtk_widget_grab_focus)(gp);
  void (*gtk_widget_add_controller)(gp, gp);
  int (*gtk_widget_get_scale_factor)(gp);
  gp (*gtk_widget_get_clipboard)(gp);
  gp (*gtk_event_controller_key_new)(void);
  gp (*gtk_event_controller_motion_new)(void);
  gp (*gtk_event_controller_scroll_new)(int);
  gp (*gtk_event_controller_focus_new)(void);
  gp (*gtk_gesture_click_new)(void);
  void (*gtk_gesture_single_set_button)(gp, guint);
  guint (*gtk_gesture_single_get_current_button)(gp);
  guint (*gtk_event_controller_get_current_event_state)(gp);
  guint (*gdk_keyval_to_unicode)(guint);
  const char *(*gdk_keyval_name)(guint);
  void (*gdk_clipboard_set_text)(gp, const char *);
  void (*gdk_clipboard_read_text_async)(gp, gp, void (*)(gp, gp, gp), gp);
  char *(*gdk_clipboard_read_text_finish)(gp, gp, gp *);
  gulong (*g_signal_connect_data)(gp, const char *, gp, gp, gp, int);
  guint (*g_unix_fd_add)(int, int, gboolean (*)(int, int, gp), gp);
  gboolean (*g_main_context_iteration)(gp, gboolean);
  void (*g_free)(gp);
  gp (*cairo_image_surface_create_for_data)(unsigned char *, int, int, int, int);
  void (*cairo_surface_destroy)(gp);
  void (*cairo_set_source_surface)(gp, gp, double, double);
  gp (*cairo_get_source)(gp);
  void (*cairo_pattern_set_filter)(gp, int);
  void (*cairo_scale)(gp, double, double);
  void (*cairo_paint)(gp);
} G;

static int headless;
static uint8_t *image;    /* l'image de l'écran, B G R x */
static int iw, ih, scale = 1;
static gp window, area;
static uint8_t frame[WIRE_FRAME_LIMIT];

/* --- envoi d'un message */

static void send_buf(wbuf *b) {
  if (b->failed || wire_write_frame(OUT_FD, b->p, b->len) != 0) exit(0);
}

static void send_event(const char *kind, int n, const int64_t *ints) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, (size_t)n + 1);
  wire_sym(&b, kind);
  for (int i = 0; i < n; i++) wire_int(&b, ints[i]);
  send_buf(&b);
  wbuf_free(&b);
}

static int mods_of(guint state) {
  /* GdkModifierType : SHIFT 1, CONTROL 4, ALT 8, SUPER 1 << 26 */
  return ((state & 1) ? 1 : 0) | ((state & 4) ? 2 : 0) | ((state & 8) ? 4 : 0) | ((state & (1u << 26)) ? 8 : 0);
}

/* --- l'image de l'écran */

static void resize_image(int w, int h) {
  if (w < 1) w = 1;
  if (h < 1) h = 1;
  if (w > MAX_SIDE) w = MAX_SIDE;
  if (h > MAX_SIDE) h = MAX_SIDE;
  if (w == iw && h == ih && image) return;
  uint8_t *n = calloc((size_t)w * (size_t)h, 4);
  if (!n) {
    fprintf(stderr, "st-display: no memory\n");
    exit(1);
  }
  if (image) {
    int cw = w < iw ? w : iw, chh = h < ih ? h : ih;
    for (int y = 0; y < chh; y++) memcpy(n + (size_t)y * w * 4, image + (size_t)y * iw * 4, (size_t)cw * 4);
  }
  free(image);
  image = n;
  iw = w;
  ih = h;
}

/* copie d'un rectangle reçu, coupé aux bords de l'image */
static void damage(int64_t x, int64_t y, int64_t w, int64_t h, const uint8_t *p, size_t len) {
  if (w <= 0 || h <= 0 || w > MAX_SIDE || h > MAX_SIDE || (size_t)(w * h * 4) != len) return;
  for (int64_t r = 0; r < h; r++) {
    int64_t yy = y + r;
    if (yy < 0 || yy >= ih) continue;
    int64_t l = x < 0 ? 0 : x, rr = x + w > iw ? iw : x + w;
    if (l >= rr) continue;
    memcpy(image + ((size_t)yy * iw + (size_t)l) * 4, p + ((size_t)r * w + (size_t)(l - x)) * 4, (size_t)(rr - l) * 4);
  }
}

/* déplace le contenu du rectangle de (dx, dy) sans sortir du rectangle (comme Form>>scroll:dx:dy:) ;
 * la bande découverte garde l'ancien contenu (la VM la redessine). Lignes dans le bon ordre : memmove */
static void scroll(int64_t x, int64_t y, int64_t w, int64_t h, int64_t dx, int64_t dy) {
  if (w <= 0 || h <= 0 || w > MAX_SIDE || h > MAX_SIDE || dx < -MAX_SIDE || dx > MAX_SIDE || dy < -MAX_SIDE || dy > MAX_SIDE) return;
  /* r = rectangle coupé à l'image ; source = r décalé de (-dx, -dy), coupé à r */
  int64_t rx0 = x < 0 ? 0 : x, ry0 = y < 0 ? 0 : y, rx1 = x + w > iw ? iw : x + w, ry1 = y + h > ih ? ih : y + h;
  int64_t sx0 = rx0 - dx > rx0 ? rx0 - dx : rx0, sy0 = ry0 - dy > ry0 ? ry0 - dy : ry0;
  int64_t sx1 = rx1 - dx < rx1 ? rx1 - dx : rx1, sy1 = ry1 - dy < ry1 ? ry1 - dy : ry1;
  if (sx0 >= sx1 || sy0 >= sy1) return;
  size_t n = (size_t)(sx1 - sx0) * 4;
  if (dy > 0)
    for (int64_t r = sy1 - 1; r >= sy0; r--)
      memmove(image + ((size_t)(r + dy) * iw + (size_t)(sx0 + dx)) * 4, image + ((size_t)r * iw + (size_t)sx0) * 4, n);
  else
    for (int64_t r = sy0; r < sy1; r++)
      memmove(image + ((size_t)(r + dy) * iw + (size_t)(sx0 + dx)) * 4, image + ((size_t)r * iw + (size_t)sx0) * 4, n);
}

static uint32_t checksum(void) {
  uint32_t h = 2166136261u;
  for (size_t i = 0; i < (size_t)iw * ih * 4; i++) {
    if (i % 4 == 3) continue; /* l'octet x n'est pas une couleur */
    h = (h ^ image[i]) * 16777619u;
  }
  return h;
}

static void present(void) {
  if (headless || !area) return;
  G.gtk_widget_queue_draw(area);
}

/* --- GTK : dessin et événements */

static void on_draw(gp a, gp cr, int w, int h, gp data) {
  (void)a;
  (void)w;
  (void)h;
  (void)data;
  if (!image) return;
  /* une surface neuve sur l'image à chaque dessin : GTK garde un instantané de celle qu'il a peinte
     (une surface gardée et marquée modifiée ensuite déclenche une assertion de Cairo) */
  gp surface = G.cairo_image_surface_create_for_data(image, 1 /* RGB24 */, iw, ih, iw * 4);
  G.cairo_scale(cr, 1.0 / scale, 1.0 / scale);
  G.cairo_set_source_surface(cr, surface, 0, 0);
  G.cairo_pattern_set_filter(G.cairo_get_source(cr), 3 /* NEAREST */);
  G.cairo_paint(cr);
  G.cairo_surface_destroy(surface);
}

static void on_resize(gp a, int w, int h, gp data) {
  (void)data;
  scale = G.gtk_widget_get_scale_factor(a);
  if (scale < 1) scale = 1;
  resize_image(w * scale, h * scale);
  int64_t v[3] = {iw, ih, scale};
  send_event("size", 3, v);
}

static void send_key(guint keyval, guint state, int down) {
  const char *name = G.gdk_keyval_name(keyval);
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 5);
  wire_sym(&b, "key");
  wire_str(&b, name ? name : "");
  wire_int(&b, G.gdk_keyval_to_unicode(keyval));
  wire_int(&b, mods_of(state));
  wire_bool(&b, down);
  send_buf(&b);
  wbuf_free(&b);
}

static gboolean on_key_pressed(gp c, guint keyval, guint code, guint state, gp data) {
  (void)c;
  (void)code;
  (void)data;
  send_key(keyval, state, 1);
  return 1;
}

static void on_key_released(gp c, guint keyval, guint code, guint state, gp data) {
  (void)c;
  (void)code;
  (void)data;
  send_key(keyval, state, 0);
}

static void send_mouse(const char *what, double x, double y, int button, guint state) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 6);
  wire_sym(&b, "mouse");
  wire_sym(&b, what);
  wire_int(&b, (int64_t)(x * scale));
  wire_int(&b, (int64_t)(y * scale));
  wire_int(&b, button);
  wire_int(&b, mods_of(state));
  send_buf(&b);
  wbuf_free(&b);
}

static double last_x, last_y;

static void on_motion(gp c, double x, double y, gp data) {
  (void)data;
  last_x = x;
  last_y = y;
  send_mouse("move", x, y, 0, G.gtk_event_controller_get_current_event_state(c));
}

static void on_pressed(gp g, int n, double x, double y, gp data) {
  (void)n;
  (void)data;
  G.gtk_widget_grab_focus(area);
  send_mouse("down", x, y, (int)G.gtk_gesture_single_get_current_button(g), G.gtk_event_controller_get_current_event_state(g));
}

static void on_released(gp g, int n, double x, double y, gp data) {
  (void)n;
  (void)data;
  send_mouse("up", x, y, (int)G.gtk_gesture_single_get_current_button(g), G.gtk_event_controller_get_current_event_state(g));
}

static gboolean on_scroll(gp c, double dx, double dy, gp data) {
  (void)data;
  int64_t v[5] = {(int64_t)(dx * 100), (int64_t)(dy * 100), (int64_t)(last_x * scale), (int64_t)(last_y * scale),
                  mods_of(G.gtk_event_controller_get_current_event_state(c))};
  send_event("wheel", 5, v);
  return 1;
}

static void on_focus_in(gp c, gp data) {
  (void)c;
  (void)data;
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 2);
  wire_sym(&b, "focus");
  wire_bool(&b, 1);
  send_buf(&b);
  wbuf_free(&b);
}

static void on_focus_out(gp c, gp data) {
  (void)c;
  (void)data;
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 2);
  wire_sym(&b, "focus");
  wire_bool(&b, 0);
  send_buf(&b);
  wbuf_free(&b);
}

static gboolean on_close_request(gp w, gp data) {
  (void)w;
  (void)data;
  send_event("close", 0, NULL);
  return 1; /* la VM décide : elle répond par #close */
}

static void send_clipboard(const char *text) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 2);
  wire_sym(&b, "clipboard");
  if (text) wire_str(&b, text);
  else wire_nil(&b);
  send_buf(&b);
  wbuf_free(&b);
}

static void on_clipboard_text(gp clip, gp res, gp data) {
  (void)data;
  char *t = G.gdk_clipboard_read_text_finish(clip, res, NULL);
  send_clipboard(t);
  if (t) G.g_free(t);
}

static void sig_connect(gp obj, const char *sig, gp cb) { G.g_signal_connect_data(obj, sig, cb, NULL, NULL, 0); }

static void open_window(const char *title, int w, int h) {
  if (headless) {
    resize_image(w, h);
    int64_t v[3] = {iw, ih, 1};
    send_event("size", 3, v);
    return;
  }
  if (window) return;
  window = G.gtk_window_new();
  G.gtk_window_set_title(window, title);
  G.gtk_window_set_default_size(window, w, h);
  area = G.gtk_drawing_area_new();
  G.gtk_drawing_area_set_draw_func(area, on_draw, NULL, NULL);
  G.gtk_widget_set_focusable(area, 1);
  G.gtk_window_set_child(window, area);
  sig_connect(area, "resize", (gp)on_resize);
  sig_connect(window, "close-request", (gp)on_close_request);
  gp k = G.gtk_event_controller_key_new();
  sig_connect(k, "key-pressed", (gp)on_key_pressed);
  sig_connect(k, "key-released", (gp)on_key_released);
  G.gtk_widget_add_controller(area, k);
  gp m = G.gtk_event_controller_motion_new();
  sig_connect(m, "motion", (gp)on_motion);
  G.gtk_widget_add_controller(area, m);
  gp c = G.gtk_gesture_click_new();
  G.gtk_gesture_single_set_button(c, 0); /* tous les boutons */
  sig_connect(c, "pressed", (gp)on_pressed);
  sig_connect(c, "released", (gp)on_released);
  G.gtk_widget_add_controller(area, c);
  gp s = G.gtk_event_controller_scroll_new(3 /* BOTH_AXES */);
  sig_connect(s, "scroll", (gp)on_scroll);
  G.gtk_widget_add_controller(area, s);
  gp f = G.gtk_event_controller_focus_new();
  sig_connect(f, "enter", (gp)on_focus_in);
  sig_connect(f, "leave", (gp)on_focus_out);
  G.gtk_widget_add_controller(area, f);
  G.gtk_window_present(window);
  G.gtk_widget_grab_focus(area);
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
    wire_int(&b, 1);
    wire_str(&b, "st-display");
    send_buf(&b);
    wbuf_free(&b);
  } else if (strcmp(s, "open") == 0) {
    const wval *t = arg(m, 1, WV_STR);
    int64_t w = int_arg(m, 2, &ok), h = int_arg(m, 3, &ok);
    if (ok && t && w > 0 && h > 0 && w <= MAX_SIDE && h <= MAX_SIDE) open_window(t->s, (int)w, (int)h);
  } else if (strcmp(s, "title") == 0) {
    const wval *t = arg(m, 1, WV_STR);
    if (t && window) G.gtk_window_set_title(window, t->s);
  } else if (strcmp(s, "damage") == 0) {
    int64_t x = int_arg(m, 1, &ok), y = int_arg(m, 2, &ok), w = int_arg(m, 3, &ok), h = int_arg(m, 4, &ok);
    const wval *p = arg(m, 5, WV_BYTES);
    if (ok && p) damage(x, y, w, h, (const uint8_t *)p->s, p->len);
  } else if (strcmp(s, "scroll") == 0) {
    int64_t x = int_arg(m, 1, &ok), y = int_arg(m, 2, &ok), w = int_arg(m, 3, &ok), h = int_arg(m, 4, &ok);
    int64_t dx = int_arg(m, 5, &ok), dy = int_arg(m, 6, &ok);
    if (ok) scroll(x, y, w, h, dx, dy);
  } else if (strcmp(s, "present") == 0) {
    present();
  } else if (strcmp(s, "sync") == 0) {
    int64_t n = int_arg(m, 1, &ok);
    present();
    int64_t v[1] = {n};
    send_event("synced", 1, v);
  } else if (strcmp(s, "checksum") == 0) {
    int64_t v[1] = {checksum()};
    send_event("checksum", 1, v);
  } else if (strcmp(s, "clipboardSet") == 0) {
    const wval *t = arg(m, 1, WV_STR);
    if (t && !headless && area) G.gdk_clipboard_set_text(G.gtk_widget_get_clipboard(area), t->s);
  } else if (strcmp(s, "clipboardGet") == 0) {
    if (headless || !area) send_clipboard(NULL);
    else G.gdk_clipboard_read_text_async(G.gtk_widget_get_clipboard(area), NULL, on_clipboard_text, NULL);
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

/* une trame lue en entier : 1 servie, 0 fin, -1 invalide */
static int serve_next(void) {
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

static gboolean on_input(int fd, int cond, gp data) {
  (void)fd;
  (void)cond;
  (void)data;
  int r = serve_next();
  if (r == 0) exit(0);
  if (r < 0) exit(1);
  return 1;
}

static void load(void) {
  void *h = dlopen("libgtk-4.so.1", RTLD_NOW | RTLD_GLOBAL);
  if (!h) {
    fprintf(stderr, "st-display: %s\n", dlerror());
    exit(3);
  }
#define SYM(name)                                                    \
  do {                                                               \
    *(void **)&G.name = dlsym(h, #name);                             \
    if (!G.name) {                                                   \
      fprintf(stderr, "st-display: missing symbol %s\n", #name);    \
      exit(3);                                                       \
    }                                                                \
  } while (0)
  SYM(gtk_init);
  SYM(gtk_window_new);
  SYM(gtk_window_set_title);
  SYM(gtk_window_set_default_size);
  SYM(gtk_window_set_child);
  SYM(gtk_window_present);
  SYM(gtk_window_destroy);
  SYM(gtk_drawing_area_new);
  SYM(gtk_drawing_area_set_draw_func);
  SYM(gtk_widget_queue_draw);
  SYM(gtk_widget_set_focusable);
  SYM(gtk_widget_grab_focus);
  SYM(gtk_widget_add_controller);
  SYM(gtk_widget_get_scale_factor);
  SYM(gtk_widget_get_clipboard);
  SYM(gtk_event_controller_key_new);
  SYM(gtk_event_controller_motion_new);
  SYM(gtk_event_controller_scroll_new);
  SYM(gtk_event_controller_focus_new);
  SYM(gtk_gesture_click_new);
  SYM(gtk_gesture_single_set_button);
  SYM(gtk_gesture_single_get_current_button);
  SYM(gtk_event_controller_get_current_event_state);
  SYM(gdk_keyval_to_unicode);
  SYM(gdk_keyval_name);
  SYM(gdk_clipboard_set_text);
  SYM(gdk_clipboard_read_text_async);
  SYM(gdk_clipboard_read_text_finish);
  SYM(g_signal_connect_data);
  SYM(g_unix_fd_add);
  SYM(g_main_context_iteration);
  SYM(g_free);
  SYM(cairo_image_surface_create_for_data);
  SYM(cairo_surface_destroy);
  SYM(cairo_set_source_surface);
  SYM(cairo_get_source);
  SYM(cairo_pattern_set_filter);
  SYM(cairo_scale);
  SYM(cairo_paint);
#undef SYM
}

int main(int argc, char **argv) {
  if (argc > 1 && strcmp(argv[1], "--headless") == 0) {
    headless = 1;
    for (;;) {
      int r = serve_next();
      if (r == 0) return 0;
      if (r < 0) return 1;
    }
  }
  if (argc > 1) {
    fprintf(stderr, "usage: st-display [--headless]\n");
    return 2;
  }
  load();
  G.gtk_init();
  G.g_unix_fd_add(IN_FD, 1 | 16 | 8 /* G_IO_IN | G_IO_HUP | G_IO_ERR */, on_input, NULL);
  for (;;) G.g_main_context_iteration(NULL, 1);
}
