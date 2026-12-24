# Migration des images préservées

Une **image préservée** (`.stimage`) contient le graphe des objets Smalltalk d'un système : classes,
méthodes, données, processus suspendus. Elle ne contient rien du runtime Lisp, qui est reconstruit à
l'import. C'est autre chose que l'image cache du binaire `st` (`$ST_IMAGE_DIR`, jetable).

Tous les outils sont écrits en Smalltalk (`st/kernel/88-image*.st`) et travaillent sur les octets de
l'image sans la démarrer. Le journal technique est dans [journal/migration-image.md](journal/migration-image.md).
Construire une image d'une recette (paquets choisis), la vérifier ou la dériver d'une autre :
[bootstrap.md](bootstrap.md).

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
  primitives sont renumérotés par leur nom. Une primitive retirée (ligne `retired` du contrat
  d'arrivée) est remise à 0 : la méthode exécute son code de repli. On ne retire donc une primitive
  que si son repli donne aux images d'avant le même résultat (sinon elle reste dans le runtime, sans
  méthode du noyau qui l'appelle). Une primitive disparue sans être déclarée retirée fait refuser
  l'image. Les tables de hachage sont rangées à nouveau si la fonction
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

## Snapshots

Un **magasin** de snapshots garde des images préservées immuables, rangées en arbre, avec des
méta-informations lisibles sans démarrer l'image (`st/kernel/88-imagezsnapshot.st`). Il se choisit par
`--store DIR`, sinon `$ST_IMAGE_STORE`, sinon `~/.st/images`.

```
st image list                               arbre (sans lire aucune image)
st image info SNAP                          filiation, étiquettes, méta-informations
st app.st image snapshot -m "texte"         le système, après les fichiers
st image snapshot fichier.stimage [--parent SNAP] [--name N]
st image open SNAP [--eval TEXTE]           importe le snapshot
st image diff A B                           classes et méta-informations qui diffèrent
st image tag SNAP NOM
st image migrate SNAP [--changelog F]       enfant migré par la chaîne complète
st image export SNAP -o f.stexport          fichier autonome (manifeste compris)
st image import f.stexport                  le même snapshot (même ID)
st image delete SNAP                        une feuille seulement, avec ses étiquettes
st image prune                              pages que plus rien ne désigne
```

Un **SNAP** se désigne par une étiquette, par son ID (ou un début d'ID d'au moins 4 chiffres), ou par
son nom ; la référence doit être sans ambiguïté. Un argument qui nomme un fichier existant est une
image : `info` et `migrate` servent ainsi aux deux.

- **Filiation**. Le système en cours retient le snapshot dont il vient : celui qu'on a ouvert, ou le
  dernier qu'on a pris. Le snapshot suivant en est un enfant. Revenir à un snapshot ne le change
  jamais : le travail qui suit fait une nouvelle branche. `migrate` donne un enfant noté
  `migrated-from`, accompagné du rapport de la chaîne.
- **Méta-informations** :
  - les champs de l'en-tête de l'image (format, contrat, programme, VM, noyau, plateforme) ;
  - la taille de la section des objets (`heap-bytes`) ;
  - le nombre de classes, de processus et de migrations ;
  - la date, la session (`ImageSession`), le nom, la description ;
  - la somme de l'image ;
  - une empreinte par classe (nom, superclasse, variables, sources des méthodes), qui sert à `diff`.
- **Stockage adressé par contenu**. L'image est coupée aux limites de ses sections, puis en pages de
  4 Kio rangées une fois sous leur SHA-256. Un snapshot est un manifeste texte dont l'ID est le début
  de son propre SHA-256.
  - Le système est écrit en plaçant chaque objet à l'adresse qu'il avait dans le snapshot parent
    (même oid, même taille) ; les nouveaux vont à la fin, et la place d'un objet disparu devient un
    ByteArray que rien ne désigne. Deux snapshots proches partagent donc presque toutes leurs pages :
    94,7 % mesurés sur le système entier après un petit changement.
  - Une migration garde ses objets en place : 3 pages neuves sur 4 549.
- **Conservation**. Aucun snapshot n'est jamais retiré automatiquement. `delete` n'accepte qu'une
  feuille et emporte ses étiquettes ; `prune` retire les pages orphelines.
- **Intégrité**. Chaque page est vérifiée par son hash à la lecture, et une image rendue par le magasin
  doit retrouver sa somme. Un magasin abîmé fait donc échouer la sortie, sans jamais rendre une image
  fausse.

## En CI

- Le job `image-corpus` lance `tests/image-corpus/run.sh REF` pour la révision testée, pour la base
  (master) et pour la dernière version publiée. Le `st` de REF charge `tests/image-corpus/make.st` et
  écrit l'image : une application, ses tests, un processus suspendu. Le `st` de la révision la vérifie,
  la démarre telle quelle, la migre, puis démarre l'image migrée et y fait passer `check.st`.
- La cible de fuzz `migrate` (`docs/fuzz.md`) prend une image forgée et la fait passer par le
  vérificateur, la traduction, l'écriture et la recompilation.
- La cible `snapshot` lit des manifestes et des index de pages forgés.
