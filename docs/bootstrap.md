# Bootstrap : paquets, recettes et constructeur d'images

Le système démarre d'un noyau de sources (`st/kernel/*.st`) chargé sur le runtime. Ce guide dit comment
choisir ce qui entre dans une image, construire cette image dans une VM à part, la vérifier, la
dériver d'une autre, et s'assurer qu'elle est reproductible. Le journal technique est
[journal/bootstrap.md](journal/bootstrap.md) ; le format des images préservées et leurs migrations sont
dans [migration-image.md](migration-image.md).

## Genèse

Le runtime crée d'abord les classes qu'il lit à place fixe (`Object`, `Class`, `CompiledMethod`,
`Context`, `Process`…). Leur liste et leurs formes sont décrites par le **contrat runtime ↔ image**
(`st/contract/N.txt`, lignes `class`), la seule source : le `Deployer` refuse de changer la forme de
ces classes (`ImageContract current runtimeClassNames`). `tests/sunit/contractgenesis.st` vérifie
que la genèse ne crée que des classes du contrat et que les formes du contrat sont celles des classes
vivantes. Le noyau est ensuite chargé unité par unité (un fichier = une unité, qui déclare ses noms
libres : `"requires: …"`).

## Paquets

`st/packages.st` range les unités du noyau en **paquets** :

```
#('Système' 'fichiers, plateforme, images, programmes, FFI, RPC'
  #('Compilateur' 'Noyau')            "paquets requis au chargement"
  #('85-files' '86-files2' …))        "unités"
```

Le manifeste est lu sans rien exécuter (`KernelPackages current`) ; `closureOf:` donne un paquet et
ses requis, `packageOf:` le paquet d'une unité. Les requis suffisent au chargement : l'ordre des
unités d'un ensemble de paquets fermé est celui des fichiers (vérifié par `kernelpackages.st`). Un
nouveau fichier du noyau doit être ajouté au manifeste.

## Recettes

Une **recette** est un tableau littéral lu sans exécution (`ImageRecipe fromString:`) :

```
#(#name 'serveur' #version '1' #description 'nœuds, base objet, vats et réseau, sans IHM'
  #packages #('Distribution' 'Base objet' 'Vats' 'Réseau' 'Shell')
  #files #('app.st')                     "fichiers chargés après le noyau (relatifs à la recette)"
  #heap 67108864 #heapMax 1073741824
  #jitThreshold 1000 #optThreshold 10000
  #steps #(#worldTemplate)               "recompileKernel, worldTemplate, warmUp"
  #entry #service                        "repl, desktop, script, service"
  #extensions #(#(#Interval 'label')))   "variables ajoutées à des classes"
```

Recettes livrées (`st/recipes/`) :

| recette | contenu | image |
|---|---|---|
| `bureau` | tout le noyau (`#(#all)`), modèle des conteneurs, caches de l'écran natif | l'image par défaut du binaire, ≈ 25 Mo |
| `serveur` | nœuds, base objet, vats, réseau, shell ; pas d'IHM | ≈ 10 Mo |
| `minimale` | noyau et compilateur Smalltalk | ≈ 7 Mo |

