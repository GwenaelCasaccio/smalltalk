"Records the transcript of X11Demo on a real X server (epic #560, step 2):
   X11_SOCKET=/tmp/.X11-unix/X9 X11_RECORD=tests/x11/demo.xrec ./target/release/st tests/x11/record.st
 X11_SOCKET is the Unix socket of the server (Xvfb :9 -nolisten tcp); the authorization is never
 written in the transcript. The report printed must be the one tests/sunit/x11server.st expects
 from the replay."
Eval [
  | rec c |
  rec := WriteStream on: (String new: 4096).
  c := X11Connection openUnix: (Fs getenv: 'X11_SOCKET') recordTo: rec.
  (X11Demo reportOn: c) do: [:l | l displayNl].
  c close.
  Fs write: (Fs getenv: 'X11_RECORD') with: rec contents
]
