"Recettes de modèles (WorldSpec) : clone + extensions ; chargement dans le modèle puis dans l'hôte ;
 extension en échec ; rebuild ; Smalltalk loadSource:"
Eval [
  | spec t w r |
  Fs mkdir: '/ext'. Fs chdir: '/ext'.
  Fs write: '/ext/meeting.st' with: 'OutlineNode subclass: Meeting [
  | who |
  who [ ^who ]
  who: people [ who := people ]
  kind [ ^#meeting ]
]
Eval [ Smalltalk at: #MeetingLoaded put: (Smalltalk at: #MeetingLoaded ifAbsent: [0]) + 1 ]'.
  Fs write: '/ext/double.st' with: 'Integer extend [ double [ ^self * 2 ] ]'.
  Fs write: '/ext/casse.st' with: 'Object subclass: Casse [ m [ ^ ] ]'.
  Smalltalk at: #SessionSecret put: 'motdepasse'.
  "--- loadSource: dans l'hôte"
  (Smalltalk loadSource: 'Object subclass: HostLoaded [ v [ ^42 ] ]') printNl.
  HostLoaded new v printNl.
  (Smalltalk loadSource: 'Object subclass: X [ m [ ^ ] ]') printNl.
  "--- recette clone + extensions"
  spec := WorldSpec clone.
  spec addExtension: 'meeting.st'; addExtension: 'double.st'.
  spec printNl.
  spec extensions printNl.
  spec isBuilt printNl.
  t := spec template.
  spec isBuilt printNl.
  (t evaluate: 'Meeting new who: #(#a #b); who') printNl.
  (t evaluate: '21 double') printNl.
  (t evaluate: 'Smalltalk includesKey: #SessionSecret') printNl.
  "chargées aussi dans l'hôte, une fois"
  (Meeting new who: #(#x); who) printNl.
  21 double printNl.
  (Smalltalk at: #MeetingLoaded) printNl.
  spec rebuild.
  (Smalltalk at: #MeetingLoaded) printNl.
  "les mondes clonés de la recette ont les extensions"
  w := spec newWorld.
  (w evaluate: '(Meeting new who: #(1 2 3); who) size') printNl.
  "--- une extension en échec : la construction échoue, l'hôte n'est pas touché"
  spec := WorldSpec clone.
  spec addExtension: 'casse.st'.
  r := [spec build. #construit] on: WorldError do: [:e | e messageText].
  r printNl.
  (Smalltalk includesKey: #Casse) printNl.
  spec isBuilt printNl.
  r := [(WorldSpec clone addExtension: 'absent.st'; yourself) build. #construit] on: WorldError do: [:e | e messageText].
  r printNl.
  "retirer une extension"
  spec removeExtension: 'casse.st'.
  spec extensions size printNl.
  spec build isDead printNl.
  "loadSource: refusé dans un monde scellé (par le scellé : le chargeur Smalltalk ne crée pas la classe)"
  w sealed: true.
  ([w evaluate: 'Smalltalk loadSource: ''Object subclass: Y [ ]'''] on: WorldError do: [:e | e messageText]) printNl
]
