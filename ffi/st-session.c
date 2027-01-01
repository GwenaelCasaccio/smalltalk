/* st-session: the Wayland compositor of the VM as the session on a Linux virtual terminal
 * (issue #672, design in docs/wayland.md, "Running as the session").
 *
 * What needs the kernel is here; the compositor, the keymaps and the cursor stay in the VM:
 *   - logind through sd-bus: TakeControl of the session, TakeDevice for the DRM card and the input
 *     devices, PauseDevice / ResumeDevice on a VT switch, SwitchTo for Ctrl-Alt-Fn;
 *   - DRM/KMS with raw ioctls (kernel uapi headers only): the connector and its preferred mode, two
 *     dumb buffers, page flips, the flip-complete event;
 *   - libinput on the session's udev seat, devices opened through logind.
 * libsystemd, libudev and libinput are loaded by dlopen without their headers (as st-display loads
 * GTK): the program builds with a C compiler and the kernel headers, and needs at run time only
 * libsystemd.so.0, libudev.so.1 and libinput.so.10.
 *
 * The VM connects nothing: it listens on a Unix socket, starts this program with --socket PATH, and
 * the two speak Wire frames (wire.c: 4-byte big-endian length, then a base Wire value). Descriptors
 * pass on that socket (SCM_RIGHTS).
 *
 * Messages from the VM (arrays, first a symbol):
 *   {#hello. version}                    the VM's protocol version
 *   {#buffer. width. height. stride}     + one descriptor: the VM's shared memory of the frame
 *                                        (B G R x rows, stride bytes apart), mapped read-only here
 *   {#frame. seq. rects}                 rects = {x. y. w. h. x. y. w. h…} (at most 64 rectangles):
 *                                        rows the VM wrote; copied into the back dumb buffer, then a
 *                                        page flip; answered by {#flipped. seq. usec}
 *   {#switch. n}                         SwitchTo VT n (1-63)
 *   {#quit}                              ends the session cleanly
 *   only with --fake:
 *   {#checksum}                          → {#checksum. FNV-1a of the B G R bytes of the front buffer}
 *   {#inject. event}                     the event comes back as input (tests of the input path)
 *   {#fakeActive. bool}                  as a VT switch away (false) and back (true)
 * Messages to the VM:
 *   {#hello. version. 'st-session'}
 *   {#output. name. width. height. refresh mHz. mm width. mm height}
 *   {#flipped. seq. usec}                the frame seq is on the screen (vblank time, microseconds)
 *   {#active. bool}                      the VT was switched away (false) or back (true): no frame
 *                                        is shown while inactive; everything is repainted after
 *   {#key. evdev code. pressed}          {#button. evdev code. pressed}
 *   {#motion. dx. dy}                    relative, in 1/256 pixel
 *   {#motionAbsolute. x. y}              output pixels
 *   {#axis. axis (0 vertical, 1 horizontal). value × 100. source (1 wheel, 2 finger, 3 continuous)}
 *   {#device. #added|#removed. name. kinds}   kinds: #keyboard #pointer #touchpad
 *   {#error. text}                       before exiting on a failure
 *
 * Safety: Ctrl-Alt-Backspace always ends the session here, whatever the VM does; Ctrl-Alt-Fn
 * switches VT here; the VM closing its socket, SIGTERM, SIGINT and --timeout end it too. Ending
 * restores the CRTC as it was, releases the devices and the session's control: logind then gives the
 * VT back to the text console. If this program is killed, logind does the same when its bus
 * connection drops.
 *
 * Other modes: --fake WxH (no logind, no DRM, no input: memory buffers and a timer as vblank, for
 * tests without a GPU), --probe (read-only: the logind session and the DRM connectors, nothing is
 * taken or changed). */
#define _GNU_SOURCE
#include "wire.h"

#include <dirent.h>
#include <dlfcn.h>
#include <drm/drm.h>
#include <drm/drm_mode.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input-event-codes.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#define SESSION_VERSION 1
#define MAX_RECTS 64
#define MAX_SIDE 8192
#define MAX_SHM (1024L * 1024 * 1024)
#define OUT_LIMIT (1024 * 1024)
#define MAX_FDS 4

typedef struct {
  int x, y, w, h;
} rect;

typedef struct {
  uint32_t fb_id, handle, pitch;
  uint8_t *map;
  size_t size;
} fbuf;

static struct {
  /* the VM */
  int sock;
  uint8_t in[4 + WIRE_FRAME_LIMIT];
  size_t inlen;
  int fds[MAX_FDS];
  int nfds;
  uint8_t *out;
  size_t outlen, outcap;
  int dropped;
  int vm_version;
  /* modes */
  int fake, quit, exit_code;
  int64_t deadline_ms;
  int fake_refresh_mhz;
  int64_t fake_flip_at;
  /* output */
  char name[48];
  int width, height, refresh_mhz, mm_w, mm_h;
  int active;
  /* the VM's shared memory */
  uint8_t *shm;
  size_t shm_size;
  int shm_stride;
  /* scan-out buffers */
  fbuf fb[2];
  int front;
  int flip_pending, full_pending;
  int64_t flip_seq, flips;
  rect prev[MAX_RECTS];
  int nprev;
  rect pend[MAX_RECTS];
  int npend, has_pend;
  int64_t pend_seq;
  /* DRM */
  int drm_fd;
  dev_t drm_dev;
  uint32_t conn_id, crtc_id;
  struct drm_mode_modeinfo mode;
  struct drm_mode_crtc saved;
  int have_saved;
  /* keys held, for the helper's own shortcuts */
  int ctrl, alt;
  /* log */
  FILE *log;
} S;

/* ------------------------------------------------------------------------------------------------ */
/* log */

static void logf_(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void logf_(const char *fmt, ...) {
  va_list ap;
  FILE *f = S.log ? S.log : stderr;
  struct timespec ts;
  clock_gettime(CLOCK_REALTIME, &ts);
  struct tm tm;
  localtime_r(&ts.tv_sec, &tm);
  fprintf(f, "%02d:%02d:%02d.%03ld st-session: ", tm.tm_hour, tm.tm_min, tm.tm_sec, ts.tv_nsec / 1000000);
  va_start(ap, fmt);
  vfprintf(f, fmt, ap);
  va_end(ap);
  fputc('\n', f);
  fflush(f);
}

static void flip_done(int64_t usec);

static int64_t now_ms(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static int64_t now_us(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (int64_t)ts.tv_sec * 1000000 + ts.tv_nsec / 1000;
}

/* ------------------------------------------------------------------------------------------------ */
/* messages to the VM: queued, written without waiting (a VM that stops reading never blocks the
 * helper, so Ctrl-Alt-Backspace keeps working); beyond OUT_LIMIT bytes waiting, events are dropped */

static void flush_out(void) {
  while (S.outlen > 0 && S.sock >= 0) {
    ssize_t k = send(S.sock, S.out, S.outlen, MSG_DONTWAIT | MSG_NOSIGNAL);
    if (k < 0 && errno == EINTR) continue;
    if (k < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) return;
    if (k <= 0) {
      logf_("the VM's socket is gone");
      S.outlen = 0;
      S.quit = 1;
      return;
    }
    memmove(S.out, S.out + k, S.outlen - (size_t)k);
    S.outlen -= (size_t)k;
  }
}

static void send_buf(wbuf *b) {
  if (b->failed || b->len > WIRE_FRAME_LIMIT) return;
  if (S.outlen + b->len + 4 > OUT_LIMIT) {
    if (!S.dropped++) logf_("the VM does not read: events dropped");
    return;
  }
  if (S.outlen + b->len + 4 > S.outcap) {
    size_t cap = S.outcap ? S.outcap : 65536;
    while (cap < S.outlen + b->len + 4) cap *= 2;
    uint8_t *p = realloc(S.out, cap);
    if (!p) return;
    S.out = p;
    S.outcap = cap;
  }
  uint8_t *h = S.out + S.outlen;
  h[0] = (uint8_t)(b->len >> 24);
  h[1] = (uint8_t)(b->len >> 16);
  h[2] = (uint8_t)(b->len >> 8);
  h[3] = (uint8_t)b->len;
  memcpy(h + 4, b->p, b->len);
  S.outlen += b->len + 4;
  S.dropped = 0;
  flush_out();
}

static void send_ints(const char *kind, int n, const int64_t *v) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, (size_t)n + 1);
  wire_sym(&b, kind);
  for (int i = 0; i < n; i++) wire_int(&b, v[i]);
  send_buf(&b);
  wbuf_free(&b);
}

