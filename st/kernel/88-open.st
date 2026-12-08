"Ouverture native d'un fichier ou d'un répertoire par l'application par défaut du système :
 xdg-open (Linux, BSD), open (macOS) ; ST_OPENER ou Fs opener: pour en choisir un autre. Le
 programme est lancé sans bloquer (job détaché, sorties ignorées, oublié à sa fin). Sous Linux sans
 session graphique (ni DISPLAY ni WAYLAND_DISPLAY : SSH, console), xdg-open lancerait un programme en
 mode texte sur le terminal du bureau : refusé (RunError), utiliser run tty:."

Fs class extend [
  "ouvreur choisi : Fs opener: (nil = automatique), sinon ST_OPENER, sinon xdg-open ou open trouvé
   dans le PATH ; nil si aucun"
  opener [
    | o |
    o := Smalltalk at: #NativeOpener ifAbsent: [nil].
    o isNil ifFalse: [^o].
    o := self getenv: 'ST_OPENER'.
    (o notNil and: [o notEmpty]) ifTrue: [^o].
    ^#('xdg-open' 'open') detect: [:p | (Run new which: p) notNil] ifNone: [nil]
  ]
  opener: aStringOrNil [ Smalltalk at: #NativeOpener put: aStringOrNil ]
  "une session graphique est-elle disponible pour xdg-open ?"
  hasGraphicalSession [
    ^#('DISPLAY' 'WAYLAND_DISPLAY') anySatisfy: [:v | | x | x := self getenv: v. x notNil and: [x notEmpty]]
  ]
  "ouvre path avec l'application par défaut ; rend le chemin absolu"
  openNative: path [
    | p o j |
    p := self absolute: path.
    (self exists: p) ifFalse: [^FileError code: 2 path: p].
    o := self opener.
    o isNil ifTrue: [^RunError signal: 'open: no native opener (xdg-open, open) ; set ST_OPENER'].
    ((self basename: o) = 'xdg-open' and: [self hasGraphicalSession not]) ifTrue: [
      ^RunError signal: 'open: no graphical session (DISPLAY, WAYLAND_DISPLAY) ; use run tty: ''' , o , ' ' , p , ''''].
    j := Job launch: (Array with: o with: p) options: 'merge'.
    j closeInput.
    "le programme se détache vite (ou ouvre une fenêtre) : on l'oublie à sa fin, sans attendre"
    [j wait. j forget] forkAt: Processor userBackgroundPriority.
    ^p
  ]
]

"commande des shells : open file: p (ou dir:)"
Command subclass: Open [
  helpText [ ^'open file: path       open a file with the default application of the system (xdg-open, open)
  open dir: path        same for a directory (file manager)
  open opener           program used (ST_OPENER, or xdg-open / open found in PATH)
  open use: #edit for: ''log''      how files with this extension are opened (click in a desktop shell):
                                  #edit #native #outline #view, or a command where % is the quoted path,
                                  e.g. open use: ''run tty: less  , %'' for: ''log''
  open forget: ''log''              back to the default (text: editor, otherwise native)
  open openers                    the registered extensions' ]
  value [ ^self helpText ]
  file: path [ ^Fs openNative: path ]
  dir: path [ ^Fs openNative: path ]
  opener [ ^Fs opener ]
  use: how for: ext [ ^FileEntry opener: how for: ext ]
  forget: ext [ ^FileEntry removeOpenerFor: ext ]
  openers [ ^FileEntry openers ]
  printOn: aStream [ aStream nextPutAll: 'open' ]
]

Eval [ Smalltalk at: 'open' put: Open new ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Command FileEntry FileError Fs Job Processor Run RunError Smalltalk"
