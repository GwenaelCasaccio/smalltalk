# Migration des images préservées

Une **image préservée** (`.stimage`) contient le graphe des objets Smalltalk d'un système : classes,
méthodes, données, processus suspendus. Elle ne contient rien du runtime Lisp, qui est reconstruit à
l'import. C'est autre chose que l'image cache du binaire `st` (`$ST_IMAGE_DIR`, jetable).

Tous les outils sont écrits en Smalltalk (`st/kernel/88-image*.st`) et travaillent sur les octets de
l'image sans la démarrer. Le journal technique est dans [journal/migration-image.md](journal/migration-image.md).

## Commande

```
st [FICHIERS.st] image COMMANDE …
```

Les fichiers sont chargés d'abord, puis la commande. Tous les arguments qui suivent `image` sont ceux
de la commande.

| Commande | Effet |
|---|---|
| `info IMAGE` | en-tête, contrat, nombre d'objets et classes, processus, journal |
| `verify IMAGE` | vérification complète (`ImageVerifier`), problèmes un par ligne ; code 1 s'il y en a |
| `migrate IMAGE -o SORTIE [--changelog F]` | chaîne complète, puis les étapes du changelog ; rapport ; jamais à la place d'un fichier existant |
| `start IMAGE [--eval TEXTE]` | importe l'image (le monde courant est remplacé) et évalue le texte |
| `save SORTIE` | écrit le système, après les FICHIERS |

Exemples :

```
st app.st image save app.stimage
st image migrate app.stimage -o app2.stimage --changelog app.changelog
st image start app2.stimage --eval 'MyAppTest run printNl'
```

Le rapport de `migrate` dit :
- d'où vient l'image (contrat, version du schéma) ;
- le code traduit, les tables de hachage rangées à nouveau ;
- les étapes appliquées et les objets touchés (`objects n moved m`) ;
- les avertissements : activations restées sur une ancienne version d'une méthode, actions différées au premier démarrage.

Le code de sortie vaut 0 quand tout s'est bien passé, 1 sinon. Depuis le Smalltalk :
- `ImageCommand capture: #('verify' 'x.stimage')` rend `#(code lignes)` ;
- `ImageCommand exit: n` donne le code de sortie, par exemple dans le texte de `start --eval`.

## Compatibilité

Le **contrat** runtime ↔ image (`st/contract/N.txt`) décrit la disposition des objets, les opcodes,
les primitives, le codage des méthodes rapides et la fonction de hachage des chaînes. Chaque image en
porte le texte dans son en-tête.

- Contrat **N** (celui du runtime) : importée telle quelle.
- Contrat **N-1** : migrée à la volée à l'import, vers `IMAGE.contractN` à côté. Les bytecodes et les
  primitives sont renumérotés par leur nom. Les tables de hachage sont rangées à nouveau si la fonction
  a changé.
- **Plus ancienne** : refusée à l'import. `st image migrate` la fait passer par la chaîne complète.

La chaîne sait traduire ce qui se décrit par des noms. Si la disposition des objets change entre deux
contrats, il faut un changelog du noyau pour cette version
(`ImageMigrationChain class >> kernelChangelogFor:`) ; sans lui, l'image est refusée.

## Changelog

Un changelog est une suite d'étapes, à la Liquibase. Chacune fait passer l'image d'une version du
schéma à la suivante ; la version courante est la clé `schema` de l'en-tête. Toutes les préconditions
d'une étape sont vérifiées avant sa première opération. L'empreinte de chaque étape est notée au
journal, et chaque image écrite est vérifiée.

```
step 0 1 renommage
require class Shape ivars w h
rename class Shape Rect
add ivar Rect depth
add method Rect 'volume ^w * h * (depth ifNil: [1])'
step 1 2 tables
rehash collections
defer instances Rect recomputeCaches caches
```

Instructions :
- **Structure** : `rename class`, `add ivar C n [at k]`, `remove ivar`, `rename ivar`, `migrate class C`
  (migrations déclarées `shapeMigrations` de la classe de l'hôte), `replace literal`, `move method`,
  `remove method`, `set root`.
- **Code** :
  - `add method C 'source'` : compilée par le compilateur de l'hôte contre les noms de l'image ;
  - `recompile method C>>m`, `recompile class C` ;
  - `translate code` : bytecodes ramenés au contrat du runtime.
- **Sémantique** :
  - `rehash collections` ;
  - `simulate instances C sel`, `simulate class C sel` : code de l'image exécuté par le simulateur ;
  - `defer instances C sel nom`, `defer class C sel nom` : action différée au premier démarrage.

## Quel mécanisme pour quelle migration

| Changement | Mécanisme |
|---|---|
| Forme d'une classe, noms, littéraux, méthodes | opérations structurelles de l'éditeur (`ImageEditor`) |
| Opcodes, primitives, codage des méthodes | traduction par les noms (`translate code`) |
| Code produit par le compilateur | recompilation depuis les sources (`recompile …`) |
| Processus suspendus dans une méthode remplacée | alignement de l'ancien et du nouveau code (table des pc, table des emplacements) ; sinon l'ancienne version reste jusqu'à leur fin |
| Tables de hachage du noyau (`Dictionary`, `Set`…) | réimplémentation dans l'outil (`rehash collections`) |
| Hachage propre d'une clé, cache calculé par une méthode, sans effet hors des objets | simulation du code de l'image (`simulate …`) |
| Ce qui demande le runtime entier (fichiers, réseau, processus) | action différée (`defer …`), faite au premier démarrage avec son suivi (`ImageDeferred report`) |

Une action différée doit pouvoir être refaite : celle qui a été interrompue (`#running`) ou qui a
échoué (`#failed`) est refaite au démarrage suivant.

## En CI

- Le job `image-corpus` lance `tests/image-corpus/run.sh REF` pour la révision testée, pour la base
  (master) et pour la dernière version publiée. Le `st` de REF charge `tests/image-corpus/make.st` et
  écrit l'image : une application, ses tests, un processus suspendu. Le `st` de la révision la vérifie,
  la démarre telle quelle, la migre, puis démarre l'image migrée et y fait passer `check.st`.
- La cible de fuzz `migrate` (`docs/fuzz.md`) prend une image forgée et la fait passer par le
  vérificateur, la traduction, l'écriture et la recompilation.
