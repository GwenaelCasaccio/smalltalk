"The display adapter's mode set from Smalltalk (#623): QEMU's Bochs adapter, 640 x 480 at boot,
 changed to 800 x 600 while a session is open: the session gets the new size as an event, the
 kernel's frame buffer follows (/dev/fbinfo), what is shown is on the screen (checksums compared,
 never printed); a mode the adapter cannot hold is refused and nothing changes; the desktop on
 the new screen; back to 640 x 480. With rustdrv=fb the kernel keeps the adapter's ports."
Eval [
  | hw b s ev f sameScreen dev d |
  hw := Hardware system.
  Transcript showCr: 'adapter left to Smalltalk: ' , (hw leavesToSmalltalk: 'fb') printString.
  b := BochsDisplay on: hw.
  Transcript showCr: ([b isPresent printString , ', mode ' , b mode printString] on: HardwareError do: [:e | e messageText]).
  s := DisplaySession open.
  s openTitle: 'test' width: 100 height: 100.
  [(ev := s nextEvent) first == #size] whileFalse.
  Transcript showCr: 'size ' , (ev copyFrom: 2 to: 3) printString.
  (hw leavesToSmalltalk: 'fb') ifTrue: [
    FramebufferDisplay setModeWidth: 800 height: 600.
    [(ev := s nextEvent) first == #size] whileFalse.
    Transcript showCr: 'new size ' , (ev copyFrom: 2 to: 3) printString.
    Transcript showCr: '/dev/fbinfo ' , (Fs read: '/dev/fbinfo').
    Transcript showCr: 'adapter mode ' , b mode printString.
    f := Form width: 800 height: 600.
    f fill: (Rect x: 700 y: 500 width: 90 height: 90) color: (Color r: 200 g: 30 b: 60).
    f fill: (Rect x: 0 y: 0 width: 50 height: 600) color: (Color r: 20 g: 230 b: 60).
    s showAll: f. s sync.
    Transcript showCr: 'frame buffer: ' , (s shownChecksum = (FramebufferDisplay checksumOf: f)) printString.
    Transcript showCr: ([b setWidth: 4000 height: 4000] on: HardwareError do: [:e | e messageText]).
    Transcript showCr: 'still ' , b mode printString , ', ' , (Fs read: '/dev/fbinfo').
    b register: 3 put: 16.
    Transcript showCr: 'a 16-bit mode refused by the kernel: ' , (hw sys: 12 a: '/dev/fbinfo' b: 'mode') printString , ', ' , (Fs read: '/dev/fbinfo').
    b setWidth: 800 height: 600.
    Transcript showCr: 'set again: ' , b mode printString].
  s close.
  sameScreen := [:dv | | form |
    dv session sync.
    form := dv painter form.
    (FramebufferDisplay checksumOf: (FramebufferDisplay screenRect: form bounds)) = (FramebufferDisplay checksumOf: form)].
  dev := NativeCellDevice on: DisplaySession open settings: UiSettings new.
  dev openTitle: 'Monolithe' columns: 80 rows: 25.
  Transcript showCr: 'desktop cells ' , dev columns printString , ' x ' , dev rows printString.
  d := Desktop on: (Screen width: dev columns height: dev rows).
  d device: dev.
  d mode: #floating.
  d refresh.
  Transcript showCr: 'desktop on the screen: ' , (sameScreen value: dev) printString.
  dev close.
  (hw leavesToSmalltalk: 'fb') ifTrue: [
    b setWidth: 640 height: 480.
    Transcript showCr: 'back to ' , (Fs read: '/dev/fbinfo')]
]
