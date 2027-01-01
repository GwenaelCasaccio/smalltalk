/* Fuzz of st-session's handling of the VM's messages (libFuzzer: make fuzz-session, then
 * ./fuzz-session -max_total_time=60 corpus/). The helper runs in its fake mode on a 64 x 48 output
 * with a shared memory of the frame already attached; an input is the byte stream of the VM's socket
 * (frames, any Wire values, any rectangles, sequences, switches): it is handled without reading or
 * writing out of a buffer (ASan, UBSan), and the output and its buffers stay as they were made. */
#define SESSION_FUZZ 1
#include "st-session.c"

static int ready;

static void setup(void) {
  S.fake = 1;
  S.fake_refresh_mhz = 60000;
  S.drm_fd = -1;
  S.sock = -1;
  S.log = fopen("/dev/null", "w");
  if (start_fake(64, 48) < 0) abort();
  int fd = memfd_create("fuzz-session", MFD_CLOEXEC);
  if (fd < 0 || ftruncate(fd, 64 * 4 * 48) < 0 || attach_shm(fd, 64, 48, 64 * 4) < 0) abort();
  close(fd);
  ready = 1;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  if (!ready) setup();
  S.quit = 0;
  S.inlen = 0;
  S.outlen = 0;
  while (size > 0 && !S.quit) {
    size_t n = size < sizeof S.in - S.inlen ? size : sizeof S.in - S.inlen;
    memcpy(S.in + S.inlen, data, n);
    S.inlen += n;
    data += n;
    size -= n;
    feed();
    /* the fake vblank: a pending flip completes */
    if (S.flip_pending) flip_done(0);
    if (S.has_pend && !S.flip_pending && S.active) start_flip();
  }
  if (S.width != 64 || S.height != 48 || !S.fb[0].map || !S.fb[1].map || !S.shm) abort();
  if (S.npend < 0 || S.npend > MAX_RECTS || S.nprev < 0 || S.nprev > MAX_RECTS) abort();
  return 0;
}
