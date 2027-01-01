"Records the transcript of WlDemo on a real compositor (epic #616, step 3):
   WL_SOCKET=/run/user/1000/wayland-rec WL_RECORD=tests/wayland/weston-basic.wlrec ./target/release/st tests/wayland/record.st
 tests/wayland/record.sh does it against weston headless in a container. The report printed must be
 the one tests/sunit/wlsim.st expects from the replay."
Eval [
  | rec c |
  rec := WriteStream on: (String new: 4096).
  c := WlTestClient connect: (Fs getenv: 'WL_SOCKET') recordTo: rec.
  (WlDemo runOn: c) do: [:l | l displayNl].
  c close.
  Fs write: (Fs getenv: 'WL_RECORD') with: rec contents
]