static void send_active(int active) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 2);
  wire_sym(&b, "active");
  wire_bool(&b, active);
  send_buf(&b);
  wbuf_free(&b);
}

static void send_error(const char *text) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 2);
  wire_sym(&b, "error");
  wire_str(&b, text);
  send_buf(&b);
  wbuf_free(&b);
}

static void send_output(void) {
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 7);
  wire_sym(&b, "output");
  wire_str(&b, S.name);
  wire_int(&b, S.width);
  wire_int(&b, S.height);
  wire_int(&b, S.refresh_mhz);
  wire_int(&b, S.mm_w);
  wire_int(&b, S.mm_h);
  send_buf(&b);
  wbuf_free(&b);
}

/* a failure: told to the VM and to the log, then the session ends */
static void fail(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void fail(const char *fmt, ...) {
  char text[512];
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(text, sizeof text, fmt, ap);
  va_end(ap);
  logf_("%s", text);
  send_error(text);
  S.quit = 1;
  S.exit_code = 1;
}

/* ------------------------------------------------------------------------------------------------ */
/* sd-bus, libudev and libinput by dlopen (declarations of what is used, without the headers) */

typedef struct sd_bus sd_bus;
typedef struct sd_bus_message sd_bus_message;
typedef struct sd_bus_slot sd_bus_slot;
typedef struct {
  const char *name;
  const char *message;
  int need_free;
} sd_bus_error;
typedef int (*sd_bus_message_handler_t)(sd_bus_message *m, void *userdata, sd_bus_error *ret_error);

static struct {
  int (*open_system)(sd_bus **);
  int (*call_method)(sd_bus *, const char *, const char *, const char *, const char *, sd_bus_error *, sd_bus_message **,
                     const char *, ...);
  int (*message_read)(sd_bus_message *, const char *, ...);
  sd_bus_message *(*message_unref)(sd_bus_message *);
  void (*error_free)(sd_bus_error *);
  int (*get_property)(sd_bus *, const char *, const char *, const char *, const char *, sd_bus_error *, sd_bus_message **,
                      const char *);
  int (*get_property_trivial)(sd_bus *, const char *, const char *, const char *, const char *, sd_bus_error *, char, void *);
  int (*get_property_string)(sd_bus *, const char *, const char *, const char *, const char *, sd_bus_error *, char **);
  int (*match_signal)(sd_bus *, sd_bus_slot **, const char *, const char *, const char *, const char *, sd_bus_message_handler_t,
                      void *);
  int (*get_fd)(sd_bus *);
  int (*get_events)(sd_bus *);
  int (*get_timeout)(sd_bus *, uint64_t *);
  int (*process)(sd_bus *, sd_bus_message **);
  int (*flush)(sd_bus *);
  sd_bus *(*flush_close_unref)(sd_bus *);
} B;

struct udev;
struct libinput;
struct libinput_event;
struct libinput_device;
struct libinput_interface {
  int (*open_restricted)(const char *path, int flags, void *user_data);
  void (*close_restricted)(int fd, void *user_data);
};

enum {
  LI_DEVICE_ADDED = 1,
  LI_DEVICE_REMOVED = 2,
  LI_KEYBOARD_KEY = 300,
  LI_POINTER_MOTION = 400,
  LI_POINTER_MOTION_ABSOLUTE = 401,
  LI_POINTER_BUTTON = 402,
  LI_POINTER_AXIS = 403,
  LI_CAP_KEYBOARD = 0,
  LI_CAP_POINTER = 1
};

static struct {
  struct udev *(*udev_new)(void);
  struct udev *(*udev_unref)(struct udev *);
  struct libinput *(*create)(const struct libinput_interface *, void *, struct udev *);
  int (*assign_seat)(struct libinput *, const char *);
  int (*get_fd)(struct libinput *);
  int (*dispatch)(struct libinput *);
  struct libinput_event *(*get_event)(struct libinput *);
  int (*event_type)(struct libinput_event *);
  void (*event_destroy)(struct libinput_event *);
  struct libinput_device *(*event_device)(struct libinput_event *);
  void *(*keyboard_event)(struct libinput_event *);
  uint32_t (*key)(void *);
  int (*key_state)(void *);
  void *(*pointer_event)(struct libinput_event *);
  double (*dx)(void *);
  double (*dy)(void *);
  double (*abs_x)(void *, uint32_t);
  double (*abs_y)(void *, uint32_t);
  uint32_t (*button)(void *);
  int (*button_state)(void *);
  int (*has_axis)(void *, int);
  double (*axis_value)(void *, int);
  int (*axis_source)(void *);
  const char *(*device_name)(struct libinput_device *);
  int (*has_capability)(struct libinput_device *, int);
  int (*tap_finger_count)(struct libinput_device *);
  int (*tap_set_enabled)(struct libinput_device *, int);
  int (*suspend)(struct libinput *);
  int (*resume)(struct libinput *);
  struct libinput *(*unref)(struct libinput *);
} L;

static sd_bus *bus;
static char session_path[256], seat_path[256], seat_name[64];
static int have_control;
static struct udev *udev;
static struct libinput *li;

#define SYM(lib, field, name)                                         \
  do {                                                                \
    *(void **)(&field) = dlsym(lib, name);                            \
    if (!field) return (snprintf(missing, sizeof missing, "%s", name), -1); \
  } while (0)

static char missing[128];

static int load_sdbus(void) {
  void *h = dlopen("libsystemd.so.0", RTLD_NOW | RTLD_LOCAL);
  if (!h) return (snprintf(missing, sizeof missing, "libsystemd.so.0"), -1);
  SYM(h, B.open_system, "sd_bus_open_system");
  SYM(h, B.call_method, "sd_bus_call_method");
  SYM(h, B.message_read, "sd_bus_message_read");
  SYM(h, B.message_unref, "sd_bus_message_unref");
  SYM(h, B.error_free, "sd_bus_error_free");
  SYM(h, B.get_property, "sd_bus_get_property");
  SYM(h, B.get_property_trivial, "sd_bus_get_property_trivial");
  SYM(h, B.get_property_string, "sd_bus_get_property_string");
  SYM(h, B.match_signal, "sd_bus_match_signal");
  SYM(h, B.get_fd, "sd_bus_get_fd");
  SYM(h, B.get_events, "sd_bus_get_events");
  SYM(h, B.get_timeout, "sd_bus_get_timeout");
  SYM(h, B.process, "sd_bus_process");
  SYM(h, B.flush, "sd_bus_flush");
  SYM(h, B.flush_close_unref, "sd_bus_flush_close_unref");
  return 0;
}

static int load_libinput(void) {
  void *u = dlopen("libudev.so.1", RTLD_NOW | RTLD_LOCAL);
  if (!u) return (snprintf(missing, sizeof missing, "libudev.so.1"), -1);
  SYM(u, L.udev_new, "udev_new");
  SYM(u, L.udev_unref, "udev_unref");
  void *h = dlopen("libinput.so.10", RTLD_NOW | RTLD_LOCAL);
  if (!h) return (snprintf(missing, sizeof missing, "libinput.so.10"), -1);
  SYM(h, L.create, "libinput_udev_create_context");
  SYM(h, L.assign_seat, "libinput_udev_assign_seat");
  SYM(h, L.get_fd, "libinput_get_fd");
  SYM(h, L.dispatch, "libinput_dispatch");
  SYM(h, L.get_event, "libinput_get_event");
  SYM(h, L.event_type, "libinput_event_get_type");
  SYM(h, L.event_destroy, "libinput_event_destroy");
  SYM(h, L.event_device, "libinput_event_get_device");
  SYM(h, L.keyboard_event, "libinput_event_get_keyboard_event");
  SYM(h, L.key, "libinput_event_keyboard_get_key");
  SYM(h, L.key_state, "libinput_event_keyboard_get_key_state");
  SYM(h, L.pointer_event, "libinput_event_get_pointer_event");
  SYM(h, L.dx, "libinput_event_pointer_get_dx");
  SYM(h, L.dy, "libinput_event_pointer_get_dy");
  SYM(h, L.abs_x, "libinput_event_pointer_get_absolute_x_transformed");
  SYM(h, L.abs_y, "libinput_event_pointer_get_absolute_y_transformed");
  SYM(h, L.button, "libinput_event_pointer_get_button");
  SYM(h, L.button_state, "libinput_event_pointer_get_button_state");
  SYM(h, L.has_axis, "libinput_event_pointer_has_axis");
  SYM(h, L.axis_value, "libinput_event_pointer_get_axis_value");
  SYM(h, L.axis_source, "libinput_event_pointer_get_axis_source");
  SYM(h, L.device_name, "libinput_device_get_name");
  SYM(h, L.has_capability, "libinput_device_has_capability");
  SYM(h, L.tap_finger_count, "libinput_device_config_tap_get_finger_count");
  SYM(h, L.tap_set_enabled, "libinput_device_config_tap_set_enabled");
  SYM(h, L.suspend, "libinput_suspend");
  SYM(h, L.resume, "libinput_resume");
  SYM(h, L.unref, "libinput_unref");
  return 0;
}

static const char *LOGIN1 = "org.freedesktop.login1";

static const char *bus_err(sd_bus_error *e, int r) {
  static char text[256];
  snprintf(text, sizeof text, "%s", e->message ? e->message : strerror(-r));
  B.error_free(e);
  return text;
}

/* the logind session of this process (else $XDG_SESSION_ID), its seat; 0 or -1 (logged) */
static int find_session(int quiet) {
  sd_bus_error e = {0};
  sd_bus_message *m = NULL;
  const char *path = NULL;
  int r = B.call_method(bus, LOGIN1, "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "GetSessionByPID", &e, &m, "u",
                        (uint32_t)getpid());
  if (r < 0) {
    const char *why = bus_err(&e, r);
    const char *id = getenv("XDG_SESSION_ID");
    if (!id || !*id) {
      if (!quiet) fail("no logind session for this process (%s), and no XDG_SESSION_ID", why);
      return -1;
    }
    sd_bus_error e2 = {0};
    r = B.call_method(bus, LOGIN1, "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "GetSession", &e2, &m, "s", id);
    if (r < 0) {
      if (!quiet) fail("no logind session %s: %s", id, bus_err(&e2, r));
      return -1;
    }
  }
  if (B.message_read(m, "o", &path) < 0 || strlen(path) >= sizeof session_path) {
    B.message_unref(m);
    if (!quiet) fail("logind: bad session path");
    return -1;
  }
  snprintf(session_path, sizeof session_path, "%s", path);
  B.message_unref(m);
  m = NULL;
  const char *sid = NULL, *spath = NULL;
  r = B.get_property(bus, LOGIN1, session_path, "org.freedesktop.login1.Session", "Seat", &e, &m, "(so)");
  if (r < 0 || B.message_read(m, "(so)", &sid, &spath) < 0 || !sid || !*sid) {
    if (r < 0) B.error_free(&e);
    if (m) B.message_unref(m);
    if (!quiet) fail("the session has no seat (an SSH login?): run st wayland --drm from a text console");
    return -1;
  }
  snprintf(seat_name, sizeof seat_name, "%s", sid);
  snprintf(seat_path, sizeof seat_path, "%s", spath);
  B.message_unref(m);
  return 0;
}

static char *session_string(const char *prop) {
  sd_bus_error e = {0};
  char *s = NULL;
  if (B.get_property_string(bus, LOGIN1, session_path, "org.freedesktop.login1.Session", prop, &e, &s) < 0) {
    B.error_free(&e);
    return NULL;
  }
  return s;
}

static int session_active(void) {
  sd_bus_error e = {0};
  int v = 0;
  if (B.get_property_trivial(bus, LOGIN1, session_path, "org.freedesktop.login1.Session", "Active", &e, 'b', &v) < 0) {
    B.error_free(&e);
    return 0;
  }
  return v;
}

static int take_device(dev_t dev, int *inactive) {
  sd_bus_error e = {0};
  sd_bus_message *m = NULL;
  int fd = -1, ina = 0;
  int r = B.call_method(bus, LOGIN1, session_path, "org.freedesktop.login1.Session", "TakeDevice", &e, &m, "uu", major(dev), minor(dev));
  if (r < 0) {
    logf_("TakeDevice %u:%u: %s", major(dev), minor(dev), bus_err(&e, r));
    errno = -r;
    return -1;
  }
  if (B.message_read(m, "hb", &fd, &ina) < 0) {
    B.message_unref(m);
    errno = EINVAL;
    return -1;
  }
  /* the descriptor belongs to the message: a copy of our own */
  int own = fcntl(fd, F_DUPFD_CLOEXEC, 3);
  B.message_unref(m);
  if (inactive) *inactive = ina;
  return own;
}

static void release_device(dev_t dev) {
  sd_bus_error e = {0};
  int r = B.call_method(bus, LOGIN1, session_path, "org.freedesktop.login1.Session", "ReleaseDevice", &e, NULL, "uu", major(dev), minor(dev));
  if (r < 0) B.error_free(&e);
}

static void switch_vt(uint32_t n) {
  if (S.fake || !bus || !*seat_path) return;
  sd_bus_error e = {0};
  int r = B.call_method(bus, LOGIN1, seat_path, "org.freedesktop.login1.Seat", "SwitchTo", &e, NULL, "u", n);
  if (r < 0)
    logf_("SwitchTo %u: %s", n, bus_err(&e, r));
  else
    logf_("switch to VT %u", n);
}

/* ------------------------------------------------------------------------------------------------ */
/* libinput: devices opened through logind */

static int open_restricted(const char *path, int flags, void *data) {
  struct stat st;
  if (stat(path, &st) < 0 || !S_ISCHR(st.st_mode)) return -errno;
  int fd = take_device(st.st_rdev, NULL);
  if (fd < 0) return -errno;
  int fl = fcntl(fd, F_GETFL);
  if (fl >= 0) fcntl(fd, F_SETFL, fl | O_NONBLOCK);
  return fd;
}

static void close_restricted(int fd, void *data) {
  struct stat st;
  if (fstat(fd, &st) == 0 && S_ISCHR(st.st_mode)) release_device(st.st_rdev);
  close(fd);
}

static const struct libinput_interface li_iface = {open_restricted, close_restricted};

static void send_device(struct libinput_device *d, int added) {
  const char *name = L.device_name(d);
  int kb = L.has_capability(d, LI_CAP_KEYBOARD), ptr = L.has_capability(d, LI_CAP_POINTER);
  int tp = ptr && L.tap_finger_count(d) > 0;
  wbuf b;
  wbuf_init(&b);
  wire_array(&b, 4);
  wire_sym(&b, "device");
  wire_sym(&b, added ? "added" : "removed");
  wire_strn(&b, name ? name : "", name ? strnlen(name, 200) : 0);
  wire_array(&b, (size_t)(kb + ptr + tp));
  if (kb) wire_sym(&b, "keyboard");
  if (ptr) wire_sym(&b, "pointer");
  if (tp) wire_sym(&b, "touchpad");
  send_buf(&b);
  wbuf_free(&b);
  if (added) {
    /* touchpads: tap to click */
    if (tp) L.tap_set_enabled(d, 1);
    logf_("device %s%s%s%s", name ? name : "?", kb ? " keyboard" : "", ptr ? " pointer" : "", tp ? " touchpad" : "");
  }
}

/* the helper's own keys: Ctrl-Alt-Backspace ends the session, Ctrl-Alt-Fn switches VT; 1 when used */
static int own_key(uint32_t key, int down) {
  if (key == KEY_LEFTCTRL || key == KEY_RIGHTCTRL) S.ctrl = down ? S.ctrl | (key == KEY_LEFTCTRL ? 1 : 2) : S.ctrl & ~(key == KEY_LEFTCTRL ? 1 : 2);
  if (key == KEY_LEFTALT || key == KEY_RIGHTALT) S.alt = down ? S.alt | (key == KEY_LEFTALT ? 1 : 2) : S.alt & ~(key == KEY_LEFTALT ? 1 : 2);
  if (!S.ctrl || !S.alt) return 0;
  if (key == KEY_BACKSPACE) {
    if (down) {
      logf_("Ctrl-Alt-Backspace: ending the session");
      S.quit = 1;
    }
    return 1;
  }
  int n = 0;
  if (key >= KEY_F1 && key <= KEY_F10) n = (int)(key - KEY_F1) + 1;
  if (key == KEY_F11) n = 11;
  if (key == KEY_F12) n = 12;
  if (!n) return 0;
  if (down) switch_vt((uint32_t)n);
  return 1;
}

static void input_events(void) {
  struct libinput_event *ev;
  L.dispatch(li);
  while ((ev = L.get_event(li))) {
    int t = L.event_type(ev);
    if (t == LI_DEVICE_ADDED || t == LI_DEVICE_REMOVED) {
      send_device(L.event_device(ev), t == LI_DEVICE_ADDED);
    } else if (t == LI_KEYBOARD_KEY) {
      void *k = L.keyboard_event(ev);
      uint32_t key = L.key(k);
      int down = L.key_state(k) == 1;
      if (!own_key(key, down) && key < 0x300) {
        int64_t v[2] = {key, down};
        send_ints("key", 2, v);
      }
    } else if (t == LI_POINTER_MOTION) {
      void *p = L.pointer_event(ev);
      int64_t v[2] = {(int64_t)(L.dx(p) * 256), (int64_t)(L.dy(p) * 256)};
      send_ints("motion", 2, v);
    } else if (t == LI_POINTER_MOTION_ABSOLUTE) {
      void *p = L.pointer_event(ev);
      int64_t v[2] = {(int64_t)L.abs_x(p, (uint32_t)S.width), (int64_t)L.abs_y(p, (uint32_t)S.height)};
      send_ints("motionAbsolute", 2, v);
    } else if (t == LI_POINTER_BUTTON) {
      void *p = L.pointer_event(ev);
      int64_t v[2] = {L.button(p), L.button_state(p) == 1};
      send_ints("button", 2, v);
    } else if (t == LI_POINTER_AXIS) {
      void *p = L.pointer_event(ev);
      for (int a = 0; a < 2; a++)
        if (L.has_axis(p, a)) {
          double x = L.axis_value(p, a) * 100;
          if (x > 1e9) x = 1e9;
          if (x < -1e9) x = -1e9;
          int64_t v[3] = {a, (int64_t)x, L.axis_source(p)};
          send_ints("axis", 3, v);
        }
    }
    L.event_destroy(ev);
  }
}

/* ------------------------------------------------------------------------------------------------ */
/* DRM/KMS */

static int xioctl(int fd, unsigned long req, void *arg) {
  int r;
  do r = ioctl(fd, req, arg);
  while (r == -1 && (errno == EINTR || errno == EAGAIN));
  return r;
}

static const char *connector_type(uint32_t t) {
  switch (t) {
    case DRM_MODE_CONNECTOR_VGA: return "VGA";
    case DRM_MODE_CONNECTOR_DVII: return "DVI-I";
    case DRM_MODE_CONNECTOR_DVID: return "DVI-D";
    case DRM_MODE_CONNECTOR_DVIA: return "DVI-A";
    case DRM_MODE_CONNECTOR_LVDS: return "LVDS";
    case DRM_MODE_CONNECTOR_DisplayPort: return "DP";
    case DRM_MODE_CONNECTOR_HDMIA: return "HDMI-A";
    case DRM_MODE_CONNECTOR_HDMIB: return "HDMI-B";
    case DRM_MODE_CONNECTOR_eDP: return "eDP";
    case DRM_MODE_CONNECTOR_VIRTUAL: return "Virtual";
    case DRM_MODE_CONNECTOR_DSI: return "DSI";
    case DRM_MODE_CONNECTOR_DPI: return "DPI";
    case DRM_MODE_CONNECTOR_WRITEBACK: return "Writeback";
    default: return "Unknown";
  }
}

static int refresh_of(const struct drm_mode_modeinfo *m) {
  if (!m->htotal || !m->vtotal) return 60000;
  int64_t r = (int64_t)m->clock * 1000000 / ((int64_t)m->htotal * m->vtotal);
  if (m->flags & DRM_MODE_FLAG_INTERLACE) r *= 2;
  if (m->flags & DRM_MODE_FLAG_DBLSCAN) r /= 2;
  return r > 0 && r < 1000000 ? (int)r : 60000;
}

typedef struct {
  struct drm_mode_card_res res;
  uint32_t *crtcs, *conns, *encs;
} kms_res;

static void kms_res_free(kms_res *k) {
  free(k->crtcs);
  free(k->conns);
  free(k->encs);
  memset(k, 0, sizeof *k);
}

static int kms_resources(int fd, kms_res *k) {
  memset(k, 0, sizeof *k);
  if (xioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &k->res) < 0) return -1;
  uint32_t nc = k->res.count_crtcs, nn = k->res.count_connectors, ne = k->res.count_encoders;
  if (nc > 64 || nn > 64 || ne > 64) return (errno = E2BIG, -1);
  k->crtcs = calloc(nc + 1, 4);
  k->conns = calloc(nn + 1, 4);
  k->encs = calloc(ne + 1, 4);
  if (!k->crtcs || !k->conns || !k->encs) return (kms_res_free(k), errno = ENOMEM, -1);
  memset(&k->res, 0, sizeof k->res);
  k->res.count_crtcs = nc;
  k->res.count_connectors = nn;
  k->res.count_encoders = ne;
  k->res.crtc_id_ptr = (uintptr_t)k->crtcs;
  k->res.connector_id_ptr = (uintptr_t)k->conns;
  k->res.encoder_id_ptr = (uintptr_t)k->encs;
  if (xioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &k->res) < 0) return (kms_res_free(k), -1);
  if (k->res.count_crtcs > nc) k->res.count_crtcs = nc;
  if (k->res.count_connectors > nn) k->res.count_connectors = nn;
  if (k->res.count_encoders > ne) k->res.count_encoders = ne;
  return 0;
}

