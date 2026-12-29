/* Écran natif de l'IHM native sous macOS : dorsal Cocoa (AppKit) de st-display, sans GTK ni rien à
 * installer. Même protocole et même cœur que le dorsal GTK (display-core.c ; protocole en tête de
 * st-display.c) : la VM lance ce programme sous le nom st-display et ne voit pas la différence.
 *
 * - Fenêtre : une NSWindow dont la vue dessine l'image de l'écran (B G R x, l'ordre de
 *   kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst : aucune conversion), sans lissage,
 *   à l'échelle Retina (backingScaleFactor : l'image est en pixels de l'écran).
 * - Entrée de la VM : un dispatch_source sur l'entrée standard, servi par la boucle d'AppKit.
 * - Touches : les noms de GDK que la VM connaît (Return, BackSpace, Left, Page_Up, F1…) pour les
 *   touches spéciales, sinon le point de code. ⌘ arrive comme Ctrl (⌘C, ⌘V, ⌘Q font ce qu'on
 *   attend sur Mac) ; ST_DISPLAY_CMD=super en fait une touche Super à part. Une touche ⌥ qui
 *   compose un caractère (⌥e…) envoie ce caractère, sans Alt.
 * - Souris : boutons numérotés comme GTK (1 gauche, 2 milieu, 3 droit) ; molette et pavé tactile
 *   en crans × 100 (10 points de défilement précis = un cran), le reste gardé pour la suite.
 * - Presse-papiers : NSPasteboard. Fermeture : la VM décide (elle répond par #close). */
#import <Cocoa/Cocoa.h>

#include "display-core.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int cmd_is_super;

@interface StView : NSView <NSTextInputClient>
/* numéro de la fenêtre du système (0 : la principale ; version 7 : les autres) */
@property int wid;
@end

@interface StDelegate : NSObject <NSWindowDelegate>
@end

static NSWindow *window;
static StView *view;
/* fenêtres du système (version 7) : wwin[0], wview[0] = window, view */
static NSWindow *wwin[DISPLAY_MAX_WINDOWS];
static StView *wview[DISPLAY_MAX_WINDOWS];
static StDelegate *delegate;
static double wheel_x, wheel_y;
static NSCursor *cursor;
/* saisie composée (VM de version 5) : texte en composition, et l'événement en cours (une commande
 * que l'IME ne prend pas, comme Retour ou Effacement, repart en touche) */
/* arbre d'accessibilité (version 8) : un élément par nœud, refait à chaque changement */
static NSMutableArray *a11y_elements;
static NSAccessibilityElement *a11y_focused;
static NSString *marked;
static NSEvent *current_key;

static int mods_of(NSEventModifierFlags f) {
  int m = 0;
  if (f & NSEventModifierFlagShift) m |= 1;
  if (f & NSEventModifierFlagControl) m |= 2;
  if (f & NSEventModifierFlagOption) m |= 4;
  if (f & NSEventModifierFlagCommand) m |= cmd_is_super ? 8 : 2;
  return m;
}

/* nom GDK d'une touche spéciale (codes virtuels du clavier Apple), NULL sinon */
static const char *special_name(unsigned short code, NSEventModifierFlags f) {
  switch (code) {
    case 36: return "Return";
    case 76: return "KP_Enter";
    case 48: return (f & NSEventModifierFlagShift) ? "ISO_Left_Tab" : "Tab";
    case 53: return "Escape";
    case 51: return "BackSpace";
    case 117: return "Delete";
    case 114: return "Insert"; /* Help */
    case 126: return "Up";
    case 125: return "Down";
    case 123: return "Left";
    case 124: return "Right";
    case 115: return "Home";
    case 119: return "End";
    case 116: return "Page_Up";
    case 121: return "Page_Down";
    case 122: return "F1";
    case 120: return "F2";
    case 99: return "F3";
    case 118: return "F4";
    case 96: return "F5";
    case 97: return "F6";
    case 98: return "F7";
    case 100: return "F8";
    case 101: return "F9";
    case 109: return "F10";
    case 103: return "F11";
    case 111: return "F12";
    default: return NULL;
  }
}

/* premier point de code d'une chaîne (paire de substitution comprise), 0 si vide */
static int64_t first_codepoint(NSString *s) {
  if (s.length == 0) return 0;
  unichar c = [s characterAtIndex:0];
  if (c >= 0xD800 && c < 0xDC00 && s.length > 1) {
    unichar d = [s characterAtIndex:1];
    if (d >= 0xDC00 && d < 0xE000) return 0x10000 + (((int64_t)c - 0xD800) << 10) + (d - 0xDC00);
  }
  return c;
}

