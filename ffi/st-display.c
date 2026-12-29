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
 * Ce fichier est le dorsal GTK (Linux, BSD) ; le protocole et l'image sont dans display-core.c,
 * partagés avec le dorsal Cocoa de macOS (st-display-mac.m), construit sous le même nom.
 *
 * Messages de la VM (tableaux du Wire de base, premier élément un symbole) :
 *   {#hello. version}                      → {#hello. version. 'st-display'} (version de la VM ; 3 :
 *                                          elle cumule les crans partiels de la molette)
 *   {#open. titre. largeur. hauteur}       fenêtre de cette taille (pixels logiques)
 *   {#title. titre}
 *   {#damage. x. y. l. h. octets}          rectangle de l × h pixels (l × h × 4 octets B G R x)
 *   {#scroll. x. y. l. h. dx. dy}          défilement : le contenu du rectangle bouge, sans en sortir
 *   {#present}                             affiche les dommages reçus depuis le dernier
 *   {#sync. n}                             → {#synced. n} une fois tout ce qui précède affiché
 *   {#checksum}                            → {#checksum. empreinte FNV-1a 32 bits de l'image}
 *   {#clipboardSet. texte}   {#clipboardGet} → {#clipboard. texte|nil}
 *   {#echo. événement}                     renvoie l'événement tel quel (tests du chemin retour)
 *   {#lift. x. y. l. h [. gx. gy]}         (version 2) soulève ce rectangle : l'assistant en garde les
 *                                          pixels et les dessine au-dessus de l'image, décalés comme le
 *                                          pointeur depuis le dernier appui (ou depuis gx, gy) ; l'image
 *                                          et son empreinte restent celles de la VM
 *   {#drop}                                (version 2) fin du soulèvement, sans affichage
 *   {#pointer. x. y}                       (version 2) comme un mouvement du pointeur (tests)
 *   {#nudge. x. y. l. h. dy}               (version 3) montre le contenu du rectangle décalé de dy pixels
 *                                          (défilement au pixel près ; la bande découverte répète la
 *                                          rangée du bord) ; dy = 0 : fin ; l'image et son empreinte
 *                                          restent celles de la VM
 *   {#shown}                               (version 3) → {#shown. empreinte de ce qui est montré, calques compris}
 *   {#caret. x. y. l. h}                   (version 5) place du curseur de texte (pixels de l'image) : la
 *                                          fenêtre de l'IME se met là
 *   {#openWindow. id. titre. l. h}          (version 7) une fenêtre du système de plus (1 ≤ id < 16) ;
 *                                          sa taille revient par {#from. id} {#size…}
 *   {#closeWindow. id}                     (version 7) la referme
 *   {#target. id}                          (version 7) les messages de dessin (damage, scroll, present,
 *                                          checksum, title, cursor…) vont à la fenêtre id (0 : principale)
 *   {#a11y. posés. retirés. focus}         (version 8) arbre d'accessibilité par différences : posés =
 *                                          {{id. parent. rôle. nom. valeur. états. x. y. l. h}…}
 *                                          (rôles : group window label button checkbox radio combo
 *                                          text list item progress slider tabs tab menu ; états : 1 focus,
 *                                          2 désactivé, 4 coché, 8 choisi, 16 déplié), retirés = ids
 *   {#a11yDump}                            → {#a11yDump. focus. nœuds} (tests)
 *   {#cursor. nom}                         (version 4) forme du pointeur : #arrow #text #hand #resize
 *                                          #resizeH #resizeV #move #wait #forbidden (un autre nom est ignoré)
 *   {#close}                               ferme la fenêtre et finit
 * Événements vers la VM (coordonnées en pixels de l'image, échelle de l'écran comprise) :
 *   {#size. largeur. hauteur. échelle}     au départ et à chaque redimensionnement
 *   {#key. nom. point de code|0. modificateurs. appuyée?}
 *   {#mouse. #down|#up|#move. x. y. bouton. modificateurs}
 *   {#wheel. dx. dy. x. y. modificateurs}  (dx, dy en crans × 100 ; un pavé tactile en donne des parts)
 *   {#preedit. texte. curseur}             (VM de version 5) texte en composition (touche morte, IME),
 *                                          vide à la fin ; curseur en caractères
 *   {#commit. texte}                       (VM de version 5) texte composé, à insérer
 *   {#files. x. y. chemins}                (version 6) fichiers déposés depuis le système (au plus 64)
 *   {#from. id}                            (version 7) les événements suivants viennent de la fenêtre id
 *                                          (0 : la principale)
 *   {#focus. bool}   {#close}   {#synced. n}   {#checksum. n}   {#clipboard. texte}
 * modificateurs : 1 Maj, 2 Ctrl, 4 Alt, 8 Super. */
#include "display-core.h"

#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define IN_FD 0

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
  void (*gtk_widget_set_cursor_from_name)(gp, const char *);
  void (*gtk_widget_set_focusable)(gp, gboolean);
  gboolean (*gtk_widget_grab_focus)(gp);
  void (*gtk_widget_add_controller)(gp, gp);
  int (*gtk_widget_get_scale_factor)(gp);
  int (*gtk_widget_get_width)(gp);
  int (*gtk_widget_get_height)(gp);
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
  gp (*gtk_im_multicontext_new)(void);
  /* facultatives (GTK ≥ 4.14 pour l'annonce) : sans elles, rien n'est dit au lecteur d'écran */
  void (*gtk_accessible_update_property)(gp, int, ...);
  void (*gtk_accessible_announce)(gp, const char *, int);
  gp (*gtk_settings_get_default)(void);
  void (*g_object_get)(gp, const char *, ...);
  gp (*gtk_drop_target_new)(unsigned long, int);
  unsigned long (*gdk_file_list_get_type)(void);
  gp (*gdk_file_list_get_files)(gp);
  gp (*g_value_get_boxed)(gp);
  char *(*g_file_get_path)(gp);
  void (*g_slist_free)(gp);
  void (*gtk_event_controller_key_set_im_context)(gp, gp);
  void (*gtk_im_context_set_client_widget)(gp, gp);
  void (*gtk_im_context_get_preedit_string)(gp, char **, gp *, int *);
  void (*gtk_im_context_set_cursor_location)(gp, const int *);
  void (*gtk_im_context_focus_in)(gp);
  void (*gtk_im_context_focus_out)(gp);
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

static gp window, area, im; /* im : contexte de saisie composée, avec une VM de version 5 */
/* fenêtres du système (version 7) : wwin[0], warea[0] = window, area */
static gp wwin[DISPLAY_MAX_WINDOWS], warea[DISPLAY_MAX_WINDOWS];

/* la fenêtre d'un signal : son numéro passé en donnée du signal */
#define WID(data) ((int)(intptr_t)(data))
#define FROM(data) (display_from = WID(data))

static int mods_of(guint state) {
  /* GdkModifierType : SHIFT 1, CONTROL 4, ALT 8, SUPER 1 << 26 */
  return ((state & 1) ? 1 : 0) | ((state & 4) ? 2 : 0) | ((state & 8) ? 4 : 0) | ((state & (1u << 26)) ? 8 : 0);
}

/* --- GTK : dessin et événements */

static void on_draw(gp a, gp cr, int w, int h, gp data) {
  (void)a;
  (void)w;
  (void)h;
  int iw, ih;
  uint8_t *img = (uint8_t *)display_window_image(WID(data), &iw, &ih);
  if (!img) return;
  /* une surface neuve sur l'image à chaque dessin : GTK garde un instantané de celle qu'il a peinte
     (une surface gardée et marquée modifiée ensuite déclenche une assertion de Cairo) */
  gp surface = G.cairo_image_surface_create_for_data(img, 1 /* RGB24 */, iw, ih, iw * 4);
  double sc = display_scale_of(WID(data));
  G.cairo_scale(cr, 1.0 / sc, 1.0 / sc);
  G.cairo_set_source_surface(cr, surface, 0, 0);
  G.cairo_pattern_set_filter(G.cairo_get_source(cr), 3 /* NEAREST */);
  G.cairo_paint(cr);
  G.cairo_surface_destroy(surface);
}

static void on_resize(gp a, int w, int h, gp data) {
  if (WID(data) != 0) {
    int s = G.gtk_widget_get_scale_factor(a);
    if (s < 1) s = 1;
    display_resize_window_scaled(WID(data), w * s, h * s, s);
    return;
  }
  display_from = 0;
  display_scale = G.gtk_widget_get_scale_factor(a);
  if (display_scale < 1) display_scale = 1;
  display_resize_image(w * display_scale, h * display_scale);
  display_send_size();
}

static void send_key(guint keyval, guint state, int down) {
  display_send_key(G.gdk_keyval_name(keyval), G.gdk_keyval_to_unicode(keyval), mods_of(state), down);
}

static gboolean on_key_pressed(gp c, guint keyval, guint code, guint state, gp data) {
  (void)c;
  (void)code;
  FROM(data);
  send_key(keyval, state, 1);
  return 1;
}

static void on_key_released(gp c, guint keyval, guint code, guint state, gp data) {
  (void)c;
  (void)code;
  FROM(data);
  send_key(keyval, state, 0);
}

static void send_mouse(const char *what, double x, double y, int button, guint state) {
  int sc = display_scale_of(display_from);
  display_send_mouse(what, (int64_t)(x * sc), (int64_t)(y * sc), button, mods_of(state));
}

static double last_x, last_y;

static void on_motion(gp c, double x, double y, gp data) {
  FROM(data);
  last_x = x;
  last_y = y;
  send_mouse("move", x, y, 0, G.gtk_event_controller_get_current_event_state(c));
}

static void on_pressed(gp g, int n, double x, double y, gp data) {
  (void)n;
  FROM(data);
  G.gtk_widget_grab_focus(warea[WID(data)]);
  send_mouse("down", x, y, (int)G.gtk_gesture_single_get_current_button(g), G.gtk_event_controller_get_current_event_state(g));
}

static void on_released(gp g, int n, double x, double y, gp data) {
  (void)n;
  FROM(data);
  send_mouse("up", x, y, (int)G.gtk_gesture_single_get_current_button(g), G.gtk_event_controller_get_current_event_state(g));
}

static gboolean on_scroll(gp c, double dx, double dy, gp data) {
  FROM(data);
  int64_t v[5] = {(int64_t)(dx * 100), (int64_t)(dy * 100), (int64_t)(last_x * display_scale_of(display_from)), (int64_t)(last_y * display_scale_of(display_from)),
                  mods_of(G.gtk_event_controller_get_current_event_state(c))};
  display_send_event("wheel", 5, v);
  return 1;
}

static void on_focus_in(gp c, gp data) {
  (void)c;
  FROM(data);
  if (im && WID(data) == 0) G.gtk_im_context_focus_in(im);
  display_send_focus(1);
}

static void on_focus_out(gp c, gp data) {
  (void)c;
  FROM(data);
  if (im && WID(data) == 0) G.gtk_im_context_focus_out(im);
  display_send_focus(0);
}

/* saisie composée : l'IME (ou la touche morte) a fini un texte ; ou le texte en cours a changé */
static void on_im_commit(gp ctx, const char *str, gp data) {
  (void)ctx;
  FROM(data);
  display_send_commit(str);
}

static void on_im_preedit(gp ctx, gp data) {
  FROM(data);
  char *str = NULL;
  int cursor = 0;
  G.gtk_im_context_get_preedit_string(ctx, &str, NULL, &cursor);
  display_send_preedit(str, cursor);
  if (str) G.g_free(str);
}

static void on_im_preedit_end(gp ctx, gp data) {
  (void)ctx;
  FROM(data);
  display_send_preedit("", 0);
}

static gboolean on_close_request(gp w, gp data) {
  (void)w;
  FROM(data);
  display_send_event("close", 0, NULL);
  return 1; /* la VM décide : elle répond par #close */
}

static void on_clipboard_text(gp clip, gp res, gp data) {
  (void)data;
  char *t = G.gdk_clipboard_read_text_finish(clip, res, NULL);
  display_send_clipboard(t);
  if (t) G.g_free(t);
}

/* fichiers déposés (GtkDropTarget de GdkFileList) : leurs chemins, en pixels de l'image */
struct gslist {
  gp data;
  struct gslist *next;
};

static gboolean on_drop(gp target, gp value, double x, double y, gp data) {
  (void)target;
  FROM(data);
  struct gslist *files = G.gdk_file_list_get_files(G.g_value_get_boxed(value)), *l;
  char *paths[DISPLAY_MAX_DROP];
  int n = 0;
  for (l = files; l && n < DISPLAY_MAX_DROP; l = l->next) {
    char *p = G.g_file_get_path(l->data);
    if (p) paths[n++] = p;
  }
  G.g_slist_free(files);
  display_send_drop((int64_t)(x * display_scale), (int64_t)(y * display_scale), n, (const char *const *)paths);
  for (int i = 0; i < n; i++) G.g_free(paths[i]);
  return n > 0;
}

static int sig_id; /* la fenêtre des signaux branchés (make_window) */
static void sig_connect(gp obj, const char *sig, gp cb) { G.g_signal_connect_data(obj, sig, cb, (gp)(intptr_t)sig_id, NULL, 0); }

/* --- le dorsal (display-core.h) */

/* une fenêtre du système et ses contrôleurs ; la principale (0) a aussi l'IME et le dépôt */
/* changement de moniteur d'une autre échelle : la taille logique reste, l'échelle change (étape 12) */
static void on_scale_factor(gp a, gp pspec, gp data) {
  (void)pspec;
  on_resize(a, G.gtk_widget_get_width(a), G.gtk_widget_get_height(a), data);
}

static void make_window(int id, const char *title, int w, int h) {
  gp window, area;
  sig_id = id;
  window = G.gtk_window_new();
  G.gtk_window_set_title(window, title);
  G.gtk_window_set_default_size(window, w, h);
  area = G.gtk_drawing_area_new();
  G.gtk_drawing_area_set_draw_func(area, on_draw, (gp)(intptr_t)id, NULL);
  G.gtk_widget_set_focusable(area, 1);
  G.gtk_window_set_child(window, area);
  sig_connect(area, "resize", (gp)on_resize);
  sig_connect(area, "notify::scale-factor", (gp)on_scale_factor);
  sig_connect(window, "close-request", (gp)on_close_request);
  gp k = G.gtk_event_controller_key_new();
  sig_connect(k, "key-pressed", (gp)on_key_pressed);
  sig_connect(k, "key-released", (gp)on_key_released);
  /* une VM de version 5 sait la saisie composée : les caractères passent par l'IME (commit), les
     raccourcis et touches spéciales restent des touches */
  if (display_vm_version >= 5 && id == 0) {
    im = G.gtk_im_multicontext_new();
    G.gtk_im_context_set_client_widget(im, area);
    sig_connect(im, "commit", (gp)on_im_commit);
    sig_connect(im, "preedit-changed", (gp)on_im_preedit);
    sig_connect(im, "preedit-end", (gp)on_im_preedit_end);
    G.gtk_event_controller_key_set_im_context(k, im);
  }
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
  if (display_vm_version >= 6 && id == 0) {
    gp d = G.gtk_drop_target_new(G.gdk_file_list_get_type(), 1 /* GDK_ACTION_COPY */);
    sig_connect(d, "drop", (gp)on_drop);
    G.gtk_widget_add_controller(area, d);
  }
  wwin[id] = window, warea[id] = area;
  G.gtk_window_present(window);
  G.gtk_widget_grab_focus(area);
}

/* « réduire les animations » (version 9) : gtk-enable-animations des réglages de GTK, suivi */
static void send_gtk_motion(void) {
  if (!G.gtk_settings_get_default || !G.g_object_get) return;
  gp st = G.gtk_settings_get_default();
  if (!st) return;
  gboolean on = 1;
  G.g_object_get(st, "gtk-enable-animations", &on, NULL);
  display_send_motion(!on);
}
static void on_motion_setting(gp obj, gp pspec, gp data) {
  (void)obj, (void)pspec, (void)data;
  send_gtk_motion();
}

void backend_open(const char *title, int w, int h) {
  make_window(0, title, w, h);
  window = wwin[0], area = warea[0];
  send_gtk_motion();
  if (G.gtk_settings_get_default && G.gtk_settings_get_default())
    sig_connect(G.gtk_settings_get_default(), "notify::gtk-enable-animations", (gp)on_motion_setting);
}

void backend_open_window(int id, const char *title, int w, int h) { make_window(id, title, w, h); }

void backend_close_window(int id) {
  if (wwin[id]) G.gtk_window_destroy(wwin[id]);
  wwin[id] = warea[id] = NULL;
}



void backend_title(const char *title) {
  if (wwin[display_target]) G.gtk_window_set_title(wwin[display_target], title);
}

void backend_present(void) {
  if (warea[display_target]) G.gtk_widget_queue_draw(warea[display_target]);
}

/* la fenêtre de l'IME suit le curseur de texte (coordonnées du widget, en pixels logiques) */
void backend_caret(void) {
  if (!im) return;
  int r[4] = {(int)(display_caret[0] / display_scale), (int)(display_caret[1] / display_scale), (int)(display_caret[2] / display_scale),
              (int)(display_caret[3] / display_scale)};
  G.gtk_im_context_set_cursor_location(im, r);
}

/* arbre d'accessibilité (version 8) : GTK 4 ne donne pas, par dlopen et sans sous-classe de
 * GtkAccessible, d'arbre à soi ; la zone de dessin porte le nœud qui a le focus (« rôle nom :
 * valeur », dans son libellé) et l'annonce quand le focus change */
static const char *const a11y_said[DISPLAY_A11Y_ROLES] = {"",       "fenêtre", "",      "bouton", "case à cocher", "bouton radio", "liste déroulante",
                                                          "texte",  "liste",   "élément", "progression", "curseur", "onglets", "onglet", "menu"};

void backend_a11y(int focus_moved) {
  display_a11y_node *n = display_a11y_find(display_a11y_focus);
  if (!n || !G.gtk_accessible_update_property || !area) return;
  char text[2 * DISPLAY_A11Y_TEXT + 64];
  snprintf(text, sizeof text, "%s%s%s%s%s%s", a11y_said[n->role], *a11y_said[n->role] ? " " : "", n->name ? n->name : "",
           (n->flags & 4) ? " (coché)" : "", n->value ? " : " : "", n->value ? n->value : "");
  G.gtk_accessible_update_property(area, 4 /* GTK_ACCESSIBLE_PROPERTY_LABEL */, text, -1);
  if (focus_moved && G.gtk_accessible_announce) G.gtk_accessible_announce(area, text, 1 /* MEDIUM */);
}

/* noms CSS des curseurs (gdk_cursor_new_from_name), dans l'ordre de display_cursor_names */
void backend_cursor(const char *name) {
  static const char *css[9] = {"default", "text", "pointer", "nwse-resize", "ew-resize", "ns-resize", "move", "wait", "not-allowed"};
  for (int i = 0; i < 9; i++)
    if (strcmp(name, display_cursor_names[i]) == 0 && warea[display_target]) G.gtk_widget_set_cursor_from_name(warea[display_target], css[i]);
}

void backend_clipboard_set(const char *text) { G.gdk_clipboard_set_text(G.gtk_widget_get_clipboard(area), text); }

void backend_clipboard_get(void) { G.gdk_clipboard_read_text_async(G.gtk_widget_get_clipboard(area), NULL, on_clipboard_text, NULL); }

static gboolean on_input(int fd, int cond, gp data) {
  (void)fd;
  (void)cond;
  (void)data;
  int r = display_serve_next();
  if (r == 0) exit(0);
  if (r < 0) exit(1);
  return 1;
}

static void load(void) {
  /* Linux et BSD ; macOS avec GTK 4 de Homebrew (make st-display-gtk ; par défaut, le dorsal Cocoa) */
  static const char *names[] = {"libgtk-4.so.1", "libgtk-4.1.dylib", "/opt/homebrew/lib/libgtk-4.1.dylib",
                                "/usr/local/lib/libgtk-4.1.dylib"};
  void *h = NULL;
  for (size_t i = 0; i < sizeof names / sizeof names[0] && !h; i++) h = dlopen(names[i], RTLD_NOW | RTLD_GLOBAL);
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
  SYM(gtk_widget_set_cursor_from_name);
  SYM(gtk_widget_set_focusable);
  SYM(gtk_widget_grab_focus);
  SYM(gtk_widget_add_controller);
  SYM(gtk_widget_get_scale_factor);
  SYM(gtk_widget_get_width);
  SYM(gtk_widget_get_height);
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
  SYM(gtk_im_multicontext_new);
  *(void **)&G.gtk_accessible_update_property = dlsym(h, "gtk_accessible_update_property");
  *(void **)&G.gtk_accessible_announce = dlsym(h, "gtk_accessible_announce");
  *(void **)&G.gtk_settings_get_default = dlsym(h, "gtk_settings_get_default");
  *(void **)&G.g_object_get = dlsym(h, "g_object_get");
  SYM(gtk_drop_target_new);
  SYM(gdk_file_list_get_type);
  SYM(gdk_file_list_get_files);
  SYM(g_value_get_boxed);
  SYM(g_file_get_path);
  SYM(g_slist_free);
  SYM(gtk_event_controller_key_set_im_context);
  SYM(gtk_im_context_set_client_widget);
  SYM(gtk_im_context_get_preedit_string);
  SYM(gtk_im_context_set_cursor_location);
  SYM(gtk_im_context_focus_in);
  SYM(gtk_im_context_focus_out);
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
  if (argc > 1 && strcmp(argv[1], "--headless") == 0) return display_run_headless();
  if (argc > 1) {
    fprintf(stderr, "usage: st-display [--headless]\n");
    return 2;
  }
  load();
  G.gtk_init();
  G.g_unix_fd_add(IN_FD, 1 | 16 | 8 /* G_IO_IN | G_IO_HUP | G_IO_ERR */, on_input, NULL);
  for (;;) G.g_main_context_iteration(NULL, 1);
}
