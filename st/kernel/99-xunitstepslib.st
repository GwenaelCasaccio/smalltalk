"Bibliothèque d'étapes d'intégration (plan des tests, étape 8), disponibles dans tout scénario :
 bureau sur un écran en mémoire (touches par leur nom : KeyChord), fichiers (dans un répertoire
 temporaire du scénario, retiré à la fin), évaluation de code Smalltalk et de commandes des shells,
 conteneurs. Phrases : voir docs/tests.md."

"--- bureau : un écran en mémoire, les touches passent par Desktop>>handleEvent:"
StepDefinitions subclass: DesktopSteps [
  | screen desktop |
  desktop [ ^desktop ]
  screen [ ^screen ]
  "le bureau du scénario (créé au premier besoin : 120x40)"
  ensureDesktop [ desktop isNil ifTrue: [self desktopWidth: 120 height: 40]. ^desktop ]
  desktopWidth: w height: h [
    <given: 'a desktop of {int}x{int}'>
    screen := Screen width: w height: h.
    desktop := Desktop on: screen.
    context at: #desktop put: desktop.
    desktop draw
  ]
  defaultDesktop [ <given: 'a desktop'> self desktopWidth: 120 height: 40 ]
  open: aName [
    <when: 'I open the application {string}'>
    | before |
    self ensureDesktop.
    (Application descriptorNamed: aName) isNil ifTrue: [^self fail: 'application inconnue : ' , aName].
    before := desktop applications size.
    desktop launch: aName.
    self redraw
  ]
  type: aString [
    <when: 'I type {string}'>
    self ensureDesktop.
    "un événement par caractère (point de code), pas par octet UTF-8"
    aString codePointsDo: [:cp | desktop handleEvent: cp].
    self redraw
  ]
  "touches par leur nom : Enter, Ctrl-S, Alt-X, F9, ou une séquence Ctrl-X Ctrl-S"
  press: aString [
    <when: 'I press {string}'>
    self ensureDesktop.
    ((KeySequence parse: aString) ifNil: [^self error: 'touches inconnues : ' , aString]) chords do: [:k | desktop handleEvent: k asEvent].
    self redraw
  ]
  pressTimes: aString count: n [
    <when: 'I press {string} {int} times'>
    n timesRepeat: [self press: aString]
  ]
  clickAt: x y: y [
    <when: 'I click at {int},{int}'>
    self ensureDesktop.
    desktop handleEvent: (MouseEvent encode: 0 action: 0 x: x y: y mods: 0).
    desktop handleEvent: (MouseEvent encode: 0 action: 1 x: x y: y mods: 0).
    self redraw
  ]
  waitMs: n [ <when: 'I wait {int} ms'> (Delay forMilliseconds: n) wait. self redraw ]
  redraw [ desktop draw ]
  screenText [ self ensureDesktop. desktop draw. ^screen lines ]
  screenShows: aString [
    <then: 'the screen shows {string}'>
    (self screenText anySatisfy: [:l | (l indexOfSubstring: aString) > 0]) ifFalse: [
      self fail: 'l''écran ne montre pas ' , aString printString , ' :' , (String with: (Character value: 10)) , self screenDump]
  ]
  screenDoesNotShow: aString [
    <then: 'the screen does not show {string}'>
    (self screenText anySatisfy: [:l | (l indexOfSubstring: aString) > 0]) ifTrue: [
      self fail: 'l''écran montre ' , aString printString , ' :' , (String with: (Character value: 10)) , self screenDump]
  ]
  screenDump [
    | w |
    w := WriteStream on: (String new: 1024).
    (self screenText reject: [:l | l trimSeparators isEmpty]) do: [:l | w nextPutAll: '| '; nextPutAll: l trimSeparators] separatedBy: [w nl].
    ^w contents
  ]
  activeWindowIs: aString [
    <then: 'the active window is {string}'>
    (self expect: (self ensureDesktop active ifNotNil: [:w | w title])) to equal: aString
  ]
  activeWindowTitleContains: aString [
    <then: 'the active window title contains {string}'>
    (self expect: (self ensureDesktop active ifNotNil: [:w | w title] ifNil: [''])) to containText: aString
  ]
  windowCount: n [
    <then: 'there is/are {int} window(s)'>
    (self expect: self ensureDesktop windows) to haveSize: n
  ]
]

"--- fichiers : chaque scénario a son répertoire temporaire (répertoire courant de son processus),
 retiré à la fin ; les chemins des étapes sont relatifs à lui"
