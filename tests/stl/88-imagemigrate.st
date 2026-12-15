"Migration des images, étape 4 (#75) : une chaîne de trois étapes réelles (classe renommée,
 littéral remplacé, variable ajoutée, méthode déplacée, variable renommée) appliquée au système
 entier écrit (chaque étape vérifiée), puis l'image migrée importée par le runtime : le code et les
 instances suivent, on y compile et on y travaille. L'import vient en dernier : le reste du fichier
 ne tourne plus dans l'image importée."
Object subclass: ImgShape [
  | w h |
  setW: a h: b [ w := a. h := b ]
  area [ ^w * h ]
  label [ ^'shape' ]
]
ImgShape subclass: ImgSquare [
  | tag |
  tag [ ^tag ]
  tag: t [ tag := t ]
]
Eval [
  | log done j |
  Smalltalk at: #ImgShapes put: {ImgShape new setW: 2 h: 3. (ImgSquare new setW: 4 h: 4) tag: #sq; yourself}.
  Fs mkdir: '/mig'.
  ImageWriter snapshot writeTo: '/mig/a.stimage'.
  log := ImageChangelog fromText: 'step 0 1 rename
require class ImgShape ivars w h
require absent class ImgRect
rename class ImgShape ImgRect
replace literal ImgRect>>label ''shape'' ''rect''
step 1 2 depth
add ivar ImgRect d
step 2 3 tidy
move method ImgRect>>label ImgSquare
rename ivar ImgRect w width
'.
  done := log migrate: '/mig/a.stimage' to: '/mig/b.stimage'.
  Transcript showCr: 'steps: ' , (done collect: [:s | s from printString , '->' , s to printString]) asArray printString.
  j := ImageJournal of: (ImageFile read: '/mig/b.stimage').
  Transcript showCr: 'migrations: ' , j migrationCount printString.
  Transcript showCr: 'schema: ' , ((ImageFile read: '/mig/b.stimage') header at: 'schema').
  Transcript showCr: 'changelog: ' , ((j linesAt: 'step') select: [:l | l startsWith: 'changelog']) size printString.
  ImageLoader install: '/mig/b.stimage' thenEvaluate: '
    | r s |
    r := ImgShapes first. s := ImgShapes last.
    Transcript showCr: ''old name: '' , (Smalltalk includesKey: #ImgShape) printString.
    Transcript showCr: ''classes: '' , r class name , '' '' , s class name , '' '' , s class superclass name.
    Transcript showCr: ''ivars: '' , ImgRect instVarNames printString , '' '' , ImgSquare instVarNames printString.
    Transcript showCr: ''area: '' , r area printString , '' '' , s area printString.
    Transcript showCr: ''tag: '' , s tag printString.
    Transcript showCr: ''label: '' , s label , '' '' , (r respondsTo: #label) printString.
    ImgRect compile: ''depth ^d''.
    ImgRect compile: ''depth: x d := x''.
    r depth: 7.
    Transcript showCr: ''depth: '' , r depth printString , '' '' , s depth printString , '' '' , (ImgRect new setW: 1 h: 1; depth) printString.
    Smalltalk gc.
    Transcript showCr: ''after gc: '' , r area printString , '' '' , s tag printString.
    true'
]
