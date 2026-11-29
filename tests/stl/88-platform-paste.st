"plateforme (88-platform) et collage du terminal au bureau : Key pasteStart … pasteEnd forment un
 seul texte collé dans la vue qui a le focus (Ctrl-Maj-V d'un terminal, Ctrl-V de la page web)"
Eval [
  | s d v feed paste nl |
  nl := String with: (Character value: 10).
  "binaire st : plateforme native ; la page déclare ST_PLATFORM=web"
  Platform current printNl.
  Platform current isNative printNl.
  Fs setenv: 'ST_PLATFORM' to: 'web'.
  Platform current printNl.
  Platform current isWeb printNl.
  Platform current clipboardBackend printNl.
  Fs unsetenv: 'ST_PLATFORM'.

  s := Screen width: 40 height: 10.
  d := Desktop on: s.
  v := TextView new.
  d open: v title: 'Texte'.
  feed := [:str | (Utf8 decode: str) do: [:c | d handleEvent: c]].
  paste := [:str | d handleEvent: Key pasteStart. feed value: str. d handleEvent: Key pasteEnd].
  feed value: 'ab'.
  "retours chariot du terminal : fins de ligne ; caractères non ASCII"
  paste value: 'x' , (String with: (Character value: 13)) , 'y été'.
  v text printNl.
  "le texte collé ne passe pas par les raccourcis : un retour chariot n'évalue rien, Ctrl n'est pas lu"
  (d handleEvent: Key pasteStart) printNl.
  d handleEvent: Key enter.
  d handleEvent: Key pasteEnd.
  v text printNl.
  "vue en lecture seule : rien"
  v readOnly: true.
  paste value: 'zz'.
  (v text includesSubstring: 'zz') printNl.
  "collage vide : rien"
  v readOnly: false.
  paste value: ''.
  v text size printNl
]