typedef struct {
  struct drm_mode_get_connector c;
  struct drm_mode_modeinfo *modes;
  uint32_t *encs;
} kms_conn;

static int kms_connector(int fd, uint32_t id, kms_conn *k) {
  memset(k, 0, sizeof *k);
  k->c.connector_id = id;
  if (xioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &k->c) < 0) return -1;
  uint32_t nm = k->c.count_modes, ne = k->c.count_encoders;
  if (nm > 4096 || ne > 64) return (errno = E2BIG, -1);
  k->modes = calloc(nm + 1, sizeof *k->modes);
  k->encs = calloc(ne + 1, 4);
  if (!k->modes || !k->encs) return (errno = ENOMEM, -1);
  memset(&k->c, 0, sizeof k->c);
  k->c.connector_id = id;
  k->c.count_modes = nm;
  k->c.count_encoders = ne;
  k->c.modes_ptr = (uintptr_t)k->modes;
  k->c.encoders_ptr = (uintptr_t)k->encs;
  if (xioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &k->c) < 0) return -1;
  if (k->c.count_modes > nm) k->c.count_modes = nm;
  if (k->c.count_encoders > ne) k->c.count_encoders = ne;
  return 0;
}

static void kms_conn_free(kms_conn *k) {
  free(k->modes);
  free(k->encs);
  memset(k, 0, sizeof *k);
}

