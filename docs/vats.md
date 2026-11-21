# Vats : objets qui se parlent entre conteneurs

Un **vat** (le mot vient du langage E) est un ensemble d'objets servi par une file de messages et
un seul processus, qui les traite **un par un, jusqu'au bout** : un *tour*. Ici, chaque VM a son
vat (`Vat local`) ; un conteneur (`VmWorld`) est une VM à part, donc un vat à part. Les vats ne
partagent aucun objet : ils échangent des messages copiés et des **références lointaines**.

Ce guide suit le plan des vats (étapes 0 à 10) ; les détails d'implémentation sont dans
`AGENTS.md` (sections « Vats »).

## Promesses et envois différés (dans une VM)

```smalltalk
p := obj eventual foo: x.        "rend tout de suite une Promise ; foo: x est fait dans un tour"
p then: [:v | …] catch: [:e | …] "rappels, chacun dans un nouveau tour"
p bar                            "un message à une promesse attend sa résolution, puis va à la valeur"
(Promise all: {p. q}) then: [:vs | …]
r := PromiseResolver new.        "une promesse à résoudre soi-même : r promise, r resolve: v, r break: e"
```

Une `Promise` n'a pas de superclasse : elle ne comprend que son protocole (`then:`, `catch:`,
`wait`, `isPending`, `value`, `reason`, `printString`…) et quelques prédicats (`isNil`, `isNumber`,
`isKindOf:`…) ; tout autre message lui est envoyé « pour plus tard ». Pour savoir si un objet est
une promesse sans lui envoyer de message : `Promise isPromise: x`.

**E strict** : `p wait` (la valeur, ou `BrokenPromise`) est interdit **pendant un tour**
(`VatError`) : un tour ne bloque jamais. Il est permis ailleurs : REPL, tests, autres processus.

Les rappels d'une promesse déjà résolue passent quand même par un nouveau tour. Les messages
envoyés par une même référence arrivent dans l'ordre d'envoi.

## Parler à un conteneur

```smalltalk
w := VmWorld new.                "tâche du groupe de fils (file déterministe sous horloge virtuelle)"
r := w root.                     "référence lointaine vers l'objet d'amorce de l'enfant"
(r evaluate: '3 + 4') wait.      "→ 7"
c := (r evaluate: 'OrderedCollection new') wait.   "une FarRef : l'objet reste dans l'enfant"
c add: 5.                        "envoi lointain : rend une promesse"
(r evaluate: '[:x | x foo]' with: obj).            "obj passe par référence : l'enfant reçoit une FarRef"
```

- **Copie ou référence** : nil, booléens, petits entiers, caractères, symboles, chaînes, ByteArray
  et tableaux sont copiés ; les objets d'une classe déclarée dans le registre de copie
  (`Vat local copyRegistry: aDataRegistry`) aussi ; tout le reste passe **par référence** et devient
  chez l'autre une `FarRef` (une seule par objet). Une `FarRef` qui revient chez son exportateur
  redevient l'objet lui-même.
- **Erreurs** : une erreur lointaine rompt la promesse avec une `RemoteError` (`remoteClass`,
  `messageText`, `remoteFrames` : la pile de l'autre côté en texte).
- **Autorité** : l'enfant n'obtient rien de l'hôte sans qu'on le lui donne : `w offer: obj` (puis
  `Vat parent` dans l'enfant). Un numéro de référence forgé ne désigne rien.
- **Pipelining** : un message envoyé à une réponse pas encore arrivée part vers elle sans attendre :
  `((r evaluate: 'OrderedCollection new') add: 3; yourself) size` ne coûte qu'un aller-retour.
- **Lien mort** (conteneur tué, fini) : les promesses en attente sont rompues avec `VatGone` ;
  `aFarRef whenBroken: [:ref | …]`.

## Mémoire

- `aFarRef release` : l'autre vat pourra oublier l'objet (les envois en vol sont comptés).
- Sans `release` : une `FarRef` que plus personne ne tient est collectée, et sa finalisation rend
  la référence toute seule (références faibles : `WeakRef`, `WeakRegistry`).
- Limite : un cycle d'objets qui traverse deux vats n'est jamais collecté.

## Membranes et capacités

```smalltalk
m := Membrane on: capacité allowing: #(#read: #names).
w sealed: true.
w offer: m proxy.                "l'enfant scellé ne peut que lire ces fichiers"
m revoke.                        "plus rien ne passe"
```

Une membrane enveloppe tout ce qui la traverse, dans les deux sens (résultats, arguments, blocs) ;
`revoke` coupe tous ses mandataires d'un coup ; `allowing:` restreint les messages. Une erreur de
l'autre côté ressort en `MembraneError` (son texte seulement). Exemple de capacité :
`DirectoryCapability on: 'rép'` (`read: nom`, `names`).

## Frères

```smalltalk
w1 introduce: (w2 root evaluate: 'Smalltalk at: #Coll put: OrderedCollection new') wait as: #coll.
(w1 root evaluate: '(Vat named: #coll) add: 5')    "w1 parle à un objet de w2"
```

Les messages passent d'abord par le parent (relais). Le parent relie aussi les deux frères
(`VM_LINK`) et leur fait échanger un « cadeau » : la référence prend alors une **route directe**,
sans que le code le voie (même identité ; ordre des messages gardé ; repli par le relais :
`VatConnection handoffs: false`).

## Pièges

- **Ne rien envoyer à une `FarRef` ou une `Promise` qu'on croit locale** : `ref -> x`, `ref printOn:`
  hors de son protocole, `ref ifTrue:` partent vers l'objet lointain (et `ifTrue:` sur une promesse
  est une erreur fatale du runtime). Dans le code qui manipule des références, tester par
  `FarRef isFarRef:` / `Promise isPromise:`.
- **Calculer avec des promesses** : les résultats d'envois lointains sont des promesses ; `0 + p`
  est une erreur (« argument is not a number »). Écrire `p then: [:v | 0 + v]`, ou
  `(Promise all: ps) then: [:vs | …]`.
- **`World`** (la façade des anciens mondes, utilisée par l'outil des conteneurs) laisse l'enfant
  **en pause** entre deux demandes : ses vats ne tournent pas entre-temps. Utiliser `VmWorld`.
- **Tests** : le processus des tours et le processus principal ont la même priorité ; un test qui
  vérifie l'ordre exact coupe les tranches (`Processor timeSlice: 0`), et `Vat local waitIdle`
  attend que les tours soient faits.

## Outils

- L'inspecteur montre les champs d'une promesse (état, valeur, question lointaine), d'une
  `FarRef` (canal, numéro, route, libérée, rompue) ou d'un mandataire de membrane, sans rien leur
  transmettre.
- L'outil des conteneurs indique ce que porte le lien (exportés, importés, questions en attente,
  réponses gardées, relayés, erreur) et, pour un conteneur mort, ce qu'il a écrit avant de mourir
  (`VmWorld>>deathDetail`).