static void send_key(NSEvent *e, int down) {
  NSEventModifierFlags f = e.modifierFlags;
  int mods = mods_of(f);
  const char *name = special_name(e.keyCode, f);
  if (name) {
    display_send_key(name, 0, mods, down);
    return;
  }
  int64_t cp;
  if (f & (NSEventModifierFlagControl | NSEventModifierFlagCommand)) {
    /* raccourci : la touche elle-même, pas le caractère de contrôle */
    cp = first_codepoint(e.charactersIgnoringModifiers);
  } else {
    cp = first_codepoint(e.characters);
    /* ⌥ a composé un autre caractère : c'est une saisie, pas Alt + touche */
    if ((f & NSEventModifierFlagOption) && cp != first_codepoint(e.charactersIgnoringModifiers)) mods &= ~4;
  }
  /* touche morte (rien encore), ou touche de fonction d'Apple sans nom GDK (zone privée F700) */
  if (cp == 0 || (cp >= 0xF700 && cp <= 0xF8FF)) return;
  display_send_key("", cp, mods, down);
}

/* une fenêtre du système autre que la principale : son image suit la taille de sa vue */
static void update_size_of(StView *v) {
  NSSize b = v.bounds.size;
  /* échelle du moniteur de cette fenêtre (étape 12) */
  int s = v.window ? (int)(v.window.backingScaleFactor + 0.5) : display_scale;
  if (s < 1) s = 1;
  display_resize_window_scaled(v.wid, (int)(b.width * s + 0.5), (int)(b.height * s + 0.5), s);
}

static void update_size(void) {
  if (!view) return;
  display_from = 0;
  int s = (int)(window.backingScaleFactor + 0.5);
  if (s < 1) s = 1;
  NSSize b = view.bounds.size;
  int w = (int)(b.width * s + 0.5), h = (int)(b.height * s + 0.5);
  if (s == display_scale && w == display_iw && h == display_ih && display_image) return;
  display_scale = s;
  display_resize_image(w, h);
  display_send_size();
}

@implementation StView

- (BOOL)acceptsFirstResponder {
  return YES;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)e {
  return YES;
}

- (BOOL)isOpaque {
  return YES;
}

/* forme du pointeur demandée par la VM (backend_cursor), sur toute la vue */
- (void)resetCursorRects {
  [self addCursorRect:self.bounds cursor:(cursor ?: [NSCursor arrowCursor])];
}

- (void)setFrameSize:(NSSize)size {
  [super setFrameSize:size];
  if (self.wid != 0) update_size_of(self);
  else update_size();
}

- (void)viewDidChangeBackingProperties {
  [super viewDidChangeBackingProperties];
  if (self.wid != 0) update_size_of(self);
  else update_size();
}

- (void)drawRect:(NSRect)dirty {
  int iw, ih;
  uint8_t *image = (uint8_t *)display_window_image(self.wid, &iw, &ih);
  if (!image) return;
  CGContextRef ctx = [NSGraphicsContext currentContext].CGContext;
  CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGContextRef bm = CGBitmapContextCreate(image, (size_t)iw, (size_t)ih, 8, (size_t)iw * 4, cs,
                                          kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
  CGImageRef img = bm ? CGBitmapContextCreateImage(bm) : NULL;
  if (img) {
    double w = (double)iw / display_scale_of(self.wid), h = (double)ih / display_scale_of(self.wid);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);
    /* vue non retournée : origine en bas ; le haut de l'image au haut de la vue */
    CGContextDrawImage(ctx, CGRectMake(0, self.bounds.size.height - h, w, h), img);
    CGImageRelease(img);
  }
  if (bm) CGContextRelease(bm);
  CGColorSpaceRelease(cs);
}

/* position du pointeur en pixels de l'image (origine en haut à gauche) */
- (NSPoint)pixelOf:(NSEvent *)e {
  NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
  double s = display_scale_of(self.wid);
  return NSMakePoint(p.x * s, (self.bounds.size.height - p.y) * s);
}

- (void)mouse:(const char *)what event:(NSEvent *)e button:(int)button {
  display_from = self.wid;
  NSPoint p = [self pixelOf:e];
  display_send_mouse(what, (int64_t)p.x, (int64_t)p.y, button, mods_of(e.modifierFlags));
}