static const struct drm_mode_modeinfo *preferred_mode(const kms_conn *k) {
  if (!k->c.count_modes) return NULL;
  for (uint32_t i = 0; i < k->c.count_modes; i++)
    if (k->modes[i].type & DRM_MODE_TYPE_PREFERRED) return &k->modes[i];
  return &k->modes[0];
}

/* a CRTC for the connector: its encoder's, else the first free one an encoder can drive */
static uint32_t pick_crtc(int fd, const kms_res *r, const kms_conn *k) {
  struct drm_mode_get_encoder e;
  if (k->c.encoder_id) {
    memset(&e, 0, sizeof e);
    e.encoder_id = k->c.encoder_id;
    if (xioctl(fd, DRM_IOCTL_MODE_GETENCODER, &e) == 0 && e.crtc_id) return e.crtc_id;
  }
  for (uint32_t i = 0; i < k->c.count_encoders; i++) {
    memset(&e, 0, sizeof e);
    e.encoder_id = k->encs[i];
    if (xioctl(fd, DRM_IOCTL_MODE_GETENCODER, &e) < 0) continue;
    for (uint32_t j = 0; j < r->res.count_crtcs && j < 32; j++)
      if (e.possible_crtcs & (1u << j)) return r->crtcs[j];
  }
  return 0;
}

