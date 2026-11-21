"Shell du bureau : une erreur n'ouvre pas le débogueur — message dans le bloc (cd vers un chemin
 absent, message incompris, fichier absent), pile gardée (Voir la pile) ; Relancer dans le
 débogueur l'appelle, comme le Workspace (ToolEval class>>debug: remplacé le temps du test par une
 version qui note l'appel)"
Eval [
  | s d t b entries src |
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  src := ToolEval class sourceCodeAt: #debug:.
  ToolEval class compile: 'debug: anException [ Smalltalk at: #ZzDebugged put: anException messageText. ^#abandon ]'.
  Smalltalk at: #ZzDebugged put: nil.
  t := ShellTool openIn: d.
  Fs mkdir: '/se'.
  t setCwd: '/se'.
  b := t run: 'cd to: ''/nulle/part'''.
  t waitIdle.
  {b state. b resultLines first text. t cwd. ZzDebugged} printNl.
  b := t run: '3 zork'.
  t waitIdle.
  {b state. b resultLines first text. ZzDebugged} printNl.
  (b frames includesSubstring: 'doit') printNl.
  b := t run: 'cat file: ''absent.txt'''.
  t waitIdle.
  {b state. b resultLines first text} printNl.
  entries := (t blockActions: b) collect: [:a | a key].
  {entries includes: 'Voir la pile'. entries includes: 'Relancer dans le débogueur'} printNl.
  "un bloc réussi n'a ni l'une ni l'autre"
  b := t run: '3 + 4'.
  t waitIdle.
  entries := (t blockActions: b) collect: [:a | a key].
  {b value. entries includes: 'Voir la pile'. entries includes: 'Relancer dans le débogueur'} printNl.
  "relancé dans le débogueur : debug: est appelé"
  b := t runDebugging: 'cd to: ''/nulle/part'''.
  t waitIdle.
  {b state. ZzDebugged} printNl.
  "Workspace : le débogueur, comme avant"
  Smalltalk at: #ZzDebugged put: nil.
  (ToolEval evaluate: '1/0' for: nil) first printNl.
  ZzDebugged printNl.
  ToolEval class compile: src.
  Smalltalk removeKey: #ZzDebugged
]
