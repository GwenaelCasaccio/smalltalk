"Plateforme d'exécution : ce qui dépend de l'hôte (presse-papiers…) passe par Platform current, une
 instance de NativePlatform (binaire st, terminal réel) ou de WebPlatform (page web, VM en WASM :
 l'hôte le déclare par la variable ST_PLATFORM=web de son système de fichiers). Une méthode
 spécifique s'ajoute à chaque classe, le code commun ne teste pas la plateforme lui-même."
Object subclass: Platform [
  Platform class >> current [
    ^(Fs getenv: 'ST_PLATFORM') = 'web' ifTrue: [WebPlatform new] ifFalse: [NativePlatform new]
  ]
  name [ ^self subclassResponsibility ]
  isWeb [ ^false ]
  isNative [ ^false ]
  "des programmes externes peuvent-ils être lancés (commandes !…! du shell) ?"
  runsPrograms [ ^true ]
  "moyen du presse-papiers du système (voir SystemClipboard)"
  clipboardBackend [ ^self subclassResponsibility ]
  uiPreferencesPath [
    | home |
    home := Fs getenv: 'HOME'.
    ^home isNil ifTrue: [nil] ifFalse: [home , '/.st/ui-language']
  ]
  printOn: aStream [ aStream nextPutAll: 'Platform('; print: self name; nextPut: $) ]
]

"binaire st : session graphique (Wayland, X11, macOS) ou SSH"
Platform subclass: NativePlatform [
  name [ ^#native ]
  isNative [ ^true ]
  clipboardBackend [ ^SystemClipboard detectNative ]
]

"page web : la copie part par OSC 52 vers le terminal de la page, qui la range dans le
 presse-papiers du navigateur ; coller (Ctrl-V) est fait par le navigateur, qui envoie le texte
 comme un collage du terminal (Key pasteStart … pasteEnd) ; le menu Coller prend le texte interne"
Platform subclass: WebPlatform [
  name [ ^#web ]
  isWeb [ ^true ]
  runsPrograms [ ^false ]
  clipboardBackend [ ^#osc52 ]
  uiPreferencesPath [ ^'/.st/ui-language' ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Fs Object SystemClipboard"
