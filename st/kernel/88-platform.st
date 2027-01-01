"Plateforme d'exécution : ce qui dépend de l'hôte (presse-papiers…) passe par Platform current, une
 instance de NativePlatform (binaire st, terminal réel) ou de WebPlatform (page web, VM en WASM :
 l'hôte le déclare par la variable ST_PLATFORM=web de son système de fichiers). Une méthode
 spécifique s'ajoute à chaque classe, le code commun ne teste pas la plateforme lui-même."
Object subclass: Platform [
  Platform class >> current [
    ^(Fs getenv: 'ST_PLATFORM') = 'web' ifTrue: [WebPlatform new] ifFalse: [NativePlatform new]
  ]
  "appelé par le pilote du binaire st (st/90-boot.lisp) juste avant d'écrire son image"
  Platform class >> warmUpBinaryImage [ Optimizer rememberForImage. self current warmUpBinaryImage ]
  warmUpBinaryImage [ ^self ]
  name [ ^self subclassResponsibility ]
  isWeb [ ^false ]
  isNative [ ^false ]
  "placement du modèle des conteneurs (VmWorld makeTemplate) et des répliques (89-replica.st) :
   une réplique se copie du modèle et s'en prend des instantanés, ce qu'un enfant d'un Web Worker
   ne permet pas"
  templatePlacement [ ^'' ]
  "des programmes externes peuvent-ils être lancés (commandes !…! du shell) ?"
  runsPrograms [ ^true ]
  "réflecteur des sessions répliquées proposé par défaut ; natif : un réflecteur Smalltalk sur cette
   machine (Reflector new listenOn: 7400) ; la page : celui du relais"
  reflectorAddress [ ^'localhost:7400' ]
  "PEM files of the system's TLS trust anchors, the first readable one is used (TlsAnchorSet class
   >> system answers nil when there is none: verify by pins or given anchors)"
  tlsAnchorPaths [ ^#() ]
  "moyen du presse-papiers du système (voir SystemClipboard)"
  clipboardBackend [ ^self subclassResponsibility ]
  "mounted volumes shown as places by the file manager (paths of folders): none by default"
  volumes [ ^#() ]
  "a channel to a started remote FFI helper (st-ffi, 88-ffi.st), or nil where there is none"
  ffiTransport [ ^nil ]
  "opens a file or a folder with the system's application (xdg-open, open: Fs openNative:)"
  openNative: aPath [ ^Fs openNative: aPath ]
  "freedesktop data and configuration folders, the user's first (XDG base directories): where
   shared-mime-info, desktop entries and mimeapps.list are read (FileKind, 86-filekinds.st); at most
   16 each, absolute paths only"
  dataDirectories [
    ^self xdg: 'XDG_DATA_HOME' default: '/.local/share' dirs: 'XDG_DATA_DIRS' defaults: '/usr/local/share:/usr/share'
  ]
  configDirectories [ ^self xdg: 'XDG_CONFIG_HOME' default: '/.config' dirs: 'XDG_CONFIG_DIRS' defaults: '/etc/xdg' ]
  xdg: homeVar default: homeSuffix dirs: dirsVar defaults: dirsDefault [
    | r h home ds |
    r := OrderedCollection new.
    h := Fs getenv: homeVar.
    home := Fs getenv: 'HOME'.
    (h notNil and: [h notEmpty])
      ifTrue: [r add: h]
      ifFalse: [(home notNil and: [home notEmpty]) ifTrue: [r add: home , homeSuffix]].
    ds := Fs getenv: dirsVar.
    (ds isNil or: [ds isEmpty]) ifTrue: [ds := dirsDefault].
    r addAll: (ds splitOn: $:).
    r := (r select: [:d | d notEmpty and: [d first = $/ and: [d size <= 4096]]]) asArray.
    ^r size > 16 ifTrue: [r copyFrom: 1 to: 16] ifFalse: [r]
  ]
  "starts a desktop entry's program on files, detached, never through a shell (one process a file
   for %f %u); refused without a graphical session or for a terminal program"
  launch: aDesktopEntry files: paths [
    aDesktopEntry terminal ifTrue: [^RunError signal: aDesktopEntry name , ' runs in a terminal'].
    Fs hasGraphicalSession ifFalse: [^RunError signal: 'no graphical session (DISPLAY, WAYLAND_DISPLAY)'].
    (aDesktopEntry argvsFor: paths) do: [:argv | | j |
      j := Job launch: argv options: 'merge'.
      j closeInput.
      [j wait. j forget] forkAt: Processor userBackgroundPriority].
    ^aDesktopEntry
  ]
  "répertoire des préférences de l'interface (~/.st), nil sans HOME"
  preferencesDirectory [
    | home |
    home := Fs getenv: 'HOME'.
    ^home isNil ifTrue: [nil] ifFalse: [home , '/.st']
  ]
  uiPreferencesPath [ ^self preferencePath: 'ui-language' ]
  preferencePath: aName [ | d | d := self preferencesDirectory. ^d isNil ifTrue: [nil] ifFalse: [d , '/' , aName] ]
  "contenu d'un fichier de préférences (texte), nil s'il n'existe pas ou sans répertoire"
  readPreference: aName [
    | p |
    p := self preferencePath: aName.
    ^(p notNil and: [Fs exists: p]) ifTrue: [Fs read: p] ifFalse: [nil]
  ]
  "écrit un fichier de préférences (le répertoire est créé au besoin) ; faux sans répertoire"
  writePreference: aName with: aString [
    | d |
    d := self preferencesDirectory.
    d isNil ifTrue: [^false].
    (Fs exists: d) ifFalse: [Fs mkdir: d].
    Fs write: d , '/' , aName with: aString.
    ^true
  ]
  "X server (88-x11.st): its DISPLAY, its Xauthority file, the directory of its local sockets and
   the host name of the Xauthority entries; nil everywhere means there is no X server (the web page,
   the bare-metal system)"
  x11DisplayName [ ^nil ]
  "Wayland (88-wayland.st, 95-wl*.st): the directory of the session's sockets (XDG_RUNTIME_DIR) and
   the session's display (WAYLAND_DISPLAY); nil means there is no Wayland (the web page, bare metal)"
  waylandRuntimeDirectory [ ^nil ]
  waylandDisplayName [ ^nil ]
  "the helper that makes the Wayland compositor the session on a Linux VT (ffi/st-session, issue
   #672): its path, nil when the platform has none"
  sessionHelperPath [ ^nil ]
  x11AuthorityPath [ ^nil ]
  x11SocketDirectory [ ^nil ]
  hostName [ ^nil ]
  "end a process of this host by its id (the window manager's kill of a client that does not answer,
   confirmed by the user); false when the platform cannot"
  killProcess: pid [ ^false ]
  printOn: aStream [ aStream nextPutAll: 'Platform('; print: self name; nextPut: $) ]
]