StepDefinitions subclass: FileSteps [
  | dir previous |
  directory [ ^dir ]
  ensureDirectory [
    dir isNil ifTrue: [
      dir := '/tmp/st-scenario-' , (Crypto randomHex: 8).
      (Fs isDirectory: '/tmp') ifFalse: [Fs mkdir: '/tmp'].
      Fs mkdir: dir.
      previous := Fs cwd.
      Fs chdir: dir.
      context at: #directory put: dir].
    ^dir
  ]
  afterScenario: aPickle [
    dir isNil ifTrue: [^self].
    [previous isNil ifFalse: [Fs chdir: previous]] on: Error do: [:e | nil].
    [rm forever: dir] on: Error do: [:e | nil].
    dir := nil
  ]
  writeFile: aPath text: aString [ self ensureDirectory. Fs write: aPath with: aString ]
  fileContaining: aPath docString: aString [ <given: 'a file {string} containing:'> self writeFile: aPath text: aString ]
  file: aPath containing: aString [ <given: 'a file {string} containing {string}'> self writeFile: aPath text: aString ]
  emptyFile: aPath [ <given: 'an empty file {string}'> self writeFile: aPath text: '' ]
  directory: aPath [ <given: 'a directory {string}'> self ensureDirectory. Fs mkdir: aPath ]
  workingDirectory [ <given: 'a temporary directory'> self ensureDirectory ]
  fileExists: aPath [ <then: 'the file {string} exists'> self ensureDirectory. (self expect: (Fs exists: aPath)) to beTrue ]
  fileMissing: aPath [ <then: 'the file {string} does not exist'> self ensureDirectory. (self expect: (Fs exists: aPath)) to beFalse ]
  fileIs: aPath docString: aString [
    <then: 'the file {string} contains exactly:'>
    self ensureDirectory.
    (self expect: (Fs read: aPath)) to equal: aString
  ]
  file: aPath contains: aString [
    <then: 'the file {string} contains {string}'>
    self ensureDirectory.
    (self expect: (Fs read: aPath)) to containText: aString
  ]
]

"--- évaluation : code Smalltalk (doc string ou chaîne), commandes des shells (ls, cat…) ; résultat,
 erreur et sortie du Transcript gardés pour les étapes Then"
StepDefinitions subclass: EvalSteps [
  | result error output |
  result [ ^result ]
  evaluate: aString [
    error := nil. result := nil.
    output := Transcript capture: [
      result := [Compiler evaluate: aString] on: Error do: [:e | error := e. nil]].
    context at: #result put: result
  ]
  evaluateDoc: aString [ <when: 'I evaluate:'> self evaluate: aString ]
  evaluateString: aString [ <when: 'I evaluate {string}'> self evaluate: aString ]
  runCommand: aString [ <when: 'I run the command {string}'> self evaluate: aString. error isNil ifTrue: [output := output , (result ifNil: [''] ifNotNil: [:r | r shellString])] ]
  noError [ error isNil ifFalse: [^self fail: 'erreur inattendue : ' , error messageText] ]
  resultIs: aString [ <then: 'the result is {string}'> self noError. (self expect: result printString) to equal: aString ]
  resultPrints: aString [ <then: 'the result prints as:'> self noError. (self expect: result printString) to equal: aString ]
  resultDisplays: aString [ <then: 'the result displays as {string}'> self noError. (self expect: result displayString) to equal: aString ]
  errorSignaled: aString [
    <then: 'an error {string} is signaled'>
    error isNil ifTrue: [^self fail: 'aucune erreur ; résultat : ' , (Matcher print: result)].
    (self expect: error messageText) to containText: aString
  ]
  outputShows: aString [ <then: 'the output contains {string}'> self noError. (self expect: output withoutAnsi) to containText: aString ]
  outputIs: aString [ <then: 'the output is:'> self noError. (self expect: output withoutAnsi trimSeparators) to equal: aString trimSeparators ]
]

"--- conteneurs : un conteneur par scénario (remis à zéro depuis le système courant), évaluation"
StepDefinitions subclass: ContainerSteps [
  | answer failure |
  Shared := nil.
  ContainerSteps class >> world [
    (Shared isNil or: [Shared isDead]) ifTrue: [Shared := World new: 16777216] ifFalse: [Shared resetFrom: nil].
    ^Shared
  ]
  world [ ^context at: #world ifAbsent: [self error: 'pas de conteneur (Given a container)'] ]
  container [
    <given: 'a container'>
    Smalltalk isInContainer ifTrue: [^self skip: 'déjà dans un conteneur'].
    context at: #world put: ContainerSteps world
  ]
  evaluateIn: aString [
    <when: 'I evaluate in the container {string}'>
    failure := nil.
    answer := [self world evaluate: aString] on: WorldError do: [:e | failure := e messageText. nil]
  ]
  containerAnswer: aString [
    <then: 'the container answers {string}'>
    failure isNil ifFalse: [^self fail: 'erreur dans le conteneur : ' , failure].
    (self expect: answer printString) to equal: aString
  ]
  containerFails: aString [
    <then: 'the container reports {string}'>
    (self expect: failure) not to beNil.
    (self expect: failure) to containText: aString
  ]
  hostUnchanged: aName [
    <then: 'the host has no global {string}'>
    (self expect: (Smalltalk includesKey: aName asSymbol)) to beFalse
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Character Compiler Crypto Delay Desktop Error Fs KeySequence Matcher MouseEvent Screen
  Smalltalk StepDefinitions String Transcript World WorldError WriteStream rm"
