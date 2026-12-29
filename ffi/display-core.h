/* Cœur de l'assistant d'affichage st-display, commun aux dorsaux (GTK 4 : st-display.c ; Cocoa :
 * st-display-mac.m) : protocole (messages de la VM, événements vers elle), image de l'écran
 * (B G R x), dommages, défilement, empreinte, mode --headless. Le protocole est décrit en tête de
 * st-display.c. Un dorsal fournit la fenêtre (backend_*) et appelle display_* pour l'image et les
 * événements. */
#ifndef DISPLAY_CORE_H
#define DISPLAY_CORE_H

#include <stdint.h>

#define DISPLAY_MAX_SIDE 16384

/* l'image de l'écran, B G R x, iw × ih pixels (échelle de l'écran comprise) */
extern uint8_t *display_image;
extern int display_iw, display_ih, display_scale;
extern int display_headless;
/* version du protocole que la VM a annoncée dans son hello (3 : elle cumule les crans partiels) */
extern int display_vm_version;

void display_resize_image(int w, int h);

/* événements vers la VM (modificateurs : 1 Maj, 2 Ctrl, 4 Alt, 8 Super) */
void display_send_event(const char *kind, int n, const int64_t *ints);
void display_send_size(void);
void display_send_key(const char *name, int64_t codepoint, int mods, int down);
void display_send_mouse(const char *what, int64_t x, int64_t y, int button, int mods);
void display_send_focus(int in);
void display_send_clipboard(const char *text); /* NULL : rien */
/* saisie composée (version 5 de la VM) : texte en composition et curseur dedans (caractères), texte final */
void display_send_preedit(const char *text, int64_t cursor);
void display_send_commit(const char *text);
/* fichiers déposés depuis le système (chemins absolus), en (x, y) pixels de l'image */
#define DISPLAY_MAX_DROP 64
void display_send_drop(int64_t x, int64_t y, int n, const char *const *paths);
/* place du curseur de texte (x, y, l, h en pixels de l'image), donnée par la VM : fenêtre de l'IME */
extern int64_t display_caret[4];

/* fenêtres du système (version 7) : 0 = la principale ; display_target reçoit les messages de
 * dessin (display_image est son image) ; un dorsal pose display_from (la fenêtre d'où vient
 * l'événement) avant d'en envoyer un */
#define DISPLAY_MAX_WINDOWS 16
extern int display_target, display_from;
int display_window_open(int id);
const uint8_t *display_window_image(int id, int *iw, int *ih);
void display_resize_window(int id, int w, int h);
/* échelle par moniteur (étape 12) : la taille d'une fenêtre du système avec l'échelle de son
 * moniteur ; display_scale_of(id) : celle d'une fenêtre (0 : la principale, display_scale) */
void display_resize_window_scaled(int id, int w, int h, int scale);
int display_scale_of(int id);

/* arbre d'accessibilité (version 8) : nœuds posés par la VM ; états : 1 focus, 2 désactivé, 4 coché,
 * 8 choisi, 16 déplié ; rôle : indice dans display_a11y_roles ; bornes en pixels de l'image */
#define DISPLAY_A11Y_MAX 2048
#define DISPLAY_A11Y_TEXT 1024
#define DISPLAY_A11Y_ROLES 15
typedef struct {
  int64_t id, parent, flags, x, y, w, h;
  int role;
  char *name, *value;
} display_a11y_node;
extern display_a11y_node display_a11y[DISPLAY_A11Y_MAX];
extern int display_a11y_count;
extern int64_t display_a11y_focus;
extern const char *const display_a11y_roles[DISPLAY_A11Y_ROLES];
display_a11y_node *display_a11y_find(int64_t id);

/* une trame lue sur l'entrée standard et servie : 1 servie, 0 fin, -1 invalide */
int display_serve_next(void);
/* boucle du mode --headless (sans fenêtre) : rend le code de sortie */
int display_run_headless(void);

/* réglage « réduire les animations » du système (version 9) : le dorsal l'envoie à l'ouverture et
 * à chaque changement */
void display_send_motion(int reduced);
extern int display_reduced_motion;

/* fournis par le dorsal (jamais appelés en --headless) */
void backend_open(const char *title, int w, int h);
/* titre, présentation, forme du pointeur : pour la fenêtre display_target */
void backend_title(const char *title);
void backend_present(void);
/* une fenêtre du système de plus (id > 0) : sa taille arrive par display_resize_window */
void backend_open_window(int id, const char *title, int w, int h);
void backend_close_window(int id);
void backend_clipboard_set(const char *text);
/* forme du pointeur : l'un de display_cursor_names (arrow text hand resize resizeH resizeV move wait
 * forbidden), déjà vérifié */
void backend_cursor(const char *name);
extern const char *const display_cursor_names[9];
/* l'arbre d'accessibilité a changé (focus_moved : le focus aussi) */
void backend_a11y(int focus_moved);
/* le curseur de texte a bougé (display_caret) */
void backend_caret(void);
/* répond plus tard par display_send_clipboard */
void backend_clipboard_get(void);

#endif