static void connector_name(const kms_conn *k, char *buf, size_t n) {
  snprintf(buf, n, "%s-%u", connector_type(k->c.connector_type), k->c.connector_type_id);
}

/* the connector to use: wanted by name (HDMI-A-1…), else the first connected one with a mode */
static int kms_pick(int fd, const char *wanted, int verbose) {
  kms_res r;
  if (kms_resources(fd, &r) < 0) {
    if (verbose) printf("  not a KMS device: %s\n", strerror(errno));
    return -1;
  }
  int found = -1;
  for (uint32_t i = 0; i < r.res.count_connectors; i++) {
    kms_conn k;
    if (kms_connector(fd, r.conns[i], &k) < 0) {
      kms_conn_free(&k);
      continue;
    }
    char name[48];
    connector_name(&k, name, sizeof name);
    const struct drm_mode_modeinfo *m = preferred_mode(&k);
    int connected = k.c.connection == 1 && m;
    if (verbose) {
      printf("  connector %s (%u): %s", name, k.c.connector_id, connected ? "connected" : "not connected");
      if (connected)
        printf(", %ux%u at %.3f Hz%s, %u x %u mm, %u modes", m->hdisplay, m->vdisplay, refresh_of(m) / 1000.0,
               (m->type & DRM_MODE_TYPE_PREFERRED) ? " (preferred)" : "", k.c.mm_width, k.c.mm_height, k.c.count_modes);
      printf("\n");
    }
    if (found < 0 && connected && (!wanted || strcmp(wanted, name) == 0)) {
      uint32_t crtc = pick_crtc(fd, &r, &k);
      if (crtc) {
        found = 0;
        S.conn_id = k.c.connector_id;
        S.crtc_id = crtc;
        S.mode = *m;
        S.mm_w = (int)k.c.mm_width;
        S.mm_h = (int)k.c.mm_height;
        snprintf(S.name, sizeof S.name, "%s", name);
      } else if (verbose)
        printf("    no CRTC can drive it\n");
    }
    kms_conn_free(&k);
  }
  kms_res_free(&r);
  return found;
}

static void fb_destroy(int fd, fbuf *f) {
  if (f->map && f->map != MAP_FAILED) munmap(f->map, f->size);
  if (fd >= 0 && f->fb_id) xioctl(fd, DRM_IOCTL_MODE_RMFB, &f->fb_id);
  if (fd >= 0 && f->handle) {
    struct drm_mode_destroy_dumb d = {.handle = f->handle};
    xioctl(fd, DRM_IOCTL_MODE_DESTROY_DUMB, &d);
  }
  memset(f, 0, sizeof *f);
}

static int fb_create(int fd, fbuf *f, int w, int h) {
  memset(f, 0, sizeof *f);
  struct drm_mode_create_dumb c = {.width = (uint32_t)w, .height = (uint32_t)h, .bpp = 32};
  if (xioctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, &c) < 0) return -1;
  f->handle = c.handle;
  f->pitch = c.pitch;
  f->size = c.size;
  struct drm_mode_fb_cmd cmd = {.width = (uint32_t)w, .height = (uint32_t)h, .pitch = c.pitch, .bpp = 32, .depth = 24, .handle = c.handle};
  if (xioctl(fd, DRM_IOCTL_MODE_ADDFB, &cmd) < 0) return (fb_destroy(fd, f), -1);
  f->fb_id = cmd.fb_id;
  struct drm_mode_map_dumb m = {.handle = c.handle};
  if (xioctl(fd, DRM_IOCTL_MODE_MAP_DUMB, &m) < 0) return (fb_destroy(fd, f), -1);
  f->map = mmap(NULL, f->size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, (off_t)m.offset);
  if (f->map == MAP_FAILED) return (f->map = NULL, fb_destroy(fd, f), -1);
  memset(f->map, 0x20, f->size);
  return 0;
}

static int set_crtc(void) {
  uint32_t conn = S.conn_id;
  struct drm_mode_crtc c = {.set_connectors_ptr = (uintptr_t)&conn, .count_connectors = 1, .crtc_id = S.crtc_id,
                            .fb_id = S.fb[S.front].fb_id, .mode_valid = 1, .mode = S.mode};
  if (xioctl(S.drm_fd, DRM_IOCTL_MODE_SETCRTC, &c) < 0) {
    logf_("SETCRTC: %s", strerror(errno));
    return -1;
  }
  return 0;
}

static void restore_crtc(void) {
  if (!S.have_saved || S.drm_fd < 0 || !S.active) return;
  uint32_t conn = S.conn_id;
  struct drm_mode_crtc c = S.saved;
  c.set_connectors_ptr = (uintptr_t)&conn;
  c.count_connectors = c.mode_valid ? 1 : 0;
  if (!c.fb_id) c.mode_valid = 0, c.count_connectors = 0;
  if (xioctl(S.drm_fd, DRM_IOCTL_MODE_SETCRTC, &c) < 0) logf_("restoring the CRTC: %s", strerror(errno));
}

/* the first card logind gives that has a connected output */
static int open_card(const char *wanted_card, const char *wanted_conn) {
  char path[64];
  for (int i = 0; i < 16; i++) {
    if (wanted_card)
      snprintf(path, sizeof path, "%s", wanted_card);
    else
      snprintf(path, sizeof path, "/dev/dri/card%d", i);
    struct stat st;
    if (stat(path, &st) < 0 || !S_ISCHR(st.st_mode)) {
      if (wanted_card) return (fail("%s: not a device", path), -1);
      continue;
    }
    int inactive = 0;
    int fd = take_device(st.st_rdev, &inactive);
    if (fd < 0) {
      if (wanted_card) return (fail("%s: logind refused it (%s)", path, strerror(errno)), -1);
      continue;
    }
    if (inactive) {
      close(fd);
      release_device(st.st_rdev);
      return (fail("the session is not active (is this VT in front?)"), -1);
    }
    S.drm_fd = fd;
    if (kms_pick(fd, wanted_conn, 0) == 0) {
      S.drm_dev = st.st_rdev;
      logf_("%s: %s, %ux%u at %.3f Hz", path, S.name, S.mode.hdisplay, S.mode.vdisplay, refresh_of(&S.mode) / 1000.0);
      return 0;
    }
    S.drm_fd = -1;
    close(fd);
    release_device(st.st_rdev);
    if (wanted_card) break;
  }
  fail("no connected output%s%s", wanted_conn ? " named " : "", wanted_conn ? wanted_conn : "");
  return -1;
}

static void drm_events(void) {
  uint8_t buf[1024];
  ssize_t n = read(S.drm_fd, buf, sizeof buf);
  ssize_t i = 0;
  while (n > 0 && i + (ssize_t)sizeof(struct drm_event) <= n) {
    struct drm_event *e = (struct drm_event *)(buf + i);
    if (e->length < sizeof *e || i + (ssize_t)e->length > n) break;
    if (e->type == DRM_EVENT_FLIP_COMPLETE && e->length >= sizeof(struct drm_event_vblank)) {
      struct drm_event_vblank *v = (struct drm_event_vblank *)e;
      flip_done((int64_t)v->tv_sec * 1000000 + v->tv_usec);
    }
    i += e->length;
  }
}

/* ------------------------------------------------------------------------------------------------ */
/* frames: damaged rows of the VM's memory into the back buffer, then a flip */

