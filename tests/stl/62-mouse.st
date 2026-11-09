Eval [
  | ev m |
  "événement brut tel que décodé par la VM : clic gauche en (9, 4)"
  ev := MouseEvent encode: 0 action: 0 x: 9 y: 4 mods: 0.
  (Key isMouse: ev) printNl.
  (Key isMouse: Key up) printNl.
  (Key isMouse: 97) printNl.
  m := MouseEvent from: ev.
  m printNl.
  m isPress printNl.
  m isLeft printNl.
  m x printNl.
  m y printNl.

  "glisser avec Ctrl, grandes coordonnées"
  m := MouseEvent from: (MouseEvent encode: 2 action: 2 x: 299 y: 119 mods: 4).
  m describe printNl.
  m ctrl printNl.
  m shift printNl.
  m isDrag printNl.

  "molette, relâche"
  (MouseEvent from: (MouseEvent encode: 5 action: 0 x: 0 y: 0 mods: 0)) isWheelDown printNl.
  (MouseEvent from: (MouseEvent encode: 0 action: 1 x: 3 y: 3 mods: 0)) isRelease printNl.
  (Key describe: (MouseEvent encode: 4 action: 0 x: 1 y: 2 mods: 1)) printNl.
  (MouseEvent from: (MouseEvent encode: 0 action: 0 x: 16383 y: 16383 mods: 15)) describe printNl
]