/* boutons de GTK : 1 gauche, 2 milieu, 3 droit (NSEvent : 0 gauche, 1 droit, 2 milieu) */
static int gtk_button(NSEvent *e) {
  NSInteger b = e.buttonNumber;
  return b == 0 ? 1 : b == 1 ? 3 : b == 2 ? 2 : (int)b + 1;
}

- (void)mouseDown:(NSEvent *)e {
  [self.window makeFirstResponder:self];
  [self mouse:"down" event:e button:1];
}
- (void)mouseUp:(NSEvent *)e {
  [self mouse:"up" event:e button:1];
}
- (void)rightMouseDown:(NSEvent *)e {
  [self mouse:"down" event:e button:3];
}
- (void)rightMouseUp:(NSEvent *)e {
  [self mouse:"up" event:e button:3];
}
- (void)otherMouseDown:(NSEvent *)e {
  [self mouse:"down" event:e button:gtk_button(e)];
}
- (void)otherMouseUp:(NSEvent *)e {
  [self mouse:"up" event:e button:gtk_button(e)];
}
- (void)mouseMoved:(NSEvent *)e {
  [self mouse:"move" event:e button:0];
}
- (void)mouseDragged:(NSEvent *)e {
  [self mouse:"move" event:e button:0];
}
- (void)rightMouseDragged:(NSEvent *)e {
  [self mouse:"move" event:e button:0];
}
- (void)otherMouseDragged:(NSEvent *)e {
  [self mouse:"move" event:e button:0];
}

/* crans × 100 ; défilement précis (pavé tactile) : 10 points = un cran. Une VM de version 3 cumule
 * elle-même les parts de cran (défilement au pixel près) ; pour une plus ancienne, le reste attend
 * l'événement suivant, car elle compte au moins un cran par message non nul */
- (void)scrollWheel:(NSEvent *)e {
  display_from = self.wid;
  double k = e.hasPreciseScrollingDeltas ? 10 : 100;
  wheel_x -= e.scrollingDeltaX * k;
  wheel_y -= e.scrollingDeltaY * k;
  int64_t q = display_vm_version >= 3 ? 1 : 100;
  int64_t dx = (int64_t)(wheel_x / q) * q, dy = (int64_t)(wheel_y / q) * q;
  if (dx == 0 && dy == 0) return;
  wheel_x -= (double)dx;
  wheel_y -= (double)dy;
  NSPoint p = [self pixelOf:e];
  int64_t v[5] = {dx, dy, (int64_t)p.x, (int64_t)p.y, mods_of(e.modifierFlags)};
  display_send_event("wheel", 5, v);
}

- (void)keyDown:(NSEvent *)e {
  NSEventModifierFlags f = e.modifierFlags;
  display_from = self.wid;
  /* une VM de version 5 : les caractères passent par l'IME (touches mortes, composition) ; raccourcis
     et touches spéciales restent des touches */
  if (display_vm_version >= 5 && !(f & (NSEventModifierFlagControl | NSEventModifierFlagCommand)) &&
      (marked.length > 0 || !special_name(e.keyCode, f))) {
    current_key = e;
    [self interpretKeyEvents:@[ e ]];
    current_key = nil;
    return;
  }
  send_key(e, 1);
}

/* --- accessibilité (VM de version 8) : les nœuds de la VM, enfants de la vue principale */

- (NSArray *)accessibilityChildren {
  return self.wid == 0 && a11y_elements ? [a11y_elements filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id e, NSDictionary *b) {
    return [e accessibilityParent] == self;
  }]]
                                        : [super accessibilityChildren];
}

- (id)accessibilityFocusedUIElement {
  return self.wid == 0 && a11y_focused ? a11y_focused : [super accessibilityFocusedUIElement];
}