static void copy_rect(fbuf *f, rect r) {
  if (!S.shm) return;
  for (int y = r.y; y < r.y + r.h; y++)
    memcpy(f->map + (size_t)y * f->pitch + (size_t)r.x * 4, S.shm + (size_t)y * (size_t)S.shm_stride + (size_t)r.x * 4, (size_t)r.w * 4);
}

static void copy_all(fbuf *f) { copy_rect(f, (rect){0, 0, S.width, S.height}); }

static void flip_done(int64_t usec) {
  if (!S.flip_pending) return;
  S.flip_pending = 0;
  S.front = 1 - S.front;
  S.flips++;
  int64_t v[2] = {S.flip_seq, usec};
  send_ints("flipped", 2, v);
}

static void start_flip(void) {
  fbuf *back = &S.fb[1 - S.front];
  if (S.full_pending) {
    copy_all(back);
    S.full_pending = 0;
  } else {
    /* the back buffer lacks the frame before (it went to the other buffer) and this one */
    for (int i = 0; i < S.nprev; i++) copy_rect(back, S.prev[i]);
    for (int i = 0; i < S.npend; i++) copy_rect(back, S.pend[i]);
  }
  memcpy(S.prev, S.pend, sizeof(rect) * (size_t)S.npend);
  S.nprev = S.npend;
  S.flip_seq = S.pend_seq;
  S.has_pend = 0;
  S.npend = 0;
  S.flip_pending = 1;
  if (S.fake) {
    S.fake_flip_at = now_ms() + (1000000 / (S.fake_refresh_mhz > 0 ? S.fake_refresh_mhz : 60000));
    return;
  }
  struct drm_mode_crtc_page_flip f = {.crtc_id = S.crtc_id, .fb_id = back->fb_id, .flags = DRM_MODE_PAGE_FLIP_EVENT, .user_data = 0};
  if (xioctl(S.drm_fd, DRM_IOCTL_MODE_PAGE_FLIP, &f) < 0) {
    /* lost master (VT switch on its way) or busy: shown at once, repainted whole next time */
    logf_("page flip: %s", strerror(errno));
    S.full_pending = 1;
    S.flip_pending = 0;
    int64_t v[2] = {S.flip_seq, now_us()};
    send_ints("flipped", 2, v);
  }
}

static void add_pending(rect r) {
  if (S.npend >= MAX_RECTS) {
    S.full_pending = 1;
    return;
  }
  S.pend[S.npend++] = r;
}

/* ------------------------------------------------------------------------------------------------ */
/* messages from the VM */

static int arg_int(const wval *m, size_t i, int64_t lo, int64_t hi, int64_t *out) {
  if (i >= m->n || m->items[i].type != WV_INT) return -1;
  int64_t v = m->items[i].i;
  if (v < lo || v > hi) return -1;
  *out = v;
  return 0;
}

static int take_fd(void) {
  if (!S.nfds) return -1;
  int fd = S.fds[0];
  memmove(S.fds, S.fds + 1, sizeof(int) * (size_t)(S.nfds - 1));
  S.nfds--;
  return fd;
}

static void unmap_shm(void) {
  if (S.shm) munmap(S.shm, S.shm_size);
  S.shm = NULL;
  S.shm_size = 0;
}

/* the VM's memory: width × height rows of stride bytes; 0, or -1 */
static int attach_shm(int fd, int64_t w, int64_t h, int64_t stride) {
  struct stat st;
  if (w != S.width || h != S.height || stride < w * 4 || stride * h > MAX_SHM) return -1;
  if (fstat(fd, &st) < 0 || !S_ISREG(st.st_mode) || st.st_size < stride * h) return -1;
  void *p = mmap(NULL, (size_t)(stride * h), PROT_READ, MAP_SHARED, fd, 0);
  if (p == MAP_FAILED) return -1;
  unmap_shm();
  S.shm = p;
  S.shm_size = (size_t)(stride * h);
  S.shm_stride = (int)stride;
  S.full_pending = 1;
  return 0;
}

static uint32_t front_checksum(void) {
  uint32_t h = 2166136261u;
  fbuf *f = &S.fb[S.front];
  if (!f->map) return h;
  for (int y = 0; y < S.height; y++) {
    const uint8_t *row = f->map + (size_t)y * f->pitch;
    for (int x = 0; x < S.width * 4; x++)
      if ((x & 3) != 3) h = (h ^ row[x]) * 16777619u;
  }
  return h;
}

static void deactivate(void);
static void activate(void);

static void handle(const wval *m) {
  if (m->type != WV_ARR || m->n < 1 || m->items[0].type != WV_SYM) {
    logf_("a message that is not {#name …}: ignored");
    return;
  }
  const char *k = m->items[0].s;
  int64_t a, b, c;
  if (strcmp(k, "hello") == 0) {
    if (arg_int(m, 1, 1, 1000000, &a) == 0) S.vm_version = (int)a;
  } else if (strcmp(k, "buffer") == 0) {
    int fd = take_fd();
    if (arg_int(m, 1, 1, MAX_SIDE, &a) || arg_int(m, 2, 1, MAX_SIDE, &b) || arg_int(m, 3, 4, 4 * MAX_SIDE, &c) || fd < 0 ||
        attach_shm(fd, a, b, c) < 0)
      logf_("buffer: refused (size, stride or memory not matching the output %dx%d)", S.width, S.height);
    if (fd >= 0) close(fd);
  } else if (strcmp(k, "frame") == 0) {
    if (arg_int(m, 1, 0, INT64_C(1) << 60, &a) || m->n < 3 || m->items[2].type != WV_ARR || m->items[2].n % 4 ||
        m->items[2].n > 4 * MAX_RECTS) {
      logf_("frame: malformed, ignored");
      return;
    }
    const wval *rs = &m->items[2];
    for (size_t i = 0; i + 3 < rs->n; i += 4) {
      int64_t v[4];
      int ok = 1;
      for (int j = 0; j < 4; j++) {
        if (rs->items[i + (size_t)j].type != WV_INT) ok = 0;
        v[j] = rs->items[i + (size_t)j].i;
      }
      if (!ok) continue;
      /* clipped to the output (each value is below 2^62: the sums cannot overflow) */
      int64_t x0 = v[0] < 0 ? 0 : v[0], y0 = v[1] < 0 ? 0 : v[1];
      int64_t x1 = v[0] + v[2], y1 = v[1] + v[3];
      if (x1 > S.width) x1 = S.width;
      if (y1 > S.height) y1 = S.height;
      if (x1 > x0 && y1 > y0) add_pending((rect){(int)x0, (int)y0, (int)(x1 - x0), (int)(y1 - y0)});
    }
    S.pend_seq = a;
    S.has_pend = 1;
    if (!S.active || !S.shm) {
      /* nothing is shown while away: answered at once, everything repainted on return */
      S.npend = 0;
      S.has_pend = 0;
      S.full_pending = 1;
      int64_t v[2] = {a, now_us()};
      send_ints("flipped", 2, v);
    } else if (!S.flip_pending)
      start_flip();
  } else if (strcmp(k, "switch") == 0) {
    if (arg_int(m, 1, 1, 63, &a) == 0) switch_vt((uint32_t)a);
  } else if (strcmp(k, "quit") == 0) {
    logf_("the VM ends the session");
    S.quit = 1;
  } else if (S.fake && strcmp(k, "checksum") == 0) {
    int64_t v[1] = {front_checksum()};
    send_ints("checksum", 1, v);
  } else if (S.fake && strcmp(k, "inject") == 0 && m->n == 2 && m->items[1].type == WV_ARR) {
    wbuf w;
    wbuf_init(&w);
    wire_value(&w, &m->items[1]);
    send_buf(&w);
    wbuf_free(&w);
  } else if (S.fake && strcmp(k, "fakeActive") == 0 && m->n == 2) {
    if (m->items[1].type == WV_FALSE && S.active) deactivate();
    if (m->items[1].type == WV_TRUE && !S.active) activate();
  } else
    logf_("unknown message %.40s: ignored", k);
}

static void handle_frame(const uint8_t *p, size_t n) {
  warena a;
  wval v;
  char err[160];
  warena_init(&a);
  if (wire_decode(p, n, &a, &v, err, sizeof err) == 0)
    handle(&v);
  else
    logf_("undecodable message from the VM: %s", err);
  warena_free(&a);
}

