"Profileur dans les outils : commande des shells `profile`, ouverture de KCachegrind / qcachegrind,
 « Profile it » du Workspace (94-tools.st), visionneuse du bureau (ProfileViewer)."

Profiler class extend [
  "programme de visualisation : Profiler viewer: 'chemin', sinon ST_KCACHEGRIND, sinon kcachegrind
   ou qcachegrind du PATH ; nil s'il n'y en a pas"
  viewer [
    | v |
    v := Smalltalk at: #ProfileViewerProgram ifAbsent: [nil].
    v isNil ifFalse: [^v].
    v := Fs getenv: 'ST_KCACHEGRIND'.
    (v notNil and: [v notEmpty]) ifTrue: [^v].
    ^#('kcachegrind' 'qcachegrind') detect: [:p | (Run new which: p) notNil] ifNone: [nil]
  ]
  viewer: aStringOrNil [ Smalltalk at: #ProfileViewerProgram put: aStringOrNil ]
  "ouvre un fichier callgrind dans KCachegrind (détaché) ; rend le chemin absolu"
  openViewerOn: aPath [
    | p v j |
    p := Fs absolute: aPath.
    (Fs exists: p) ifFalse: [^FileError code: 2 path: p].
    v := self viewer.
    v isNil ifTrue: [^RunError signal: 'profile: no KCachegrind (kcachegrind, qcachegrind) ; set ST_KCACHEGRIND or Profiler viewer:'].
    Fs hasGraphicalSession ifFalse: [^RunError signal: 'profile: no graphical session (DISPLAY, WAYLAND_DISPLAY) ; try callgrind_annotate ' , p].
    j := Job launch: (Array with: v with: p) options: 'merge'.
    j closeInput.
    [j wait. j forget] forkAt: Processor userBackgroundPriority.
    ^p
  ]
]

ProfileResult extend [
  shellString [ ^self reportString ]
  "écrit le profil (callgrind, sources) dans aPath et l'ouvre dans KCachegrind"
  openViewerAt: aPath [ self writeCallgrind: aPath. ^Profiler openViewerOn: aPath ]
]

"profile run: [ … ] : rapport ; to: 'x.callgrind' : fichier callgrind et sources ; open: : KCachegrind"
Command subclass: ProfileCommand [
  | last |
  helpText [ ^'profile run: [ ... ]                 profile the block (report ; the result is kept : profile last)
  profile run: [ ... ] to: ''p.callgrind''  also write it in callgrind format (+ p.callgrind.sources/)
  profile run: [ ... ] period: n         sampling period in VM instructions (default 10000)
  profile write: ''p.callgrind''           write the last profile
  profile open: ''p.callgrind''            open a callgrind file in KCachegrind (qcachegrind, ST_KCACHEGRIND)
  profile view                         open the last profile in KCachegrind (written to /tmp)
  profile last                         the last ProfileResult (value, roots, data, reportString)' ]
  value [ ^last isNil ifTrue: [self help] ifFalse: [last] ]
  run: aBlock [ ^last := Profiler spyOn: aBlock ]
  run: aBlock period: n [ ^last := Profiler spyOn: aBlock period: n ]
  run: aBlock to: aPath [ last := Profiler spyOn: aBlock. last writeCallgrind: aPath. ^last ]
  last [ ^last ]
  write: aPath [ last isNil ifTrue: [^RunError signal: 'profile: no profile yet']. ^last writeCallgrind: aPath ]
  open: aPath [ ^Profiler openViewerOn: aPath ]
  view [
    last isNil ifTrue: [^RunError signal: 'profile: no profile yet'].
    ^last openViewerAt: '/tmp/st-profile.callgrind'
  ]
  printOn: aStream [ aStream nextPutAll: 'profile' ]
]

Eval [ Smalltalk at: 'profile' put: ProfileCommand new ]
