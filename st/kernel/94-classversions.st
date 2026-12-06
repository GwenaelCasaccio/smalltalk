"Historique des classes, étape 5 : versions du code. Différences entre deux versions (ligne à ligne,
 sur le texte complet de la classe) ou entre une version et la classe vivante ; retour à une
 version : le changeset du système vivant vers cette version (ChangeList d'un modèle chargé du
 source de la version, plus le retrait des méthodes que la version n'a pas, des deux côtés),
 appliqué par le Deployer, tout ou rien (vérifié avant, défait si une étape échoue : DeployError,
 rien n'a changé). Le retour est noté dans l'historique comme un événement de plus."

ClassVersion extend [
  "différence ligne à ligne de aVersion (l'ancienne) à celle-ci"
  diffFrom: aVersion [ ^LineDiff old: (aVersion isNil ifTrue: [nil] ifFalse: [aVersion source]) new: source ]
  "différence de la classe vivante à cette version (ce qu'un retour changerait)"
  diffFromLive [
    | c |
    c := Smalltalk at: className asSymbol ifAbsent: [nil].
    ^LineDiff old: ((c isKindOf: Behavior) ifTrue: [c fileOutString] ifFalse: [nil]) new: source
  ]
  "la classe vivante de ce nom est-elle exactement cette version ?"
  isLive [
    | c |
    c := Smalltalk at: className asSymbol ifAbsent: [nil].
    ^(c isKindOf: Behavior) and: [c classHash = key]
  ]
  "changeset du système vivant vers cette version (ChangeList)"
  changesToRestore [
    | env live cl c |
    c := Smalltalk at: className asSymbol ifAbsent: [nil].
    env := ModelEnvironment named: 'version ' , (key copyFrom: 1 to: 8).
    env base: LiveEnvironment default.
    env load: source unit: className.
    live := LiveEnvironment default.
    cl := ChangeList from: live to: env.
    "un modèle partiel ne donne pas les retraits : ceux des méthodes de la classe"
    (c isKindOf: Behavior) ifTrue: [| model |
      model := env classNamed: className.
      #(false true) do: [:side | | lm mm |
        lm := live classNamed: className.
        side ifTrue: [lm := lm classSide. mm := model classSide] ifFalse: [mm := model].
        lm methodSourcesDo: [:sel :src |
          (mm includesSelector: sel) ifFalse: [
            cl changes add: ((Change kind: #removeMethod class: className side: side selector: sel old: src new: nil)
              command: (Changes removeSelectorCommand: sel from: (side ifTrue: [className , ' class'] ifFalse: [className])); yourself)]]]].
    ^cl
  ]
  "ramène la classe vivante à cette version (Deployer, tout ou rien) ; rend le journal du Deployer
   (DeployError si refusé : rien n'a changé)"
  restore [
    | cl |
    self isLive ifTrue: [^#()].
    cl := self changesToRestore.
    ^cl isEmpty ifTrue: [#()] ifFalse: [cl applyToLive]
  ]
]

ClassHistoryStore extend [
  "ramène aClass à la version de clé aKey (de son historique) ; la note ; rend le journal"
  restore: aClass to: aKey [
    | v log |
    v := self versionAt: aKey.
    v isNil ifTrue: [^DeployError new signal: 'unknown version ' , aKey printString].
    v className = aClass instanceClass name asString ifFalse: [^DeployError new signal: 'version of another class: ' , v className].
    "la version d'avant, puis seulement celle obtenue (pas les étapes du Deployer)"
    self record: aClass instanceClass.
    log := ClassHistoryStore muteDuring: [v restore].
    self record: (Smalltalk at: v className asSymbol).
    ^log
  ]
  "revient à la version précédente de la lignée"
  restorePrevious: aClass [
    | p |
    p := self previousOf: aClass.
    p isNil ifTrue: [^DeployError new signal: 'no previous version of ' , aClass instanceClass name].
    ^self restore: aClass to: p key
  ]
  "différence de la version précédente à l'actuelle"
  lastDiffOf: aClass [
    | lin |
    lin := self lineageOf: aClass.
    ^lin size < 2 ifTrue: [nil] ifFalse: [lin last diffFrom: (lin at: lin size - 1)]
  ]
]
