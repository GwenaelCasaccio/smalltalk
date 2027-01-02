"City Hall (epic #734), step 11: the adviser's dialogue.
 By default the advisers answer with their scripted lines (CityAdviser, the game's and the mods').
 The player may enable a language model in the settings (CityHallSettings, the preference
 'cityhall-settings'): then a question goes to the local Claude CLI through LlmClient (89-llm.st),
 with what the mayor perceives and never the truth. Any failure of the model (missing command,
 timeout, offline) falls back to the scripted lines. An answer is dialogue only: it is cleaned,
 bounded and recorded in the game's journal as an #advice decision, which costs nothing and only adds
 a line to the chronicle; a replay and the other players read it there and never call the command."

Object subclass: CityHallSettings [
  | llm command |
  CityHallSettings class >> platform [ ^Platform current ]
  CityHallSettings class >> load [ ^self new readFrom: ((self platform readPreference: 'cityhall-settings') ifNil: ['']) ]
  "lines key=value: llm=on, and command=… (another local command that reads the prompt and prints text)"
  readFrom: aString [
    aString splitLines do: [:l |
      l = 'llm=on' ifTrue: [llm := true].
      ((l startsWith: 'command=') and: [l size > 8]) ifTrue: [command := l copyFrom: 9 to: l size]]
  ]
  printString [ ^(llm == true ifTrue: ['llm=on'] ifFalse: ['llm=off']) , (command isNil ifTrue: [''] ifFalse: [String lf , 'command=' , command]) ]
  "the command line of the language model: nil for the Claude CLI"
  command [ ^command ]
  client [
    | words |
    words := command isNil ifTrue: [#()] ifFalse: [command lines asArray].
    ^LlmClient command: ((words isEmpty ifTrue: [LlmCommand claude] ifFalse: [LlmCommand argv: words format: #text]) timeoutMs: 60000; yourself)
  ]
  save [ self class platform writePreference: 'cityhall-settings' with: self printString ]
  "the language model is off unless the player turns it on"
  llm [ ^llm == true ]
  llm: aBoolean [ llm := aBoolean == true ]
]

Object subclass: CityAdviserDialogue [
  | city mods client settings |
  CityAdviserDialogue class >> on: aCity mods: someMods settings: aSettings [ ^self new setCity: aCity mods: someMods settings: aSettings ]
  setCity: aCity mods: someMods settings: aSettings [ city := aCity. mods := someMods. settings := aSettings ]
  "the model's client: the settings' command, the Claude CLI by default; tests give a fake command"
  client [ ^client ifNil: [client := settings client] ]
  client: anLlmClient [ client := anLlmClient ]
  system [
    ^'You are the chief of staff of the mayor of a French town in a management game. Answer in French, in three sentences at most, ',
      'as a seasoned and honest civil servant. You know only the facts given; say when they are uncertain. Never invent figures.'
  ]
  requestFor: aQuestion [
    ^LlmRequest system: self system prompt: (CityAdviser factsOf: city) , 'Question: ' , (aQuestion copyFrom: 1 to: (aQuestion size min: 500))
      model: nil maxChars: 800
  ]
  usesModel [ ^settings llm ]
  "untrusted text as one line: control characters become blanks, at most n bytes, no character cut"
  CityAdviserDialogue class >> clean: aString max: n [
    | s k |
    s := aString copy.
    1 to: s size do: [:i | ((s at: i) value < 32 or: [(s at: i) value = 127]) ifTrue: [s at: i put: $ ]].
    s := s trimSeparators.
    s size <= n ifTrue: [^s].
    k := n.
    [k > 0 and: [Utf8 isContinuation: (s at: k + 1) value]] whileTrue: [k := k - 1].
    ^s copyFrom: 1 to: k
  ]
  CityAdviserDialogue class >> record: aText to: aQuestion in: aSim [
    aSim city isRunning ifFalse: [^nil].
    ^aSim submit: #advice args: {self clean: aQuestion max: 500. self clean: aText max: 1000}
  ]
  "{text. #model or #scripted}"
  ask: aQuestion [
    | lines |
    settings llm ifTrue: [
      [^{self class clean: (self client ask: (self requestFor: aQuestion)) text max: 1000. #model}] on: LlmError do: [:e | nil]].
    lines := CityAdviser linesFor: city mods: mods.
    ^{lines isEmpty ifTrue: [CityText at: #'city.adviser.nothing'] ifFalse: [lines first]. #scripted}
  ]
  CityAdviserDialogue class >> texts [
    ^#(
      #(#'city.adviser.nothing' 'Nothing urgent that I know of, mayor.' 'Rien d''urgent à ma connaissance, monsieur le maire.')
      #(#'city.ui.askAdviser' 'Your question to the chief of staff:' 'Votre question au directeur de cabinet :')
      #(#'city.ui.adviserAsked' 'The chief of staff is thinking…' 'Le directeur de cabinet réfléchit…')
      #(#'city.ui.adviserModel' 'Chief of staff (model): {text}' 'Directeur de cabinet (modèle) : {text}')
      #(#'city.ui.adviserScripted' 'Chief of staff: {text}' 'Directeur de cabinet : {text}')
      #(#'city.ui.llmOn' 'The advisers use the language model (Claude CLI).' 'Les conseillers utilisent le modèle de langue (Claude CLI).')
      #(#'city.ui.llmOff' 'The advisers use their scripted lines.' 'Les conseillers utilisent leurs répliques écrites.')
      #(#'city.ui.askMod' 'Mod file (JSON) for a new game:' 'Fichier d''extension (JSON) pour une nouvelle partie :')
      #(#'city.ui.mods' 'Mods: {names}' 'Extensions : {names}'))
  ]
]

"requires: Array CityAdviser CityText LlmClient LlmCommand LlmError LlmRequest Object Platform String Utf8"