/* bytes read: whole frames handled, the rest kept */
static void feed(void) {
  size_t off = 0;
  while (S.inlen - off >= 4 && !S.quit) {
    const uint8_t *h = S.in + off;
    size_t n = ((size_t)h[0] << 24) | ((size_t)h[1] << 16) | ((size_t)h[2] << 8) | h[3];
    if (n > WIRE_FRAME_LIMIT) {
      logf_("frame of %zu bytes from the VM: ending", n);
      S.quit = 1;
      S.exit_code = 1;
      return;
    }
    if (S.inlen - off < 4 + n) break;
    handle_frame(h + 4, n);
    off += 4 + n;
  }
  memmove(S.in, S.in + off, S.inlen - off);
  S.inlen -= off;
}

static void read_vm(void) {
  union {
    struct cmsghdr h;
    char buf[CMSG_SPACE(sizeof(int) * 28)];
  } cm;
  struct iovec iov = {S.in + S.inlen, sizeof S.in - S.inlen};
  struct msghdr msg = {.msg_iov = &iov, .msg_iovlen = 1, .msg_control = cm.buf, .msg_controllen = sizeof cm.buf};
  ssize_t n = recvmsg(S.sock, &msg, MSG_CMSG_CLOEXEC | MSG_DONTWAIT);
  if (n < 0 && (errno == EINTR || errno == EAGAIN)) return;
  for (struct cmsghdr *c = CMSG_FIRSTHDR(&msg); c; c = CMSG_NXTHDR(&msg, c))
    if (c->cmsg_level == SOL_SOCKET && c->cmsg_type == SCM_RIGHTS) {
      size_t k = (c->cmsg_len - CMSG_LEN(0)) / sizeof(int);
      int *fds = (int *)CMSG_DATA(c);
      for (size_t i = 0; i < k; i++) {
        if (S.nfds < MAX_FDS)
          S.fds[S.nfds++] = fds[i];
        else
          close(fds[i]);
      }
    }
  if (n <= 0) {
    logf_("the VM closed the connection");
    S.quit = 1;
    return;
  }
  S.inlen += (size_t)n;
  feed();
}

/* ------------------------------------------------------------------------------------------------ */
/* VT switches */

static void deactivate(void) {
  S.active = 0;
  S.flip_pending = 0;
  S.has_pend = 0;
  S.npend = 0;
  S.full_pending = 1;
  S.ctrl = S.alt = 0;
  if (li) L.suspend(li);
  send_active(0);
  logf_("VT switched away: paused");
}

static void activate(void) {
  S.active = 1;
  S.flip_pending = 0;
  copy_all(&S.fb[S.front]);
  S.full_pending = 1;
  if (!S.fake) set_crtc();
  if (li) L.resume(li);
  send_active(1);
  logf_("VT back: resumed");
}

static int on_pause(sd_bus_message *m, void *data, sd_bus_error *err) {
  uint32_t maj = 0, min = 0;
  const char *type = NULL;
  if (B.message_read(m, "uus", &maj, &min, &type) < 0) return 0;
  if (makedev(maj, min) != S.drm_dev) return 0;
  if (S.active) deactivate();
  if (type && strcmp(type, "pause") == 0) {
    sd_bus_error e = {0};
    if (B.call_method(bus, LOGIN1, session_path, "org.freedesktop.login1.Session", "PauseDeviceComplete", &e, NULL, "uu", maj, min) < 0)
      B.error_free(&e);
  }
  return 0;
}

static int on_resume(sd_bus_message *m, void *data, sd_bus_error *err) {
  uint32_t maj = 0, min = 0;
  int fd = -1;
  if (B.message_read(m, "uuh", &maj, &min, &fd) < 0) return 0;
  /* the DRM descriptor is the one we hold (logind made it master again); input devices are opened
   * again by libinput_resume */
  if (makedev(maj, min) == S.drm_dev && !S.active) activate();
  return 0;
}

/* ------------------------------------------------------------------------------------------------ */
/* start and end */

static int start_real(const char *card, const char *conn, int force) {
  if (load_sdbus() < 0) return (fail("cannot load %s (libsystemd)", missing), -1);
  if (load_libinput() < 0) return (fail("cannot load %s (libinput, libudev)", missing), -1);
  int r = B.open_system(&bus);
  if (r < 0) return (fail("no system bus: %s", strerror(-r)), -1);
  if (find_session(0) < 0) return -1;
  char *type = session_string("Type");
  logf_("session %s, type %s, seat %s", session_path, type ? type : "?", seat_name);
  if (!force && type && strcmp(type, "tty") != 0) {
    fail("this session is of type %s: run st wayland --drm from a text console (Ctrl-Alt-F3, log in)", type);
    free(type);
    return -1;
  }
  free(type);
  if (!session_active()) return (fail("the session is not active (is this VT in front?)"), -1);
  sd_bus_error e = {0};
  r = B.call_method(bus, LOGIN1, session_path, "org.freedesktop.login1.Session", "TakeControl", &e, NULL, "b", 0);
  if (r < 0) return (fail("TakeControl: %s (another compositor holds this session?)", bus_err(&e, r)), -1);
  have_control = 1;
  if (B.match_signal(bus, NULL, LOGIN1, session_path, "org.freedesktop.login1.Session", "PauseDevice", on_pause, NULL) < 0 ||
      B.match_signal(bus, NULL, LOGIN1, session_path, "org.freedesktop.login1.Session", "ResumeDevice", on_resume, NULL) < 0)
    return (fail("cannot watch logind's device signals"), -1);
  if (open_card(card, conn) < 0) return -1;
  S.width = S.mode.hdisplay;
  S.height = S.mode.vdisplay;
  S.refresh_mhz = refresh_of(&S.mode);
  memset(&S.saved, 0, sizeof S.saved);
  S.saved.crtc_id = S.crtc_id;
  S.have_saved = xioctl(S.drm_fd, DRM_IOCTL_MODE_GETCRTC, &S.saved) == 0;
  if (fb_create(S.drm_fd, &S.fb[0], S.width, S.height) < 0 || fb_create(S.drm_fd, &S.fb[1], S.width, S.height) < 0)
    return (fail("dumb buffers of %dx%d: %s", S.width, S.height, strerror(errno)), -1);
  S.front = 0;
  S.active = 1;
  if (set_crtc() < 0) return (S.active = 0, fail("cannot set the mode: %s", strerror(errno)), -1);
  udev = L.udev_new();
  if (!udev) return (fail("udev_new failed"), -1);
  li = L.create(&li_iface, NULL, udev);
  if (!li) return (fail("libinput: no context"), -1);
  if (L.assign_seat(li, seat_name) < 0) return (fail("libinput: seat %s refused", seat_name), -1);
  return 0;
}

static void end_real(void) {
  if (li) {
    L.unref(li);
    li = NULL;
  }
  if (udev) L.udev_unref(udev);
  udev = NULL;
  restore_crtc();
  fb_destroy(S.drm_fd, &S.fb[0]);
  fb_destroy(S.drm_fd, &S.fb[1]);
  if (S.drm_fd >= 0) {
    close(S.drm_fd);
    release_device(S.drm_dev);
    S.drm_fd = -1;
  }
  if (bus && have_control) {
    sd_bus_error e = {0};
    if (B.call_method(bus, LOGIN1, session_path, "org.freedesktop.login1.Session", "ReleaseControl", &e, NULL, "") < 0) B.error_free(&e);
    have_control = 0;
  }
  if (bus) B.flush_close_unref(bus);
  bus = NULL;
}

static int start_fake(int w, int h) {
  snprintf(S.name, sizeof S.name, "FAKE-1");
  S.width = w;
  S.height = h;
  S.refresh_mhz = S.fake_refresh_mhz;
  S.mm_w = S.mm_h = 0;
  for (int i = 0; i < 2; i++) {
    S.fb[i].pitch = (uint32_t)(w * 4 + 64);
    S.fb[i].size = (size_t)S.fb[i].pitch * (size_t)h;
    S.fb[i].map = calloc(1, S.fb[i].size);
    if (!S.fb[i].map) return (fail("no memory"), -1);
  }
  S.active = 1;
  return 0;
}

