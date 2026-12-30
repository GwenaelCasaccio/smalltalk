"Keyboard and mouse (epic #81, step 3): tests/os/run.sh types the keys and moves the mouse of
 keyboard-mouse.monitor through the QEMU monitor once this script says ready; the PS/2 bytes are
 decoded in Smalltalk (FramebufferDisplay) into the display helper's events, which the session
 turns into the terminal's (Key, MouseEvent)."
Eval [
  | s ev n describe |
  s := DisplaySession open.
  s openTitle: 'input' width: 100 height: 100.
  [(ev := s nextEvent) first == #size] whileFalse.
  describe := [:e |
    e isInteger
      ifTrue: [(Key isMouse: e) ifTrue: ['mouse ' , (MouseEvent from: e) describe] ifFalse: ['key ' , (Key describe: e)]]
      ifFalse: [e printString]].
  Transcript showCr: 'ready'.
  n := 0.
  [n < 14] whileTrue: [
    ev := s nextEvent.
    Transcript showCr: (describe value: ev).
    n := n + 1].
  s close
]
