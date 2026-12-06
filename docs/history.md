# Historique des classes et migrations entre formes

Le système garde les formes et le code successifs de vos classes. Il sait aussi relire des données enregistrées sous une ancienne forme, dans la base objet ou sur un lien entre conteneurs, au lieu de les refuser ou de les rapprocher seulement par nom.

Ce guide couvre :
- l'historique : ce qui est noté, où, et comment le lire ;
- les différences entre versions et le retour à une version ;
- les migrations déclarées et leur emploi par la base objet et le registre de données ;
- les outils (Browser, shell).

Code : `st/kernel/89-classhistory.st`, `89-classmigrate.st`, `94-classversions.st`. Historique des choix : [journal/code.md](journal/code.md).

## Empreintes et versions

Chaque classe a deux empreintes (`82-classhash.st`) :
- `shapeHash` : la forme des instances, c'est-à-dire leurs champs, hérités compris, et leur format ;
- `classHash` : la forme et le code, des deux côtés.

Une `ClassVersion` décrit ce qu'était une classe pour un `classHash`. Elle garde le nom, les empreintes, les champs, la définition, le source complet (fileOut), la date et la session. Une version est **adressée par son contenu** : deux VM qui ont la même classe ont la même clé. Les versions sont immuables et peuvent être partagées.

```smalltalk
v := ClassVersion of: Point session: ImageSession current.
v key.          "le classHash"
v fieldNames.   "#('x' 'y')"
v isLive.       "la classe vivante est-elle exactement cette version ?"
```

## Sessions et lignée

L'image n'est qu'un cache du démarrage. Votre état vient du journal des changements (`~/.st_changes`), rejoué à chaque lancement. Il y a donc **une session par lancement** de la VM (`ImageSession current`) :
- son identifiant est tiré au hasard (128 bits) ;
- elle est créée à la première demande, jamais pendant le chargement du noyau ;
- sa parente est la dernière session qui a écrit le même journal des changements.

La **lignée** d'une classe est un journal d'événements par session : « la classe est passée à telle version ». Deux VM lancées en même temps ont deux sessions, donc deux branches qui ne se mélangent pas. Un retour à une version ancienne est un événement de plus, rien n'est effacé.

```smalltalk
h := ClassHistory new.                          "historique en mémoire"
h recordIfChanged: Point session: ImageSession current.
h lineageOf: Point.                             "versions, la plus ancienne d'abord"
h headOf: Point in: ImageSession current.
h previousOf: Point in: ImageSession current.
```

## L'historique de l'utilisateur

Le REPL et le bureau rangent l'historique dans une base objet, `~/.st/history` (`ClassHistoryStore default`). Elle est partagée entre les processus `st` et écrite par un processus propriétaire.

Les crochets des compilations notent les changements de `compile:`, `removeSelector:`, `subclass:` (classe existante) et `instanceVariableNames:` :
- avant le changement, la version d'avant si la classe n'a encore rien dans la lignée ;
- après, la nouvelle version, calculée tout de suite et rangée en arrière-plan.

Ce que les crochets ne voient pas (fichiers chargés, Deployer, code Lisp) est rattrapé à la requête suivante : `lineageOf:`, `headOf:` et `previousOf:` notent d'abord la version actuelle si elle a changé.

```smalltalk
s := ClassHistoryStore default.     "nil si l'historique est coupé"
s lineageOf: Foo.
s versionsOf: Foo.                   "toutes les sessions"
s sessions.
ClassHistoryStore enabled: false.    "couper (crochets sans effet)"
```

## Différences et retour arrière

```smalltalk
v diffFrom: autreVersion.   "ligne à ligne, sur le texte complet"
v diffFromLive.             "ce qu'un retour changerait"
s lastDiffOf: Foo.          "de la version précédente à l'actuelle"
s restore: Foo to: v key.   "revenir à une version"
s restorePrevious: Foo.
```

Le retour passe par le **Deployer**, comme un changeset :
- le changeset va du système vivant à un modèle chargé du source de la version, plus le retrait des méthodes que la version n'a pas, des deux côtés ;
- tout est vérifié avant d'être appliqué, et tout est défait si une étape échoue (`DeployError`, rien n'a changé) ;
- les instances sont migrées, leurs champs gardés par nom ;
- une classe dont le runtime Lisp connaît la forme ne change pas de forme.