`st --recipe NOM|FICHIER [fichiers.st]` démarre le binaire sur le noyau réduit de la recette (image
cache à part, réglages et point d'entrée de la recette). L'en-tête d'une image préservée porte sa
recette (`recipe`), relue par `st image info` et par la dérivation.

**Extensions.** Une recette peut ajouter des variables en fin de forme à des classes existantes, dans
les limites du runtime, vérifiées avant toute construction :
- refus pour une classe du contrat ou au-dessus d'une classe du contrat (forme fixée par le runtime) ;
- refus pour une classe qui a des sous-classes ;
- refus pour un format d'octets ou de mots ;
- refus pour une variable déjà là ;
- refus pour une classe absente des unités de la recette.

Les extensions ne se font que par le constructeur (`st image build`), pas par `st --recipe`.

## Vérifier, construire, dériver

```
st image recipes                              recettes livrées
st image check RECETTE                        vérification sans rien construire (code 1 si erreur)
st image build RECETTE -o SORTIE.stimage      construction dans une VM enfant
st image build RECETTE --snapshot [-m TEXTE]  … rangée dans le magasin de snapshots
st image derive SOURCE [--add P] [--remove P] [--shake] [--force] [--changelog F] (-o S | --snapshot)
```

`RECETTE` est une recette livrée (`bureau`, `serveur`, `minimale`) ou un fichier (`.st`, ou chemin
avec `/`).

- **Vérification** (`RecipeCheck`, 2 à 10 s), sur les unités que le constructeur chargerait :
  - erreurs : paquet inconnu, fichier absent, illisible ou qui nomme une classe que la recette n'a
    pas, erreur de compilation, extension refusée ;
  - avertissements : noms que des méthodes demandent et que la recette n'a pas (liaisons à nil dans
    l'image), noms cherchés par le runtime absents ;
  - notes : paquets redondants, paquet ajouté pour écrire l'image, estimations de taille et de temps.
- **Construction** (`RecipeBuilder`) dans une VM enfant neuve, avec les seules unités de la recette :
  genèse, recette notée, extensions, étapes, fichiers, écriture de l'image dans l'enfant, vérification
  dans l'hôte (`ImageVerifier`). Le rapport donne chaque étape avec son temps et le tas de l'enfant ;
  la première erreur arrête la construction, l'hôte continue. Le paquet Système (écriture des images)
  est ajouté s'il manque, ainsi que Conteneurs pour `recompileKernel`. `--heap OCTETS` règle le tas de
  l'enfant (au moins 256 Mo par défaut, borné par le `heapMax` de la recette).
- **Dérivation** (`RecipeDerivation`) : la recette d'une image (en-tête), d'un snapshot
  (méta-informations) ou d'un fichier, avec des paquets ajoutés ou retirés, construite de même. Un
  retrait est refusé, avec la liste, tant qu'un paquet gardé le requiert au chargement ou qu'une unité
  gardée nomme une de ses classes. Avec `--force`, ces références sont seulement signalées : ce sont
  des liaisons à nil. `--shake` retire les paquets d'outils du bureau d'une image dont le point
  d'entrée n'est pas le bureau. `--changelog` applique un changelog au résultat. Le snapshot obtenu
  est enfant du parent, noté `derived-from`. L'image dérivée est refaite depuis les sources : l'état de
  l'image parente ne passe pas.

Une image construite démarre par `st image start IMAGE --eval '… true'` ou `st image open SNAPSHOT`.
Elle démarre aussi dans un binaire au noyau complet : les classes absentes de l'image sont admises par
le contrat (`ImageContract>>accepts:`).

## Au bureau et au shell

L'application **Constructeur d'images** (catégorie Système) liste les recettes livrées, ou une recette
faite de paquets choisis (`p`). Elle montre la recette, ses unités et le graphe de ses paquets ;
`v` vérifie, `b` construit dans une VM enfant et range l'image dans le magasin de snapshots, `o`
ouvre le snapshot produit (recette, méta-informations, vérification de l'image, classes). Démarrer
une image remplace tout le système : c'est `st image open`, pas un bouton du bureau.

Au shell : `:recipes`, `:check RECETTE`, `:build RECETTE …`, `:derive SOURCE …`, avec les arguments de
`st image`.

## Reproductibilité

Même recette et mêmes sources donnent une image identique à l'octet. Les compteurs d'une exécution
(octets alloués, travail du GC des processus) sont écrits à 0. Le compilateur Smalltalk
(`recompileKernel`) donne les mêmes classes et méthodes que le compilateur de l'amorce (`st image diff` :
méta-informations seulement). Le job CI `recettes` (`tests/recipes/reproducible.sh [recette…]`)
construit `minimale`, `serveur` et `bureau` deux fois, compare les octets, démarre chaque image,
compare les deux compilateurs, et note temps, tailles et empreintes. Le lecteur du manifeste et celui
des recettes sont fuzzés (cibles `packages` et `recipe`, [fuzz.md](fuzz.md)).
