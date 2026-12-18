"Migration des images, étape 8 (#79) : la commande `st image …` (ImageCommand, appelée comme par le
 binaire) et la politique de compatibilité sur le système entier : save, verify, une image de contrat
 N-1 (code sans SEND_SPECIAL ni méthodes rapides, tables rangées pour une autre fonction de hachage)
 migrée par la chaîne complète avec un changelog d'application, refus, puis la même image N-1 démarrée
 directement (migrée à la volée à l'import) qui passe ses tests."
Object subclass: ImgApp [
  | names |
  init [ names := Dictionary new. #('ada' 'grace' 'barbara') doWithIndex: [:n :i | names at: n put: i * 10] ]
  scoreOf: n [ ^names at: n ifAbsent: [0] ]
]
TestCase subclass: ImgAppTest [
  testScores [ (self expect: ((ImgAppData scoreOf: 'grace') + (ImgAppData scoreOf: 'barbara'))) to equal: 50 ]
  testMissing [ (self expect: (ImgAppData scoreOf: 'linus')) to equal: 0 ]
]
Eval [
  | r e out old fnv |
  Smalltalk at: #ImgAppData put: ImgApp new init.
  Fs mkdir: '/cmd'.
  r := ImageCommand capture: #('save' '/cmd/a.stimage').
  Transcript showCr: 'save: ' , r printString.
  r := ImageCommand capture: #('verify' '/cmd/a.stimage').
  Transcript showCr: 'verify: ' , r printString.
  r := ImageCommand capture: #('frobnicate').
  Transcript showCr: 'unknown: ' , (r at: 1) printString , ' ' , ((r at: 2) first: 1) printString.
  Transcript showCr: 'policy: ' , ({1. 0. -1} collect: [:v | ImageMigrationChain policyFor: v current: 1]) printString.
  "image de contrat N-1 : ce que le runtime d'avant aurait écrit"
  out := WriteStream on: (String new: 20000).
  ImageContract current text splitLines do: [:l | | w |
    w := l lines.
    ((w size >= 3 and: [(w at: 1) = 'opcode' and: [(w at: 3) = 'SEND_SPECIAL']]) or: [w notEmpty and: [(w at: 1) = 'quick']])
      ifFalse: [
        (w size >= 3 and: [(w at: 1) = 'opcode' and: [(w at: 2) asInteger > 28]])
          ifTrue: [out nextPutAll: 'opcode '; print: (w at: 2) asInteger - 1; nextPutAll: (l copyFrom: 8 + (w at: 2) size to: l size)]
          ifFalse: [
            (w notEmpty and: [(w at: 1) = 'contract']) ifTrue: [out nextPutAll: 'contract '; print: ImageContract current version - 1]
            ifFalse: [(w notEmpty and: [(w at: 1) = 'hash']) ifTrue: [out nextPutAll: 'hash string fnv1a 30'] ifFalse: [out nextPutAll: l]]].
        out nl]].
  old := ImageContract fromText: out contents.
  fnv := [:bytes | | h | h := 2166136261. bytes do: [:c | h := ((h bitXor: c value) * 16777619) bitAnd: 4294967295]. h bitAnd: 1073741823].
  e := ImageEditor on: (ImageHeap read: '/cmd/a.stimage').
  e rehashCollections: fnv.
  e translateCodeTo: old.
  e writeTo: '/cmd/old.stimage'.
  "l'éditeur tient tout le graphe de l'image : rendu avant la migration (qui en relit un autre)"
  e := nil.
  Smalltalk gcAtOnce.
  Transcript showCr: 'old contract: ' , (ImageFile read: '/cmd/old.stimage') header contract version printString.
  Fs write: '/cmd/app.changelog' with: 'step 0 1 bonus
require class ImgApp ivars names
add method ImgApp ''bonus ^(self scoreOf: ''''ada'''') * 2''
'.
  r := ImageCommand capture: #('migrate' '/cmd/old.stimage' '-o' '/cmd/new.stimage' '--changelog' '/cmd/app.changelog').
  "les nombres dépendent du noyau : le début de chaque ligne"
  Transcript showCr: 'migrate: ' , (r at: 1) printString.
  (r at: 2) do: [:l | Transcript showCr: '  ' , ((l includes: $:) ifTrue: [l copyFrom: 1 to: (l indexOf: $:) - 1] ifFalse: [(l startsWith: 'objects') ifTrue: ['objects'] ifFalse: [l]])].
  Transcript showCr: 'bonus source: ' , ((ImageInspector read: '/cmd/new.stimage') methodSource: 'ImgApp>>bonus').
  r := ImageCommand capture: #('migrate' '/cmd/old.stimage' '-o' '/cmd/new.stimage').
  Transcript showCr: 'again: ' , r printString.
  r := ImageCommand capture: #('migrate' '/cmd/old.stimage').
  Transcript showCr: 'no output: ' , (r at: 1) printString.
  "la même image N-1 démarrée telle quelle : migrée à la volée, puis ses tests"
  ImageCommand cliRun: #('start' '/cmd/old.stimage' '--eval' '| r |
    r := ImgAppTest run.
    Transcript showCr: ''started: '' , r passed size printString , '' passed, '' , (r outcomes size - r passed size) printString , '' not''.
    Transcript showCr: ''contract: '' , (Fs exists: ''/cmd/old.stimage.contract'' , ImageContract current version printString) printString.
    true')
]