/* --- fichiers déposés depuis le Finder (VM de version 6) */

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info {
  return display_vm_version >= 6 ? NSDragOperationCopy : NSDragOperationNone;
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info {
  if (display_vm_version < 6) return NO;
  display_from = self.wid;
  NSArray<NSURL *> *urls = [info.draggingPasteboard readObjectsForClasses:@[ [NSURL class] ]
                                                                  options:@{NSPasteboardURLReadingFileURLsOnlyKey : @YES}];
  const char *paths[DISPLAY_MAX_DROP];
  int n = 0;
  for (NSURL *u in urls) {
    if (n >= DISPLAY_MAX_DROP) break;
    if (u.fileURL && u.path) paths[n++] = u.path.UTF8String;
  }
  NSPoint p = [self convertPoint:info.draggingLocation fromView:nil];
  display_send_drop((int64_t)(p.x * display_scale), (int64_t)((self.bounds.size.height - p.y) * display_scale), n, paths);
  return n > 0;
}

/* --- NSTextInputClient : saisie composée */

static NSString *plain_string(id s) { return [s isKindOfClass:[NSAttributedString class]] ? [(NSAttributedString *)s string] : (NSString *)s; }

- (void)insertText:(id)s replacementRange:(NSRange)r {
  NSString *t = plain_string(s);
  if (marked.length > 0) display_send_preedit("", 0);
  marked = nil;
  if (t.length > 0) display_send_commit(t.UTF8String);
}

- (void)setMarkedText:(id)s selectedRange:(NSRange)sel replacementRange:(NSRange)r {
  marked = [plain_string(s) copy];
  display_send_preedit(marked.UTF8String ?: "", (int64_t)sel.location);
}

- (void)unmarkText {
  if (marked.length > 0) display_send_commit(marked.UTF8String);
  marked = nil;
  display_send_preedit("", 0);
}

- (BOOL)hasMarkedText {
  return marked.length > 0;
}

- (NSRange)markedRange {
  return marked.length > 0 ? NSMakeRange(0, marked.length) : NSMakeRange(NSNotFound, 0);
}

- (NSRange)selectedRange {
  return NSMakeRange(marked.length, 0);
}

- (NSArray<NSAttributedStringKey> *)validAttributesForMarkedText {
  return @[];
}

- (NSAttributedString *)attributedSubstringForProposedRange:(NSRange)r actualRange:(NSRangePointer)actual {
  return nil;
}

- (NSUInteger)characterIndexForPoint:(NSPoint)p {
  return NSNotFound;
}

/* la fenêtre de l'IME se place sous le curseur de texte de la VM (display_caret, pixels de l'image) */
- (NSRect)firstRectForCharacterRange:(NSRange)r actualRange:(NSRangePointer)actual {
  double s = display_scale;
  NSRect v = NSMakeRect(display_caret[0] / s, self.bounds.size.height - (display_caret[1] + display_caret[3]) / s, display_caret[2] / s,
                        display_caret[3] / s);
  return [self.window convertRectToScreen:[self convertRect:v toView:nil]];
}

/* une commande que l'IME ne prend pas (Retour, Effacement, flèches…) : la touche telle quelle */
- (void)doCommandBySelector:(SEL)sel {
  if (current_key) send_key(current_key, 1);
}

- (void)keyUp:(NSEvent *)e {
  display_from = self.wid;
  send_key(e, 0);
}

/* ⌘ + touche passe d'abord par ici (équivalents de menu) : la VM la reçoit comme une touche */
- (BOOL)performKeyEquivalent:(NSEvent *)e {
  if (self.window.isKeyWindow && self.window.firstResponder == self && (e.modifierFlags & NSEventModifierFlagCommand)) {
    display_from = self.wid;
    send_key(e, 1);
    return YES;
  }
  return [super performKeyEquivalent:e];
}

@end

@implementation StDelegate

static int wid_of(NSWindow *w) { return [w.contentView isKindOfClass:[StView class]] ? ((StView *)w.contentView).wid : 0; }

- (BOOL)windowShouldClose:(NSWindow *)w {
  display_from = wid_of(w);
  display_send_event("close", 0, NULL);
  return NO; /* la VM décide : elle répond par #close */
}

- (void)windowDidBecomeKey:(NSNotification *)n {
  display_from = wid_of(n.object);
  display_send_focus(1);
}

- (void)windowDidResignKey:(NSNotification *)n {
  display_from = wid_of(n.object);
  display_send_focus(0);
}

- (void)windowDidChangeBackingProperties:(NSNotification *)n {
  if (wid_of(n.object) != 0) update_size_of((StView *)((NSWindow *)n.object).contentView);
  else update_size();
}

/* menu de l'application : Quitter demande la fermeture à la VM, comme le bouton de la fenêtre */
- (void)quit:(id)sender {
  display_from = 0;
  display_send_event("close", 0, NULL);
}

@end

/* --- le dorsal (display-core.h) */

void backend_open(const char *title, int w, int h) {
  NSRect r = NSMakeRect(0, 0, w, h);
  NSWindowStyleMask style =
      NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
  window = [[NSWindow alloc] initWithContentRect:r styleMask:style backing:NSBackingStoreBuffered defer:NO];
  window.releasedWhenClosed = NO;
  window.title = [NSString stringWithUTF8String:title] ?: @"";
  window.acceptsMouseMovedEvents = YES;
  window.delegate = delegate;
  view = [[StView alloc] initWithFrame:r];
  [view registerForDraggedTypes:@[ NSPasteboardTypeFileURL ]];
  window.contentView = view;
  [window center];
  [window makeKeyAndOrderFront:nil];
  [window makeFirstResponder:view];
  [NSApp activateIgnoringOtherApps:YES];
  wwin[0] = window, wview[0] = view;
  update_size();
  /* « réduire les animations » (version 9), suivi */
  NSWorkspace *ws = [NSWorkspace sharedWorkspace];
  display_send_motion(ws.accessibilityDisplayShouldReduceMotion);
  [ws.notificationCenter addObserverForName:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification
                                     object:nil
                                      queue:[NSOperationQueue mainQueue]
                                 usingBlock:^(NSNotification *note) {
                                   (void)note;
                                   display_send_motion([NSWorkspace sharedWorkspace].accessibilityDisplayShouldReduceMotion);
                                 }];
}

void backend_open_window(int id, const char *title, int w, int h) {
  NSRect r = NSMakeRect(0, 0, w, h);
  NSWindowStyleMask style =
      NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
  NSWindow *win = [[NSWindow alloc] initWithContentRect:r styleMask:style backing:NSBackingStoreBuffered defer:NO];
  win.releasedWhenClosed = NO;
  win.title = [NSString stringWithUTF8String:title] ?: @"";
  win.acceptsMouseMovedEvents = YES;
  StView *v = [[StView alloc] initWithFrame:r];
  v.wid = id;
  win.contentView = v;
  wwin[id] = win, wview[id] = v;
  win.delegate = delegate;
  [win cascadeTopLeftFromPoint:NSMakePoint(window.frame.origin.x + 40, window.frame.origin.y + window.frame.size.height - 40)];
  [win makeKeyAndOrderFront:nil];
  [win makeFirstResponder:v];
  update_size_of(v);
}

void backend_close_window(int id) {
  NSWindow *win = wwin[id];
  wwin[id] = nil, wview[id] = nil;
  win.delegate = nil;
  [win close];
}

void backend_title(const char *title) { wwin[display_target].title = [NSString stringWithUTF8String:title] ?: @""; }

void backend_present(void) { wview[display_target].needsDisplay = YES; }

static NSAccessibilityRole mac_role(int r) {
  switch (r) {
  case 1: return NSAccessibilityGroupRole;
  case 2: return NSAccessibilityStaticTextRole;
  case 3: return NSAccessibilityButtonRole;
  case 4: return NSAccessibilityCheckBoxRole;
  case 5: return NSAccessibilityRadioGroupRole;
  case 6: return NSAccessibilityPopUpButtonRole;
  case 7: return NSAccessibilityTextAreaRole;
  case 8: return NSAccessibilityListRole;
  case 9: return NSAccessibilityStaticTextRole;
  case 10: return NSAccessibilityProgressIndicatorRole;
  case 11: return NSAccessibilitySliderRole;
  case 12: return NSAccessibilityTabGroupRole;
  case 13: return NSAccessibilityRadioButtonRole;
  case 14: return NSAccessibilityMenuRole;
  default: return NSAccessibilityGroupRole;
  }
}

/* les éléments refaits d'après les nœuds : bornes en pixels de l'image, vers l'écran */
void backend_a11y(int focus_moved) {
  if (!view) return;
  NSMutableArray *els = [NSMutableArray arrayWithCapacity:(NSUInteger)display_a11y_count];
  NSMutableDictionary *byId = [NSMutableDictionary dictionary];
  double sc = display_scale;
  for (int i = 0; i < display_a11y_count; i++) {
    display_a11y_node *n = &display_a11y[i];
    NSRect v = NSMakeRect(n->x / sc, view.bounds.size.height - (n->y + n->h) / sc, n->w / sc, n->h / sc);
    NSRect f = [view.window convertRectToScreen:[view convertRect:v toView:nil]];
    NSString *label = n->name ? [NSString stringWithUTF8String:n->name] : nil;
    NSAccessibilityElement *e = [NSAccessibilityElement accessibilityElementWithRole:mac_role(n->role) frame:f label:label parent:view];
    if (n->value) e.accessibilityValue = [NSString stringWithUTF8String:n->value];
    else if (n->role == 4) e.accessibilityValue = @((n->flags & 4) ? 1 : 0);
    e.accessibilityEnabled = !(n->flags & 2);
    [els addObject:e];
    byId[@(n->id)] = e;
  }
  for (int i = 0; i < display_a11y_count; i++) {
    NSAccessibilityElement *p = byId[@(display_a11y[i].parent)];
    if (p) [(NSAccessibilityElement *)els[(NSUInteger)i] setAccessibilityParent:p];
  }
  for (int i = 0; i < display_a11y_count; i++) {
    NSAccessibilityElement *e = els[(NSUInteger)i];
    NSMutableArray *kids = [NSMutableArray array];
    for (int j = 0; j < display_a11y_count; j++)
      if (display_a11y[j].parent == display_a11y[i].id) [kids addObject:els[(NSUInteger)j]];
    if (kids.count) e.accessibilityChildren = kids;
  }
  a11y_elements = els;
  a11y_focused = byId[@(display_a11y_focus)];
  if (a11y_focused) a11y_focused.accessibilityFocused = YES;
  if (focus_moved && a11y_focused) NSAccessibilityPostNotification(a11y_focused, NSAccessibilityFocusedUIElementChangedNotification);
  else NSAccessibilityPostNotification(view, NSAccessibilityLayoutChangedNotification);
}

/* l'IME redemande sa place (firstRectForCharacterRange) */
void backend_caret(void) { [view.inputContext invalidateCharacterCoordinates]; }

/* NSCursor d'après le nom (ordre de display_cursor_names) ; ni oblique ni attente publics dans AppKit :
 * croix et flèche */
void backend_cursor(const char *name) {
  NSCursor *c = [NSCursor arrowCursor];
  if (strcmp(name, "text") == 0) c = [NSCursor IBeamCursor];
  else if (strcmp(name, "hand") == 0) c = [NSCursor pointingHandCursor];
  else if (strcmp(name, "resize") == 0) c = [NSCursor crosshairCursor];
  else if (strcmp(name, "resizeH") == 0) c = [NSCursor resizeLeftRightCursor];
  else if (strcmp(name, "resizeV") == 0) c = [NSCursor resizeUpDownCursor];
  else if (strcmp(name, "move") == 0) c = [NSCursor openHandCursor];
  else if (strcmp(name, "forbidden") == 0) c = [NSCursor operationNotAllowedCursor];
  cursor = c;
  if (wwin[display_target]) [wwin[display_target] invalidateCursorRectsForView:wview[display_target]];
  [c set];
}

void backend_clipboard_set(const char *text) {
  NSString *s = [NSString stringWithUTF8String:text];
  if (!s) return;
  NSPasteboard *pb = [NSPasteboard generalPasteboard];
  [pb clearContents];
  [pb setString:s forType:NSPasteboardTypeString];
}

void backend_clipboard_get(void) {
  NSString *s = [[NSPasteboard generalPasteboard] stringForType:NSPasteboardTypeString];
  display_send_clipboard(s ? s.UTF8String : NULL);
}

static void make_menu(void) {
  NSMenu *bar = [[NSMenu alloc] init];
  NSMenuItem *appItem = [[NSMenuItem alloc] init];
  [bar addItem:appItem];
  NSMenu *appMenu = [[NSMenu alloc] init];
  /* sans équivalent clavier : ⌘Q va à la VM (Ctrl-Q du bureau) */
  NSMenuItem *quit = [[NSMenuItem alloc] initWithTitle:@"Quitter" action:@selector(quit:) keyEquivalent:@""];
  quit.target = delegate;
  [appMenu addItem:quit];
  appItem.submenu = appMenu;
  NSApp.mainMenu = bar;
}

int main(int argc, char **argv) {
  if (argc > 1 && strcmp(argv[1], "--headless") == 0) return display_run_headless();
  if (argc > 1) {
    fprintf(stderr, "usage: st-display [--headless]\n");
    return 2;
  }
  const char *cmd = getenv("ST_DISPLAY_CMD");
  cmd_is_super = cmd && strcmp(cmd, "super") == 0;
  @autoreleasepool {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    delegate = [[StDelegate alloc] init];
    make_menu();
    dispatch_source_t input = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(input, ^{
      int r = display_serve_next();
      if (r == 0) exit(0);
      if (r < 0) exit(1);
    });
    dispatch_resume(input);
    [NSApp run];
  }
  return 0;
}