"binaire st : session graphique (Wayland, X11, macOS) ou SSH"
Platform subclass: NativePlatform [
  name [ ^#native ]
  "Debian and Ubuntu, Fedora and RHEL, openSUSE, Alpine, macOS and the BSDs, then the file the
   bare-metal disk image carries (os/mkimage)"
  tlsAnchorPaths [
    ^#('/etc/ssl/certs/ca-certificates.crt' '/etc/pki/tls/certs/ca-bundle.crt' '/etc/ssl/ca-bundle.pem'
      '/etc/ssl/cert.pem' '/usr/local/share/certs/ca-root-nss.crt' '/etc/st/tls/anchors.pem')
  ]
  "rien au chargement du noyau (harnais des tests) : l'image du binaire st est préchauffée par
   Platform class>>warmUpBinaryImage, appelé par son pilote (st-cli-main!) avant de l'écrire"
  warmUpImage [ ^self ]
  "caches du rendu natif (glyphes du code, icônes, décorations) aux échelles 1 et 2 : sans eux, la
   première image du bureau natif prend ≈ 2,5 s et les glyphes du code ≈ 1,8 s de plus"
  warmUpBinaryImage [ NativeCellDevice prewarmScales: #(1 2) ]
  "écran natif (IHM native) : l'assistant ST_DISPLAY, sinon st-display à côté de st, sinon
   ffi/st-display du dépôt, lancé comme un programme ; trames sur ses tubes"
  displayTransport: options [
    | candidates path |
    candidates := OrderedCollection new.
    (Fs getenv: 'ST_DISPLAY') ifNotNil: [:p | candidates add: p].
    (Smalltalk at: #StExecutable ifAbsent: [nil]) ifNotNil: [:exe | candidates add: (Fs dirname: exe) , '/st-display'].
    (Smalltalk at: #KernelDirectory ifAbsent: [nil]) ifNotNil: [:k | candidates add: k , '/../../ffi/st-display'].
    candidates add: 'ffi/st-display'.
    path := candidates detect: [:c | Fs exists: c] ifNone: [^DisplayError signal: 'st-display introuvable (make -C ffi st-display, ou ST_DISPLAY)'].
    ^RpcStreamTransport on: (JobByteStream on: (Job open: {path} , options))
  ]
  isNative [ ^true ]
  "ST_SESSION, else st-session next to st, else ffi/st-session of the repository (nil: none built)"
  sessionHelperPath [
    | candidates |
    candidates := OrderedCollection new.
    (Fs getenv: 'ST_SESSION') ifNotNil: [:p | candidates add: p].
    (Smalltalk at: #StExecutable ifAbsent: [nil]) ifNotNil: [:exe | candidates add: (Fs dirname: exe) , '/st-session'].
    (Smalltalk at: #KernelDirectory ifAbsent: [nil]) ifNotNil: [:k | candidates add: k , '/../../ffi/st-session'].
    candidates add: 'ffi/st-session'.
    ^candidates detect: [:c | Fs exists: c] ifNone: [nil]
  ]
  clipboardBackend [ ^SystemClipboard detectNative ]
  x11DisplayName [ | d | d := Fs getenv: 'DISPLAY'. ^(d isNil or: [d isEmpty]) ifTrue: [nil] ifFalse: [d] ]
  "XAUTHORITY, else ~/.Xauthority"
  x11AuthorityPath [
    | a home |
    a := Fs getenv: 'XAUTHORITY'.
    (a notNil and: [a notEmpty]) ifTrue: [^a].
    home := Fs getenv: 'HOME'.
    ^home isNil ifTrue: [nil] ifFalse: [home , '/.Xauthority']
  ]
  x11SocketDirectory [ ^'/tmp/.X11-unix' ]
  waylandRuntimeDirectory [ | d | d := Fs getenv: 'XDG_RUNTIME_DIR'. ^(d isNil or: [d isEmpty]) ifTrue: [nil] ifFalse: [d] ]
  waylandDisplayName [ | d | d := Fs getenv: 'WAYLAND_DISPLAY'. ^(d isNil or: [d isEmpty]) ifTrue: [nil] ifFalse: [d] ]
  hostName [
    #('/proc/sys/kernel/hostname' '/etc/hostname') do: [:p |
      (Fs exists: p) ifTrue: [ | h | h := (Fs read: p) trimSeparators. h isEmpty ifFalse: [^h]]].
    ^nil
  ]
  "kill(1), as a program: no primitive for it"
  killProcess: pid [
    (pid isInteger and: [pid > 1]) ifFalse: [^false].
    (Job open: {'kill'. '-KILL'. pid printString}) wait.
    ^true
  ]
  "the helper ST_FFI, else st-ffi next to st, else ffi/st-ffi of the repository; nil when none
   exists (it is started as a program: a light vat without programs gets an error)"
  ffiTransport [
    | candidates path |
    candidates := OrderedCollection new.
    (Fs getenv: 'ST_FFI') ifNotNil: [:p | candidates add: p].
    (Smalltalk at: #StExecutable ifAbsent: [nil]) ifNotNil: [:exe | candidates add: (Fs dirname: exe) , '/st-ffi'].
    (Smalltalk at: #KernelDirectory ifAbsent: [nil]) ifNotNil: [:k | candidates add: k , '/../../ffi/st-ffi'].
    candidates add: 'ffi/st-ffi'.
    path := candidates detect: [:c | [Fs exists: c] on: Error do: [:e | e return: false]] ifNone: [^nil].
    ^RpcStreamTransport on: (JobByteStream on: (Job open: {path}))
  ]
  "the folders under /media/USER and /run/media/USER (Linux) and /Volumes (macOS)"
  volumes [
    | user r |
    user := Fs getenv: 'USER'.
    r := OrderedCollection new.
    ((user isNil ifTrue: [#()] ifFalse: [{'/media/' , user. '/run/media/' , user}]) , #('/Volumes')) do: [:d |
      ([(Fs isDirectory: d) ifTrue: [Fs names: d] ifFalse: [#()]] on: FileError do: [:e | e return: #()]) do: [:n |
        | p | p := Fs join: d with: n.
        ([Fs isDirectory: p] on: FileError do: [:e | e return: false]) ifTrue: [r add: p]]].
    ^r asArray
  ]
]

"page web : la copie part par OSC 52 vers le terminal de la page, qui la range dans le
 presse-papiers du navigateur ; coller (Ctrl-V) est fait par le navigateur, qui envoie le texte
 comme un collage du terminal (Key pasteStart … pasteEnd) ; le menu Coller prend le texte interne"
Platform subclass: WebPlatform [
  name [ ^#web ]
  isWeb [ ^true ]
  "la page : le modèle dans la file déterministe (les copies ordinaires partent toujours dans un
   Web Worker, les répliques restent dans la page)"
  templatePlacement [ ^'det' ]
  runsPrograms [ ^false ]
  "the page has no system applications: files open in internal tools only"
  openNative: aPath [ ^Error new signal: 'no system application on the web page' ]
  dataDirectories [ ^#() ]
  configDirectories [ ^#() ]
  launch: aDesktopEntry files: paths [ ^Error new signal: 'no system application on the web page' ]
  reflectorAddress [ ^'reflector:' ]
  "the page has no system anchors (a browser does not lend its own to the VM): pins or given anchors"
  tlsAnchorPaths [ ^#() ]
  clipboardBackend [ ^#osc52 ]
  preferencesDirectory [ ^'/.st' ]
  "avant l'écriture de l'image de la page (99-zzwarmup.st) : caches du rendu natif remplis aux
   échelles d'écran courantes (pas de JIT des méthodes dans la page : la première image du bureau
   natif passe de ≈ 10 s à ≈ 1 s)"
  warmUpImage [ NativeCellDevice prewarmScales: #(1 2) ]
  "écran natif : le canvas de la page, par la socket réservée st-display:0 (web/www/net.js et
   display.js : même protocole que l'assistant)"
  displayTransport: options [
    | s |
    s := Socket connectAddress: 'st-display:0' options: ''.
    s waitConnected.
    ^RpcStreamTransport on: s
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array DisplayError Error FileError Fs Job JobByteStream NativeCellDevice Object Optimizer OrderedCollection
  Processor RpcStreamTransport RunError Smalltalk Socket SystemClipboard"