Le retour compte pour un seul événement dans la lignée : les crochets sont muets pendant qu'il s'applique (`ClassHistoryStore muteDuring:`).

## Migrations déclarées

Une classe déclare comment passer d'une ancienne forme de ses instances à la suivante :

```smalltalk
Personne class >> shapeMigrations [
  ^{ShapeMigration from: #('nom' 'age') to: #('name' 'age')
      do: [:old :new | new at: 'name' put: (old at: 'nom')].
    ShapeMigration from: #('name' 'age') to: #('name' 'naissance')
      do: [:old :new | new at: 'naissance' put: 2026 - (old at: 'age')]}
]
```

- Une forme est désignée par la liste de **tous** les champs, hérités compris, dans l'ordre. La forme de départ peut aussi l'être par son empreinte, une chaîne de 32 chiffres hexadécimaux, celle qu'un sérialiseur a notée.
- Avant le bloc, les champs de même nom sont recopiés. Le bloc reçoit l'ancien et le nouvel enregistrement (`ShapeRecord` : `at:`, `at:ifAbsent:`, `at:put:`, `includes:`, `fieldNames`). Un champ inconnu dans `at:put:` est une erreur.
- `ShapeMigrator for: Personne` cherche le chemin le plus court vers la forme actuelle, en largeur, sans consulter l'historique. `migrate: valeurs names: noms hash: empreinteOuNil` rend les valeurs dans l'ordre des champs actuels, ou `nil` s'il n'y a pas de chemin.
- Une erreur dans un bloc devient une `MigrationError` (classe, étape, message).

Les migrations sont dans le code de l'image qui **lit**. Deux images peuvent donc lire les mêmes données, chacune avec les siennes.

### Base objet

Au chargement d'un objet de forme dépassée, la base applique le chemin de migrations, puis `dbMigrateFrom:` s'il est défini (`dbMigrateLoaded:migrators:`, `89-db.st`) :
- sans chemin, le rapprochement par nom reste ;
- l'objet migré n'est **pas réécrit** tant qu'on ne le modifie pas, car une base peut être partagée par deux images qui n'ont pas la même forme ;
- `db upgrade` réécrit tout ;
- une erreur de migration est une `DbError`.

### Registre de données, vats, conteneurs

Le graphe envoyé décrit les champs déclarés de chaque classe : c'est son cinquième élément, une fois par classe et par canal. Quand la déclaration du consommateur diffère de celle du producteur, le décodeur migre au lieu de refuser, s'il y a un chemin non vide de la liste du producteur à celle du consommateur :
1. les valeurs sont décodées sans type ;
2. elles sont migrées ;
3. elles sont vérifiées par les types du consommateur (`DataType>>checkValue:with:`).

Sans chemin, le refus « shape mismatch » reste. Il reste aussi quand les champs sont les mêmes mais que les types diffèrent : un changement de type ne passe pas en silence. Les octets reçus restent non fiables : les descriptions sont bornées, et toute erreur est une `DataError`.

## Outils

**Browser**, volet **Versions** (Alt-V, ou menu Affichage) :
- la lignée de la classe choisie, la plus récente d'abord ;
- `▸` marque la classe vivante ; `F` ou `C` marque une forme ou un code changés depuis la version d'avant ;
- en dessous, les migrations que la classe déclare ;
- Entrée ou « Différence avec la classe » montre ce qu'un retour changerait ;
- « Revenir à cette version… » demande confirmation, puis passe par le Deployer.

**Shell** :

```
history class: Foo                 lignée (> = la classe vivante, S/C = forme/code changés)
history diff: Foo                  de la version précédente à l'actuelle
history diff: Foo to: '1a2b'       de la classe vivante à une version (préfixe de clé)
history restore: Foo to: '1a2b'    revenir à une version
history previous: Foo              revenir à la version précédente
history migrations: Foo            migrations déclarées
history sessions                   lancements qui ont noté des versions
```

Un préfixe de clé a au moins 4 caractères et ne doit désigner qu'une version.

Tutoriel du système : page « Class history and shape migrations » (`#classHistory`).