/* read-only look at what --drm would use: the session, the cards and their connectors */
static int probe(const char *wanted_conn) {
  if (load_sdbus() == 0 && B.open_system(&bus) >= 0 && find_session(1) == 0) {
    char *type = session_string("Type"), *cls = session_string("Class");
    printf("session %s: type %s, class %s, seat %s, %s\n", session_path, type ? type : "?", cls ? cls : "?", seat_name,
           session_active() ? "active" : "not active");
    if (type && strcmp(type, "tty") != 0)
      printf("  --drm refuses this session (type %s): run it from a text console (Ctrl-Alt-F3, log in)\n", type);
    free(type);
    free(cls);
  } else
    printf("no logind session for this process: --drm needs one (log in on a text console)\n");
  if (load_libinput() < 0) printf("libinput: %s missing\n", missing);
  int any = 0;
  for (int i = 0; i < 16; i++) {
    char path[64];
    snprintf(path, sizeof path, "/dev/dri/card%d", i);
    int fd = open(path, O_RDWR | O_CLOEXEC);
    if (fd < 0) {
      if (errno != ENOENT) printf("%s: %s\n", path, strerror(errno));
      continue;
    }
    printf("%s:\n", path);
    if (kms_pick(fd, wanted_conn, 1) == 0) {
      printf("  --drm would use %s, %ux%u\n", S.name, S.mode.hdisplay, S.mode.vdisplay);
      any = 1;
    }
    close(fd);
  }
  if (!any) printf("no connected output found\n");
  if (bus) B.flush_close_unref(bus);
  bus = NULL;
  return any ? 0 : 1;
}

static volatile sig_atomic_t got_signal;
static void on_signal(int s) { got_signal = s; }

#ifndef SESSION_FUZZ
static void usage(void) {
  fprintf(stderr,
          "usage: st-session --socket PATH [--card /dev/dri/cardN] [--connector NAME] [--timeout SECONDS] [--log FILE] [--force]\n"
          "       st-session --socket PATH --fake WxH [--refresh mHz]\n"
          "       st-session --probe [--connector NAME]\n"
          "Started by st wayland --drm (docs/wayland.md); Ctrl-Alt-Backspace ends the session.\n");
}

int main(int argc, char **argv) {
  const char *sock = NULL, *card = NULL, *conn = NULL, *logp = NULL;
  int fake_w = 0, fake_h = 0, do_probe = 0, force = 0;
  long timeout = 0;
  S.fake_refresh_mhz = 60000;
  S.drm_fd = -1;
  S.sock = -1;
  for (int i = 1; i < argc; i++) {
    const char *a = argv[i], *v = i + 1 < argc ? argv[i + 1] : NULL;
    if (strcmp(a, "--socket") == 0 && v)
      sock = v, i++;
    else if (strcmp(a, "--card") == 0 && v)
      card = v, i++;
    else if (strcmp(a, "--connector") == 0 && v)
      conn = v, i++;
    else if (strcmp(a, "--log") == 0 && v)
      logp = v, i++;
    else if (strcmp(a, "--timeout") == 0 && v)
      timeout = strtol(v, NULL, 10), i++;
    else if (strcmp(a, "--refresh") == 0 && v)
      S.fake_refresh_mhz = (int)strtol(v, NULL, 10), i++;
    else if (strcmp(a, "--fake") == 0 && v) {
      if (sscanf(v, "%dx%d", &fake_w, &fake_h) != 2 || fake_w < 1 || fake_h < 1 || fake_w > MAX_SIDE || fake_h > MAX_SIDE)
        return usage(), 2;
      S.fake = 1, i++;
    } else if (strcmp(a, "--probe") == 0)
      do_probe = 1;
    else if (strcmp(a, "--force") == 0)
      force = 1;
    else
      return usage(), 2;
  }
  if (S.fake_refresh_mhz < 1000 || S.fake_refresh_mhz > 1000000) return usage(), 2;
  if (do_probe) return probe(conn);
  if (!sock || strlen(sock) >= sizeof(((struct sockaddr_un *)0)->sun_path)) return usage(), 2;
  if (logp) {
    int lf = open(logp, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0600);
    if (lf >= 0) S.log = fdopen(lf, "a");
  }
  struct sigaction sa = {0};
  sa.sa_handler = on_signal;
  sigaction(SIGINT, &sa, NULL);
  sigaction(SIGTERM, &sa, NULL);
  sigaction(SIGHUP, &sa, NULL);
  signal(SIGPIPE, SIG_IGN);
  /* a hang of this program must not keep the VT: the alarm's default action ends it, and logind
   * gives the VT back when the bus connection drops */
  if (timeout > 0) {
    S.deadline_ms = now_ms() + timeout * 1000;
    alarm((unsigned)timeout + 10);
  }

  S.sock = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
  struct sockaddr_un addr = {.sun_family = AF_UNIX};
  snprintf(addr.sun_path, sizeof addr.sun_path, "%s", sock);
  if (S.sock < 0 || connect(S.sock, (struct sockaddr *)&addr, sizeof addr) < 0) {
    logf_("cannot connect to %s: %s", sock, strerror(errno));
    return 1;
  }
  logf_("version %d, %s", SESSION_VERSION, S.fake ? "fake output" : "DRM/KMS");
  int64_t hv[1] = {SESSION_VERSION};
  wbuf hb;
  wbuf_init(&hb);
  wire_array(&hb, 3);
  wire_sym(&hb, "hello");
  wire_int(&hb, hv[0]);
  wire_str(&hb, "st-session");
  send_buf(&hb);
  wbuf_free(&hb);

  if ((S.fake ? start_fake(fake_w, fake_h) : start_real(card, conn, force)) == 0) {
    send_output();
    send_active(1);
  }

  while (!S.quit) {
    struct pollfd p[4];
    int np = 0, isock = -1, idrm = -1, iin = -1, ibus = -1;
    p[np] = (struct pollfd){S.sock, POLLIN | (S.outlen ? POLLOUT : 0), 0};
    isock = np++;
    if (S.drm_fd >= 0) p[np] = (struct pollfd){S.drm_fd, POLLIN, 0}, idrm = np++;
    if (li) p[np] = (struct pollfd){L.get_fd(li), POLLIN, 0}, iin = np++;
    int64_t wait = 1000;
    if (bus) {
      p[np] = (struct pollfd){B.get_fd(bus), (short)B.get_events(bus), 0};
      ibus = np++;
      uint64_t t;
      if (B.get_timeout(bus, &t) >= 0 && t != UINT64_MAX) {
        int64_t d = ((int64_t)t - now_us()) / 1000;
        if (d < wait) wait = d < 0 ? 0 : d;
      }
    }
    if (S.fake && S.flip_pending) {
      int64_t d = S.fake_flip_at - now_ms();
      if (d < wait) wait = d < 0 ? 0 : d;
    }
    if (S.deadline_ms) {
      int64_t d = S.deadline_ms - now_ms();
      if (d < wait) wait = d < 0 ? 0 : d;
    }
    int r = poll(p, (nfds_t)np, (int)wait);
    if (got_signal) {
      logf_("signal %d: ending the session", (int)got_signal);
      break;
    }
    if (S.deadline_ms && now_ms() >= S.deadline_ms) {
      logf_("--timeout reached: ending the session");
      break;
    }
    if (r < 0) continue;
    if (p[isock].revents & POLLOUT) flush_out();
    if (p[isock].revents & (POLLIN | POLLHUP | POLLERR)) read_vm();
    if (idrm >= 0 && (p[idrm].revents & POLLIN)) drm_events();
    if (iin >= 0 && (p[iin].revents & POLLIN)) input_events();
    if (ibus >= 0)
      while (B.process(bus, NULL) > 0)
        ;
    if (S.fake && S.flip_pending && now_ms() >= S.fake_flip_at) flip_done(now_us());
    if (S.has_pend && !S.flip_pending && S.active) start_flip();
  }
  if (!S.fake) end_real();
  unmap_shm();
  flush_out();
  logf_("ended after %lld frames shown", (long long)S.flips);
  return S.exit_code;
}
#endif
