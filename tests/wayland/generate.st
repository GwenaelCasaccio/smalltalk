"Writes st/kernel/88-waylandprotocols.st from tests/wayland/protocols/*.xml (epic #616, step 2):
   ./target/release/st tests/wayland/generate.st
 from the repository root; then st/boot/regen.sh. tests/sunit/wlproto.st checks the result."
Eval [
  Fs write: 'st/kernel/88-waylandprotocols.st' with: (WlProtocolGenerator sourceFor: (WlProtocolGenerator files collect: [:f | Fs read: 'tests/wayland/protocols/' , f])).
  Transcript showCr: 'st/kernel/88-waylandprotocols.st written'
]
