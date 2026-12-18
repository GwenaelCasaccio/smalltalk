# Le bureau et ses outils

Le bureau est un environnement plein écran dans le terminal, écrit entièrement en Smalltalk (`st/kernel/9*.st`). On s'en sert au clavier et à la souris. Ce guide présente chaque outil : à quoi il sert, comment l'ouvrir et l'utiliser, et ses limites.

Sommaire :

- [Démarrer et se déplacer](#démarrer-et-se-déplacer)
- [Assistant et langue de l'interface](#assistant-et-langue-de-linterface)
- [Workspace](#workspace)
- [Historique des évaluations](#historique-des-évaluations)
- [Inspecteur](#inspecteur)
- [Débogueur Smalltalk](#débogueur-smalltalk)
- [Navigateur de classes](#navigateur-de-classes)
- [Transcript](#transcript)
- [Shell](#shell)
- [Éditeur de texte](#éditeur-de-texte)
- [Plans et agenda](#plans-et-agenda)
- [Discussion](#discussion)
- [Objets (base)](#objets-base)
- [Lisp (runtime)](#lisp-runtime)
- [Mise au point Lisp](#mise-au-point-lisp)
- [Conteneurs](#conteneurs)
- [Galerie des composants](#galerie-des-composants)
- [Limites générales](#limites-générales)

## Démarrer et se déplacer

```sh
st -i --gui        # bureau directement
st -i              # REPL, puis :gui
```

Il faut un terminal d'au moins 80 colonnes environ. Avec le protocole clavier kitty (kitty, WezTerm, Ghostty, iTerm2), toutes les combinaisons de touches sont reconnues ; sur un autre terminal, lancer avec `--no-kitty`. Sur macOS, Option doit être réglée en « Meta » pour que les raccourcis Alt fonctionnent.

**Complétion par type** : dans le source d'une méthode et dans le Workspace, **Tab** après un début de nom complète. Après un receveur, Tab propose les messages compris par son type ; un mot-clé est complété jusqu'à son `:`. En début d'instruction ou en argument, il propose les noms visibles : variables, pseudo-variables, et classes si le nom commence par une majuscule. S'il y a plusieurs candidats, le préfixe commun est inséré et une bulle les liste. Pour un receveur `any`, rien n'est proposé. Sans nom commencé, Tab indente comme avant.

**Types sous le curseur** : dans le source d'une méthode (navigateur, liste de méthodes) et dans le Workspace, **Alt-T** ouvre une bulle. Elle donne le type de ce qui est sous le curseur et son origine (« t : Integer — inféré : fixé par la première affectation (ligne 3) »), puis les problèmes de types de la ligne. Une autre touche la referme. À la souris, il suffit de **poser le pointeur** sur un nom : la bulle apparaît après 300 ms (`Desktop hoverDelay: ms`) et disparaît quand le pointeur quitte la vue, à une touche ou à un clic. Le bureau active pour cela le suivi de tous les mouvements de la souris (mode 1003 du terminal). Un mouvement qui ne change rien ne redessine pas l'écran. Voir [docs/types.md](types.md).

**Applications** : chaque outil est une *application* (une sous-classe d'`Application`, voir [docs/applications.md](applications.md)). L'application de la fenêtre active est au premier plan : son nom est en gras dans la barre du haut, suivi de **ses menus** (Fichier, Édition…, construits depuis ses commandes, avec leurs raccourcis). **F9** ouvre le premier menu, ← et → passent au menu voisin ; un clic sur un nom de menu l'ouvre. Quand la barre est trop étroite, les derniers menus sont remplacés par « … ». Le **pied de page** rappelle quelques raccourcis de l'application active. Le clic droit dans une fenêtre ouvre les mêmes commandes (menu contextuel).

**Lanceur** (Alt-L, ou « Lanceur… » du menu ≡) : les applications inscrites, filtrées par la saisie (nom, catégorie, description), avec ● pour celles qui tournent ; Entrée lance (ou ramène une application à instance unique) puis ferme le lanceur, Ctrl-Suppr quitte l'instance choisie, Échap ferme le lanceur. **Palette de commandes** (Alt-X) : toutes les commandes de l'application active, de la fenêtre et du bureau, filtrées par mots ; Entrée exécute.

**Raccourcis** : touches simples (`Ctrl-S`) ou séquences à la Emacs (`Ctrl-X Ctrl-S` : après Ctrl-X, la barre d'état affiche « Ctrl-X - » ; Échap annule). Ils se changent dans `~/.st/keys.st`, évalué au lancement du bureau ; par exemple :

```smalltalk
(Keymap shared: #TextEditor) bind: 'Ctrl-X Ctrl-S' to: #save.
(Keymap shared: #desktop) bind: 'Ctrl-Alt-L' to: #launcher.
```

Le nom d'une keymap est celui de la classe de l'application (`#TextEditor`, `#Workspace`, `#Browser`…) ; `#desktop` pour le bureau. F1 liste les commandes de l'application active et du bureau avec leurs raccourcis.

**Dialogues** : une question ou un formulaire d'une application s'ouvre *dans sa fenêtre* et ne bloque qu'elle ; les autres fenêtres, F8, les menus et le lanceur restent utilisables. Tab passe d'un champ à l'autre, Entrée valide, Échap annule.

**Menu principal** (≡) : F10 ou Alt-M, ou le ≡ de la barre du haut : Lanceur, **Applications ▸**, Fenêtres ▸, pavage, zoom, fermer, Commandes, Aide, Quitter. Dans « Applications », une entrée se choisit aussi par son initiale :

| Initiale | Outil |
|---|---|
| W | Workspace |
| N | Navigateur de classes |
| T | Transcript |
| S | Shell |
| H | Historique des évaluations |
| E | Editeur de texte |
| P / A | Plans / Agenda |
| D | Discussion |
| O | Objets (base) |
| K | Optimiseur |
| L | Lisp (runtime) |
| M | Mise au point Lisp |
| C | Conteneurs |
| G | Galerie des composants (exemples de tous les composants) |
| B | Assistant (tutoriels anglais) |

**Fenêtres** :

| Touche | Action |
|---|---|
| F1 | aide : commandes de l'application active et du bureau |
| Maj-F1 | tutoriel contextuel dans l'Assistant |
| F9 | menus de l'application active |
| Alt-L / Alt-X | lanceur / palette de commandes |
| F2 | fenêtres flottantes ou en pavage |
| F3 | agrandir / rétablir la fenêtre active |
| F4 | fermer la fenêtre |
| F8, Maj-F8 | fenêtre suivante / précédente |
| Tab, Maj-Tab, F6 | vue suivante dans la fenêtre (sauf dans un texte, où Tab insère) |
| Alt-flèches | fenêtre voisine |
| Alt-Maj-flèches | déplacer (en pavage : échanger avec la voisine) |
| Alt-Ctrl-flèches | redimensionner |
| Alt-R | tourner la découpe (pavage) |
| clic droit | menu de la fenêtre (toutes les commandes de l'outil) |
| Ctrl-Q | quitter (confirmation si un document est modifié) |

À la souris : un clic active une fenêtre ; on la déplace en tirant son titre, on la redimensionne par le coin en bas à droite, et le `×` la ferme. En pavage, on déplace la frontière entre deux fenêtres en la tirant.

**Ce qu'il faut savoir** :

- Le bureau tourne dans un processus Smalltalk à lui. Les calculs lancés depuis un outil (do it, commandes du shell, évaluations) tournent dans un processus à part : l'interface reste libre, et **Ctrl-C interrompt le calcul en cours** de l'outil actif. Hors calcul, Ctrl-C est une touche ordinaire (copier).
- Une erreur dans un outil s'affiche dans la barre d'état ; le bureau continue.

### Presse-papiers

Copier et couper (Ctrl-C, Ctrl-X, entrées « Copier » des menus) vont au presse-papiers de la session graphique, et Ctrl-V colle ce qu'une autre application y a mis. Le programme est choisi d'après la session :

| Session | Programmes |
|---|---|
| Wayland (`WAYLAND_DISPLAY`) | `wl-copy` / `wl-paste` (paquet wl-clipboard) |
| X11 (`DISPLAY`) | `xclip`, sinon `xsel` |
| macOS | `pbcopy` / `pbpaste` |
| SSH (`SSH_TTY`, `SSH_CONNECTION`) | séquence OSC 52 vers le terminal local (copie seulement ; pour coller, Ctrl-Maj-V du terminal) |

Partout dans le bureau :

- **Menu Édition** de chaque application (barre du haut, F9, palette Alt-X) : Couper (Ctrl-X), Copier (Ctrl-C), Coller (Ctrl-V), Tout sélectionner (Alt-A), après Annuler / Rétablir quand l'application en a ; ils agissent sur la vue qui a le focus dans la fenêtre active, et sont grisés quand il n'y a rien à copier ou à coller.
- **Clic droit** : la vue cliquée prend le focus ; dans un texte (éditeur, Workspace, Browser, champs de saisie…), le menu commence par Couper, Copier, Coller, Tout sélectionner ; dans une liste, un tableau ou un arbre, « Copier » (après les actions de l'élément) copie l'élément choisi.
- **Ctrl-C dans une liste, un tableau ou un arbre** copie l'élément choisi (libellé ; pour un tableau, la case en mode case, sinon la rangée, cases séparées par des tabulations). Une saisie masquée (mot de passe) ne se copie jamais.

Sans aucun de ces moyens, le presse-papiers reste interne au bureau, comme avant. `ST_CLIPBOARD=none` le force interne, `ST_CLIPBOARD=osc52` force OSC 52 ; en Smalltalk : `SystemClipboard description`, `SystemClipboard backend: #none`, `SystemClipboard redetect` (après avoir installé un programme). Un collage attend le programme au plus une seconde (`SystemClipboard pasteTimeout: ms`) ; un contenu qui n'est pas du texte (une image) est ignoré, et c'est alors le dernier texte copié dans le bureau qui est collé. Le collage par le terminal (Ctrl-Maj-V, clic du milieu) marche toujours.
- Dans la plupart des outils, `?` ou l'entrée « Aide » du menu de la fenêtre affiche les commandes de l'outil.

## Naviguer dans le code depuis un texte

Dans tous les textes du bureau (éditeur de texte, Workspace, navigateur, débogueur, champs de saisie des outils), sur la sélection, ou à défaut sur le mot sous le curseur (avec les deux-points qui le suivent : `at:`) :

| Touche | Action |
|---|---|
| Ctrl-B | ouvre le navigateur sur la classe (`Foo` ; `Foo class` : côté classe) |
| Ctrl-M | implementors du sélecteur (`frobnicate:`, `#at:put:`, `+`, ou une expression sélectionnée : `a at: 1 put: 100` → `at:put:`) |
| Ctrl-N | senders du sélecteur (même règle) |

Pour une expression sélectionnée, le sélecteur est celui du message le plus externe de la première instruction : `a at: (b foo: 1) put: 2` → `at:put:`, `x := d at: 3` → `at:`, `a foo bar` → `bar`, `3 + 4 * 5` → `*` ; le receveur peut manquer (`at: 1 put: 100`).

Un double-clic sélectionne un mot, un triple-clic la ligne. Les mêmes commandes sont dans le menu de l'éditeur et du Workspace. Dans l'éditeur de texte, « Nouveau » est passé à Alt-N (Ctrl-N y donne les senders).

**Limite** : sans le protocole clavier kitty (kitty, WezTerm, Ghostty, iTerm2), un terminal envoie le même code pour Ctrl-M et pour Entrée : Ctrl-M y fait un retour à la ligne ; utiliser alors le menu.

## Ouvrir et enregistrer des fichiers

Les outils qui ouvrent ou écrivent un fichier (éditeur de texte, plans, changesets du navigateur, export d'un plan, conteneurs, sessions Lisp, profil, base objet) passent tous par la même **boîte de dialogue**, au centre de l'écran : le dossier courant, la liste de ses entrées (`../`, les répertoires, puis les fichiers avec leur taille ; un filtre comme `*.st` selon l'outil), et un champ **Nom**.

| Touche | Action |
|---|---|
| (frappe) | écrit dans le champ Nom ; un nom, un chemin relatif au dossier, un chemin absolu ou `~/…` |
| Entrée (champ) | ouvre / enregistre ; un répertoire y entre ; un motif (`*.txt`) devient le filtre |
| Tab (champ) | complète le nom ; sans complétion possible, passe à la liste |
| ↑ ↓ | passent à la liste |
| Entrée (liste) | entre dans un répertoire, ou choisit le fichier |
| Retour arrière, ← (liste) | dossier parent |
| → (liste) | entre dans le répertoire choisi |
| Ctrl-H | montre ou cache les fichiers cachés |
| Échap | annule |

À la souris : un clic choisit une entrée (son nom passe dans le champ), un second clic l'ouvre ; la molette fait défiler. Ouvrir un fichier absent, ou enregistrer dans un répertoire absent, est refusé avec un message sur l'avant-dernière ligne ; enregistrer sur un fichier existant demande confirmation (o/n). Pour un répertoire (base objet, nouveau noyau du bootstrap, copie d'une base), Entrée sur un nom vide choisit le dossier affiché.

## Dans une fenêtre native

`st --gui=native` (ou `:gui native` au REPL) ouvre le même bureau dans une fenêtre GTK 4, au thème Monolithe. Les cellules y sont peintes en pixels avec les polices vectorielles embarquées, et les filets sont dessinés. Les touches et la souris marchent comme au terminal.

- Il faut l'assistant d'affichage : `make -C ffi st-display` ; la variable `ST_DISPLAY` donne un autre chemin.
- Dans la page web, pas d'assistant : `?gui=native` dans l'URL (ou `:gui native` au REPL) peint le même bureau dans un `<canvas>` (voir `docs/web.md`, « Écran natif »).
- Les réglages sont dans `~/.st/ui-settings`, une ligne « clé valeur » par réglage :
  - `variant` : `platine`, `nuit` ou `gem` (1 bit) ;
  - `desk` : `gris`, `vert` ou `ardoise` ;
  - `scrollSide` : `right` ou `left` ;
  - `menus` : `both`, `bar` ou `vertical` ;
  - `icons` : `grid` (icônes du bureau sur une grille) ou `free` ;
  - `scale` : `1`, `1.25`, `1.5`, `1.75`, `2`, `2.5`, `3` ou `4` ;
  - `codeSize` : taille du code en pixels, de 8 à 48.
- Une ligne invalide est ignorée.

Exemple :

```
variant nuit
scale 1.5
codeSize 14
```

L'application **Préférences** (lanceur, ou clic droit sur le bureau) change ces réglages : ils s'appliquent tout de suite, et **Enregistrer** les écrit.

Ce que le bureau natif ajoute au bureau en cellules :

- **Fenêtres** : l'onglet jaune porte le titre, et la fenêtre active est rayée. La case de droite ferme la fenêtre, celle d'avant la met en plein écran. Le bas de la fenêtre est la barre de redimensionnement.
- **Barre des menus** du GEM en haut. Avec `menus vertical`, les menus de l'application sont dans un menu vertical de NeXT : clic sur le nom de l'application, ou F9. Avec `both`, on a les deux.
- **Menus** : le raccourci est à droite de chaque entrée. « » Détacher », en fin de menu, garde le menu ouvert dans une petite fenêtre.
- **Dock** en bas : le lanceur, puis une tuile par fenêtre.
  - Clic sur une tuile : ramène la fenêtre.
  - Clic droit : plein écran ou fermer.
  - Les messages s'affichent à droite des tuiles.
- **Icônes du bureau** (mode flottant) : Shell, Workspace, Classes, Objets, Conteneurs, Corbeille.
  - Un clic ouvre l'application.
  - Glisser déplace l'icône. Sur la grille, elle se pose sur la case libre la plus proche.
  - Clic droit sur le bureau : « Aligner les icônes », « Préférences… ».
- **Barres de défilement** de NeXT, à droite ou à gauche (`scrollSide`) : un clic ou un glisser sur la barre déplace le contenu.

Au terminal, rien de tout cela ne change.

## Assistant et langue de l'interface

**Maj-F1** ou **≡ → Tutoriels** ouvre l'Assistant hors ligne : des pages en anglais sur Smalltalk,
les collections (une page par classe), objets, outils, vats, promesses, modules, base objet et
applications. Sous chaque exemple, **▶ Exécuter** l'évalue et le vérifie sur place (résultat affiché
sous le code), **Ouvrir dans un Workspace** et **Parcourir** ouvrent les vrais outils ; les classes
et méthodes citées (`Array`, `Object>>#new`, `Dictionary copy`) et les pages à lire avant sont des
liens (clic, ou Tab puis Entrée). **Ctrl-O** ouvre le Workspace et **Ctrl-D** vérifie l'exemple. Depuis un outil, Maj-F1 ouvre la page de cet outil (Workspace, navigateur, débogueur, shell,
éditeur, plans, Recette, profil, vats, base, conteneurs…). Le sommaire suit l'ordre de lecture
(langage, collections, outils, concurrence, modules, persistance, applications, système) et chaque
page se termine par un lien vers la suivante.
Favoris et progression sont conservés. Voir le [guide anglais de l'Assistant](assistant.md).

**≡ → Interface / langue → English / Français** change les commandes et menus immédiatement,
sans modifier les documents ouverts. Le choix est conservé au prochain démarrage ; les tutoriels
restent en anglais. Voir [Traduction de l'interface](i18n.md).

## Workspace

**Présentation** : un éditeur de code Smalltalk pour essayer des expressions, avec une zone de sortie.

**Utilisation** :

| Touche | Action |
|---|---|
| Ctrl-D | do it : exécute la sélection, ou la ligne courante |
| Ctrl-P | print it : insère le résultat après le code, sélectionné |
| Ctrl-O ou Alt-I | inspect it : ouvre un inspecteur sur le résultat |
| Alt-P | profile it : exécute sous le profileur, rapport dans la sortie, fenêtre « Profil » |
| Alt-D | déboguer : exécute pas à pas, arrêté à la première ligne dans le [débogueur](#débogueur-smalltalk) |
| Ctrl-C | interrompt l'évaluation en cours |
| Alt-V | affiche ou masque le volet des variables |
| Alt-H | affiche ou masque le volet de l'historique |

La sortie (`Transcript`, `printNl`) apparaît dans la zone du bas et sur le Transcript du bureau. Chaque Workspace garde ses propres variables d'environnement. Pendant un calcul, le titre devient `Workspace *`. Une erreur ouvre le [débogueur](#débogueur-smalltalk).

Le volet de droite, « Variables (n) », liste les variables de la session affectées dans ce Workspace sans être déclarées (`x := 3` ; pas les temporaires `| t |`), avec leur type et leur valeur. Il est relu après chaque évaluation. Entrée, ou un clic sur une variable, ouvre l'inspecteur sur sa valeur. Alt-V, ou le menu Affichage, le masque.

**Historique** : chaque fenêtre Workspace a sa *session* dans l'historique des évaluations, créée à la première évaluation. Chaque Do it, Print it, Inspect it, Profile it ou Déboguer y est noté : le texte évalué, l'issue, le résultat (son `printString`) et sa classe, la sortie et la durée. Le texte de l'éditeur y est aussi gardé comme *brouillon*, après chaque évaluation et à la fermeture. Rien d'autre n'est gardé : les valeurs elles-mêmes ne le sont pas, et rouvrir une session ne recrée pas ses variables. L'historique est rangé dans une base objet, `~/.st/workspace`, partagée par tous les processus `st` ; il n'est actif qu'en session interactive (REPL, bureau).

Le volet « Historique » (Alt-H, ou le menu Affichage) se place à droite, sous celui des variables s'il est ouvert. Il montre les évaluations de la session, la plus récente d'abord, marquées ✓ (réussie), ✗ (erreur) ou ■ (interrompue). Ctrl-T, ou « Historique de toutes les sessions », montre plutôt les textes évalués dans toutes les sessions, chacun une fois, avec le nombre de fois (×n). Le champ du haut filtre la liste ; la casse est ignorée si le filtre est en minuscules.

| Touche (volet) | Action |
|---|---|
| Entrée | insère le texte dans l'éditeur, sur une ligne à lui |
| Alt-Entrée | réévalue le texte tel quel, sans toucher à l'éditeur (résultat `=> …` dans la sortie) |
| Ctrl-T | session / toutes les sessions |

Pour qu'une fenêtre ne laisse rien dans l'historique (un mot de passe, par exemple), cocher « Ne rien garder de cette fenêtre » dans le menu Affichage. « Garder l'historique » coupe l'historique pour tout le système. Ce qui avait déjà été gardé reste ; on l'efface dans l'application [Historique des évaluations](#historique-des-évaluations).

**Limites** : l'éditeur est l'éditeur de texte du bureau (voir [Éditeur de texte](#éditeur-de-texte)) ; il n'y a pas de complétion du code.

**Types** : avant chaque évaluation, le texte évalué est vérifié, sans jamais bloquer l'évaluation. Les variables de la session ont le type de leur valeur, et une variable affectée sans déclaration est suivie. Chaque problème est marqué ⚠ sur sa ligne et recopié dans la sortie. Alt-T, ou le pointeur posé sur un nom, donne le type. Le menu « Variables (types) » liste les variables affectées dans ce Workspace, avec le type et la valeur de chacune.

## Historique des évaluations

**Présentation** : tout l'historique des évaluations des Workspace (voir [Workspace](#workspace)) dans un tableau, avec le détail de la ligne choisie en dessous. Initiale H dans « Applications ».

**Vues** (menu Affichage) :

| Touche | Vue |
|---|---|
| Alt-1 | Évaluations : les 1 000 dernières (date, session, issue, texte, résultat) |
| Alt-2 | Textes évalués : un par texte, avec la dernière fois et le nombre de fois |
| Alt-3 | Sessions : date de dernière utilisation, nom, nombre d'évaluations, brouillon (● : épinglée) |

Un clic sur l'en-tête d'une colonne, ou `s` sur la colonne du curseur, trie par cette colonne : date, contenu ou nombre ; un second tri inverse l'ordre. Le champ du haut filtre par le texte évalué (et, pour les sessions, par le nom ou le brouillon).

**Utilisation** (tableau focalisé) :

| Touche | Action |
|---|---|
| Entrée | ouvre dans un nouveau Workspace : le texte, ou pour une session son brouillon (les évaluations suivantes vont dans cette session) |
| i ou Alt-I | insère le texte (ou le brouillon) dans le dernier Workspace ouvert |
| r | renomme la session choisie |
| p | épingle ou détache la session choisie (une session épinglée n'est jamais purgée) |
| d ou Suppr | efface, après confirmation, l'évaluation, toutes les évaluations du texte, ou la session et ses évaluations, selon la vue |
| Ctrl-R | relit l'historique (il est aussi relu quand la fenêtre redevient active) |

Le menu Nettoyage propose aussi « Purger les sessions anciennes… » (sessions non épinglées inutilisées depuis un nombre de jours, 90 par défaut, et évaluations sans session plus anciennes), « Compacter la base » (rend la place des objets effacés) et « Tout effacer… ».

**Limites** : la vue des évaluations s'arrête aux 1 000 dernières. Le compactage est refusé si un autre processus `st` a l'historique ouvert. La durée notée est celle de l'évaluation vue du Workspace, compilation du texte comprise. Une session n'est pas rejouée : ses variables ne sont pas recréées.

## Profil

**Présentation** : la fenêtre d'un profil du code Smalltalk (ouverte par « Profile it » du Workspace, ou par `profile show` dans un shell après `profile run: [ … ]`). À gauche les fonctions (méthodes, blocs, primitives, `<GC mineure>`…) avec leur coût propre, leur coût cumulé et leur nombre exact d'appels ; à droite la source de la fonction choisie, chaque ligne précédée de son coût (propre + appels de la ligne), et en bas ses appelés.

**Utilisation** :

| Touche | Action |
|---|---|
| t | arbre d'appels / liste des fonctions |
| s | tri par coût propre / cumulé |
| Entrée (appelés) | aller à la fonction appelée |
| w | écrire le profil au format callgrind (avec les sources) |
| k | ouvrir le profil dans KCachegrind (`kcachegrind`, `qcachegrind` ou `ST_KCACHEGRIND`) |
| ? | aide |

**Limites** : les coûts viennent d'un échantillonnage (toutes les 10 000 instructions de la VM) ; les nombres d'appels et les coûts des primitives et des collectes sont exacts. Le profil n'est pas mis à jour : il faut en refaire un.

## Optimiseur

**Présentation** : ce que fait l'optimiseur adaptatif (F10, Applications, `K` ; guide `docs/jit.md`). En tête, le rapport (`Smalltalk optimizer`) : versions faites, refusées, épuisées, invalidations, désoptimisations, méthodes notées pour le démarrage à chaud. Puis les versions liées, chacune avec ses gardes de classe (pc, sélecteur, classes attendues) et l'arbre des méthodes inlinées (pc du site qui les a inlinées) ; les versions défaites et leur cause ; les méthodes refusées avec leur raison, épuisées ou en erreur. Le navigateur de classes ajoute « (optimisée) » à une méthode qui a une version liée.

**Utilisation** : le texte est relu toutes les 2 s ; `g` le relit tout de suite.

**Limites** : seuls les 200 derniers événements sont gardés ; la cause d'une version défaite est déduite à l'affichage (méthode redéfinie, sinon une dépendance changée), sans le détail de l'invalidation.

## Inspecteur

**Présentation** : montre un objet champ par champ : `self`, les variables d'instance, puis les éléments indexés (500 au plus) ; pour une classe, ses empreintes `shapeHash` (forme des instances) et `behaviorHash` (code, hérité compris).

**Ouvrir** : Ctrl-O dans un Workspace, « Inspecter » dans un menu du shell ou d'un résultat, ou par le code : `Inspector inspect: objet in: Desktop current`.

**Utilisation** :

- Entrée plonge dans le champ choisi ; ← ou Retour arrière revient en arrière.
- La ligne du bas évalue une expression où `self` désigne l'objet inspecté.
- Le menu propose aussi « Navigateur sur la classe ».

**Limites** : la vue n'est pas mise à jour automatiquement si l'objet change ailleurs (elle l'est après une évaluation de la ligne du bas).

**Types** : une variable d'instance déclarée (`classTypes`, ou pragma du corps de la classe) affiche son type, avec ⚠ quand la valeur ne le respecte pas. Le détail se trouve en tête de la vue de la valeur : type de la valeur, type déclaré, écritures. La touche **t** (ou le menu « Types inférés des variables ») ajoute à chaque variable non annotée le type de ses écritures. C'est l'union des affectations faites par les méthodes de la classe et de ses superclasses, blocs compris, ou « jamais affectée ».

## Débogueur Smalltalk

**Présentation** : s'ouvre tout seul quand une évaluation lancée depuis un outil (Workspace, inspecteur) rencontre une erreur non traitée ou un `halt` (dans un shell : seulement par « Relancer dans le débogueur » du menu du bloc), ou par « Déboguer » du Workspace (Alt-D : le code démarre arrêté à sa première ligne). Il montre la pile des appels (sans la mécanique interne des exceptions ni celle du débogueur), le source de la méthode choisie avec la ligne courante, ses variables, et en bas une ligne d'évaluation.

**Utilisation** : le pas à pas avance d'une ligne de source à la fois. Les lettres agissent quand la ligne d'évaluation n'a pas le focus.

| Touche | Action |
|---|---|
| s ou F7 | entrer : s'arrête à la ligne suivante, ou dans la méthode (le bloc) appelée |
| n | passer : ligne suivante de la méthode (ou d'un de ses blocs), sans s'arrêter dans ce qu'elle appelle |
| f | sortir : jusqu'au retour du cadre choisi |
| t | jusqu'au curseur : jusqu'à la ligne du curseur, dans le source du cadre choisi |
| c, F5 ou Ctrl-G | continuer sans pas à pas (la fenêtre se ferme) |
| r ou Ctrl-R | redémarrer le cadre choisi (ses `ensure:` sont exécutés d'abord) et s'arrêter à sa première ligne |
| Échap ou fermer la fenêtre | abandonner ; le calcul s'arrête et l'outil affiche l'erreur |
| Entrée (variables) | inspecter la valeur |
| Entrée (ligne du bas) | évaluer dans le cadre choisi |
| Alt-I | inspecter le dernier résultat |

**Évaluer dans un cadre** : `self` est le receveur du cadre ; ses arguments et temporaires sont accessibles par leur nom, comme ceux des méthodes englobantes pour un bloc. Une affectation (`x := 41`) change la variable dans le cadre : le calcul repris l'utilise.

**Depuis une erreur** : entrer, passer et sortir reprennent une exception reprenable et le pas à pas continue juste après elle. Pour une erreur qui ne se reprend pas, le cadre choisi est redémarré.

**Limites** :

- Un seul calcul suivi pas à pas à la fois.
- La granularité est la ligne de source : plusieurs instructions sur une même ligne passent d'un coup. Une ligne compte pour la dernière partie de l'instruction lue (un `do: [ … ]` sur plusieurs lignes compte pour la ligne de son `]`).
- Pendant le pas à pas, le code n'est pas compilé par le JIT des méthodes, et chaque bytecode passe par le piège du pas à pas : « passer » sur un long calcul est lent.
- Désactivable par `Debugger enabled: false`.

**Types** : une ligne en haut de la fenêtre rappelle ce que le vérificateur disait de l'erreur. Pour un message non compris, elle indique s'il l'avait prévu (« prévu par le vérificateur — Integer ne comprend pas #foo »), sinon le type statique du receveur (« non prévu — receveur x : any — argument non typé »). Pour une autre erreur, elle donne les problèmes de la ligne. Chaque variable affiche son type statique, déclaré ou inféré, avec ⚠ quand sa valeur ne le respecte pas. Dans le source, Alt-T et le survol donnent les types.

## Navigateur de classes

**Présentation** : le Browser, organisé comme un navigateur internet. On y trouve les catégories, la hiérarchie des classes, les côtés instance et classe, les sélecteurs et le source. Le champ du haut sert à la fois d'adresse et de recherche. Il garde un historique et des volets.

**Utilisation** :

- **Naviguer** :
  - Ctrl-L : champ d'adresse. On y tape `Foo`, `Foo class`, `Foo>>bar` ou `Foo class>>bar` ; Tab complète.
  - Ctrl-F : recherche. On peut taper un texte, des jokers `* ?`, `#sel` (implementors), `Foo>>motif`, ou `/texte` (cherche dans les sources).
  - Alt-, et Alt-. : précédent et suivant.
- **Catégories** (volet de gauche) :
  - « — toutes — » montre toute la hiérarchie ; une catégorie, ses classes (en hiérarchie entre elles) ; « — non classées — », les classes rangées nulle part. Le nombre de classes suit chaque nom.
  - Aller à une classe d'une autre catégorie (adresse, historique, résultat) choisit sa catégorie.
  - Menu Catégories : nouvelle catégorie, renommer, supprimer (seulement vide), changer la catégorie de la classe, toutes les classes. Chaque opération est journalisée comme les autres modifications (volet Modifications, changesets).
  - La définition d'une classe montre `<category: 'Nom'>` ; changer ce pragma puis Ctrl-S range la classe ailleurs. « Nouvelle classe » propose la catégorie choisie.
  - Les classes du noyau sont rangées d'après leur fichier (`40-collection.st` → « Noyau-Collections ») ; une classe définie ailleurs n'a de catégorie que par son pragma ou le menu.
- **Modifier** :
  - Ctrl-S compile le source affiché, puis vérifie les types de la méthode, sans jamais empêcher la compilation (voir [docs/types.md](types.md) ; `typecheck off` dans un shell pour couper). Le premier problème s'ajoute au message de la barre d'état. Chaque ligne qui a un problème est marquée d'un ⚠ au bord droit, et Alt-T ou le survol en donnent le détail. Les marques disparaissent dès que le texte change. La liste de méthodes (senders, implementors…) fait de même.
- **Types** (système vivant) :
  - Les pragmas de typage (`<arg:…>`, `<returns:…>`, `<var:…>`, `<args:…>`, `<typeParams:…>`) sont cachés du source d'une méthode. Le volet **Types** (Alt-Y, ou le bouton « Types » de la barre) montre le résultat, les arguments et les temporaires, avec le type écrit ou, à défaut, le type inféré en proposition.
  - Entrée sur une ligne du volet demande son type, prérempli avec l'inférence ; un texte vide retire le type. Si le source n'a pas été modifié, la méthode est compilée tout de suite ; sinon, au prochain Ctrl-S.
  - Le menu « Accepter les types inférés » pose d'un coup ceux du résultat et des temporaires.
  - À la compilation, les pragmas sont réécrits sous une forme canonique, juste après la ligne d'en-tête (ou après le `[` d'une méthode écrite sur une ligne). Le menu « Montrer les pragmas de types » les rend visibles dans le texte.
  - Une définition `Super subclass: Nom [ | a b | ]`, sans méthodes, crée ou modifie la classe.
  - Les entrées « Nouvelle méthode » et « Nouvelle classe » du menu donnent un modèle à compléter.
- **Volets** :
  - Alt-H : historique.
  - Alt-C : modifications du code de la session. `d` y montre la différence ; le menu Modifications l'enregistre en changeset.
  - Alt-F : résultats de recherche.
- **Menu** : Senders, Implementors, supprimer la méthode ou la classe, fileOut, « Vérifier les types de la classe » (liste des méthodes avec leurs problèmes de types), « Copie du système (modèle) », « Ouvrir un changeset… ».
- **Sur un modèle** (« Copie du système ») : rien ne touche le système qui tourne. Le menu propose aussi « Vérifier le modèle », « Différences avec le système vivant » (changeset applicable) et « Bootstrap » (écrit le noyau modifié et démarre un autre `st` dessus).
- **Sur un conteneur** (depuis l'outil [Conteneurs](#conteneurs)) : Ctrl-S compile dans le conteneur.

**Limites** :

- Changer la forme d'une classe du runtime (classes créées par l'amorçage Lisp) est refusé : il faut passer par un bootstrap.
- Un bloc déjà créé par une ancienne version d'une méthode garde l'ancien code.
- Dans un conteneur, on ne peut ni définir ni supprimer de classe depuis le navigateur.

## Transcript

**Présentation** : la sortie des programmes (`Transcript show:`, `printNl`…) pendant que le bureau tourne.

**Limites** : la fenêtre n'affiche que les 1000 dernières lignes, et la zone de sortie d'un Workspace les 500 dernières.

## Shell

**Présentation** : un shell dont le langage est Smalltalk. Les commandes sont des objets : `ls`, `cd to:`, `cat file:`, `grep:in:`, `find`, `run line:`, `env`… Chaque commande tourne **en arrière-plan** dans son propre bloc, et la ligne de saisie reste libre.

**Utilisation** :

- Taper une commande, puis Entrée.
- **Tab** complète, sans rien évaluer. Dans une chaîne (`cat file: 'src/ma`), il complète le chemin, relatif au répertoire du shell ; un répertoire est suivi de `/`. Après un receveur connu (commande, globale, variable du shell, littéral, bloc, étape `==>`), il complète les messages de sa classe : un mot-clé avec son espace, et la suite d'un message commencé (`cp from: 'a' t` → `to:`). Ailleurs, il complète les noms de globales. Un seul candidat, ou un début commun, est inséré ; sinon un menu des candidats s'ouvre au-dessus de la saisie. Le REPL (`st -i`) complète de la même façon, et liste les candidats sous la ligne. Il complète aussi `:load` et son chemin.
- Chaque bloc a un numéro et un état (en attente, ⟳ en cours, ✓, ✗, ■ interrompu) et une durée. Son résultat est un objet réutilisable : `_3`, `_` (le dernier), `out show: 3` (tout le texte), `out kill: 3`.
- Les résultats sont **cliquables** : noms de fichiers, résultats de `grep`, jobs. Un clic ouvre un menu d'actions, dont l'éditeur, cd, ouvrir, copier le chemin et supprimer ; un double-clic exécute la première action.
- Au clavier :
  - Ctrl-↑ choisit le dernier élément lié, ↑↓ se déplacent ;
  - Entrée exécute l'action par défaut, `m` ouvre le menu, Échap revient à la saisie ;
  - Espace plie ou déplie un bloc ;
  - Ctrl-C interrompt le bloc choisi, ou le dernier en cours.
- Une commande qui échoue (`cd to:` vers un chemin absent, fichier introuvable, message incompris…) affiche son erreur dans son bloc (✗) sans ouvrir le débogueur. Le menu du bloc propose alors « Voir la pile » et « Relancer dans le débogueur ».
- Pipes : `cat file: 'app.log' ==> grep: 'error' ==> count`.
- Commandes qui ouvrent des outils : `edit file:`, `outline file:`, `agenda`, `chat`, `odb browse:`, `open file:` ; `typecheck class: Foo` / `typecheck file: 'x.st'` vérifie les types (voir [docs/types.md](types.md)).
- `:clear` efface les blocs finis non épinglés, `:help` donne l'aide, `ls help` l'aide d'une commande.

**Limites** :

- Chaque shell a son répertoire et ses variables. Une commande part avec l'état qu'il avait à son lancement : un `cd` encore en cours n'affecte pas les commandes déjà lancées.
- Au plus 8 commandes tournent à la fois, les suivantes attendent leur tour, et seuls les 200 derniers blocs sont gardés.
- `run tty:` (vim, less…) prend le terminal et bloque le bureau le temps du programme.
- Les gros fichiers (plus de 1 Mo) s'affichent dans un visualiseur qui ne lit que ce qui est visible.

## Éditeur de texte

**Présentation** : un éditeur de fichiers texte (UTF-8) avec annulation, recherche et remplacement, curseurs multiples et sélection verticale. Il ouvre aussi les gros fichiers sans les charger.

**Ouvrir** : menu principal (E), `edit` ou `edit file: 'notes.txt'` dans un shell (un fichier absent est créé à l'enregistrement).

**Utilisation** :

| Touche | Action |
|---|---|
| Alt-N, Ctrl-O, Ctrl-S, F12 | nouveau, ouvrir, enregistrer, enregistrer sous |
| Ctrl-Z, Ctrl-Y | annuler, rétablir (la frappe est regroupée par mot) |
| Ctrl-Retour arrière, Ctrl-Suppr | effacer le mot avant, après le curseur (aussi Alt-Retour arrière, Alt-Suppr ; une étape d'annulation) — dans tous les textes et champs de saisie |
| Ctrl-F | barre de recherche en haut : chaque frappe cherche ; Entrée ou Ctrl-G passe à la suivante ; Alt-Entrée met un curseur sur chaque occurrence |
| Ctrl-R | remplacer : o remplacer, n passer, t toutes les suivantes, Échap arrêter |
| Ctrl-L | aller à une ligne |
| Ctrl-Maj-↑ / ↓ | ajouter un curseur au-dessus / au-dessous |
| Alt-J ou Ctrl-D | sélectionner l'occurrence suivante du mot |
| Alt-B | sélection verticale (étendue par Maj-flèches) ; Alt-glisser à la souris |
| Alt-clic | ajouter ou retirer un curseur |
| Échap | revenir à un seul curseur |
| Maj-flèches, Alt-A | sélectionner, tout sélectionner |
| Ctrl-C, Ctrl-X, Ctrl-V | copier, couper, coller (une ligne par curseur) |
| double-clic, triple-clic | sélectionner le mot, la ligne |
| Ctrl-B, Ctrl-M, Ctrl-N | navigateur de la classe, implementors, senders (voir ci-dessous) |

À l'enregistrement d'un fichier `.st` (sauf un plan), ses types sont vérifiés en arrière-plan, sans le charger. Les lignes en cause sont marquées ⚠, et Alt-T ou le survol donnent le message.

Entrée reprend l'indentation de la ligne précédente (Maj-Entrée ne le fait pas). Le menu de la fenêtre donne les numéros de ligne et l'entrée « Déboguer ce fichier Lisp » (voir [Mise au point Lisp](#mise-au-point-lisp)). Le titre porte `*` si le document est modifié ; la fermeture demande alors confirmation.

**Caractères** : le texte est en UTF-8. Les flèches et le retour arrière passent un caractère entier, accents combinants compris. Les caractères larges (chinois, japonais, coréen, emoji) occupent deux colonnes. Les accents combinants ne sont pas dessinés à part : `e` suivi de U+0301 s'affiche `e`.

**Gros fichiers** : au-delà de 1 Mo (`TextEditor bigFileThreshold:`), le fichier reste sur le disque et l'éditeur n'en lit que ce qu'il affiche. La ligne d'état indique « lu à la demande ». Sur un fichier de 10 Mo, l'ouverture prend environ 0,6 s et une frappe quelques millisecondes. L'enregistrement écrit un fichier temporaire (`nom.st-save`, mêmes droits), puis le renomme. Si un autre programme modifie le fichier pendant qu'il est ouvert, l'enregistrement est refusé : une partie du texte n'est plus lisible.

**Limites** :

- La recherche est sensible à la casse, sur une seule ligne et sans expressions régulières.
- Sur un gros fichier, la vérification des types à l'enregistrement est désactivée. Une modification du fichier qui garde la même taille dans la même seconde ne se voit pas.
- Le presse-papiers est celui du système quand il y en a un (voir [Presse-papiers](#presse-papiers)).

## Plans et agenda

**Présentation** : des plans à la org-mode (sections, tâches, notes, listes de cases, tableaux, blocs de code, liens), mais en objets Smalltalk. Les plans sont rangés dans des **bases de plans nommées** (« travail », « perso »…), chacune une base objet. L'agenda rassemble les tâches de ces bases et se filtre par nom de base. Il est mis à jour en direct : une tâche ajoutée, datée ou cochée dans un plan apparaît aussitôt dans l'agenda, et l'inverse.

**Ouvrir** : menu (P, A) ; dans un shell, `outline plan: 'Projet' in: 'travail'` (créé s'il n'existe pas), `outline plans: 'travail'`, `agenda`. Dans l'outil Plans, Ctrl-O ouvre le menu des bases et de leurs plans (avec « + Nouveau plan… »).

**Bases de plans** (commande `plans` des shells) :

- `plans` : les bases (nom, répertoire, nombre de plans et de tâches ; `*` = base par défaut) ;
- `plans create: 'travail' in: '~/plans/travail'` : une base (la première devient la base par défaut) ;
- `plans import: '~/notes' into: 'travail'` : importe les fichiers de plans d'un répertoire (relus par le bac à sable : non fiables) ; `plans importFile: 'x.st' into: 'travail'` ;
- `plans register: répertoire` (base déplacée ou d'ailleurs), `plans default:`, `plans rename: 'a' to: 'b'`, `plans forget:` (les fichiers restent) ;
- `plans verify: 'travail'` / `plans reindex: 'travail'` : l'index des tâches.

Au premier lancement de l'outil, sans aucune base et avec des plans dans le répertoire courant, l'outil propose de les importer dans une base « plans ». Le registre est `~/.st/plans/bases`.

**Utilisation des plans** :

- **Naviguer** : Tab plie ou déplie, → ← descendent ou remontent, Maj-Tab plie ou déplie tout.
- **Ajouter un nœud** (après le nœud choisi, majuscule = dernier enfant) : `t` tâche, `s` section, `n` note, `c` liste de cases, `i` case, `k` code, `x` tableau.
- **Modifier** :
  - Espace : état suivant de la tâche ; `p` priorité ; `e` échéance (AAAA-MM-JJ) ; `:` étiquettes ;
  - Ctrl-R : renommer (F2 est pris par le bureau) ;
  - `d` : supprimer ;
  - Maj-↑↓ : déplacer ; Maj-→ / Maj-← : descendre / remonter d'un niveau ;
  - Ctrl-Z / Ctrl-Y : annuler / rétablir.
- **Enregistrement** : un plan d'une base s'enregistre à chaque modification (il n'est jamais « modifié ») ; la frappe dans une note ou un code est validée en une fois, quand on passe à autre chose ou après une seconde sans frappe. Ctrl-S valide la frappe en cours, F12 exporte le plan dans un fichier `.st`, Ctrl-N crée un plan dans la même base. Menu Plan ▸ Bases : ranger le plan dans une autre base, importer un fichier.
- **Détail** : Entrée y donne le focus. Une note ou un code s'y édite ; un tableau s'y modifie au clavier (Entrée édite la cellule, `o` ajoute une ligne, `a` une colonne, `d` / `x` les suppriment).
- **Liens entre plans** : un lien `plan://base/numéro#nœud` vise un nœud d'un plan d'une base (`Link toNode:inBase:label:`) ; Entrée sur le lien ouvre ce plan sur ce nœud.
- **Code** : Ctrl-D évalue un bloc de code. Le menu propose aussi « Évaluer tout le code du plan ».
- **Exports** : menu Plan ▸ Exporter (texte, Markdown, HTML, Org).
- Clic droit : toutes les actions du nœud ; `?` : l'aide générée.

**Utilisation de l'agenda** :

- Vues 1 à 9 : Semaine (en retard + 7 jours), À faire, Fait, Étiquettes. Chaque tâche est précédée du nom de sa base : `[travail] [todo] écrire <2026-11-20> — Projet`.
- **Bases montrées** : menu Bases (une entrée cochée par base, « Toutes »), ou `b` (une case par base). Le choix est gardé d'une ouverture à l'autre (`~/.st/plans/agenda`). Une base indisponible (répertoire absent, déjà ouverte par un autre `st`) est signalée dans la ligne d'état ; les autres sont montrées.
- Entrée ouvre le plan sur la tâche ; Espace passe la tâche à l'état suivant (par l'outil du plan s'il est ouvert : annulable avec Ctrl-Z) ; `r` recharge (rarement utile : l'agenda suit les modifications).
- Dans un shell : `agenda` (toutes les bases), `agenda base: 'perso'`, `agenda bases`, et les pipes `agenda ==> where: [:e | e baseName = 'perso']`.
- Sans base de plans, l'agenda montre les plans `.st` du répertoire courant, comme avant.
- Calendriers d'événements (vues 5 à 8 : Mois, Heures, Jour, À venir), rappels, iCalendar, partage : [agenda.md](agenda.md).

**Limites** :

- **Un seul processus `st` par base** : une base est verrouillée tant qu'elle est ouverte ; un second `st` reçoit « base de plans déjà ouverte par un autre processus ».
- **Un plan importé d'un fichier n'est pas fiable** : son code Smalltalk s'exécute dans un conteneur scellé, sans voir la session ; le code `sh` demande confirmation. « Faire confiance au plan… » lève ces protections ; la confiance est gardée par la base.
- Ouvrir un gros plan pour la première fois dans la session prend un peu de temps (≈ 0,5 s pour 220 nœuds : lecture de la base objet) ; l'agenda, lui, ne lit pas les plans.
- Un genre de nœud défini après le démarrage exige le chargement de confiance (fichier) et n'est pas copiable entre bases.
- Un plan de fichier (`outline file:`) garde l'ancien fonctionnement (enregistrement par Ctrl-S) et n'apparaît que dans l'agenda d'un répertoire.

## Discussion

**Présentation** : le client du serveur de discussion du projet (canaux, messages directs, fils, réactions, modification et suppression de ses messages, présence), sur TLS avec épinglage du certificat. Le serveur se pilote depuis l'application « Forum (serveur de discussion) » (ci-dessous) ou se lance sans interface avec `st --chat-server` (voir le README).

**Ouvrir** : menu (D) ou `chat` dans un shell. L'outil demande le serveur, le port, le pseudo et le mot de passe (saisie masquée). À la première connexion, il demande aussi de confirmer l'empreinte du serveur.

**Utilisation** :

- Barre latérale : canaux (non-lus, `@` si on est mentionné), messages directs (● en ligne ; dès la connexion, toutes les personnes avec qui on a échangé, la conversation la plus récente en haut, avec leur historique), + rejoindre.
- Entrée envoie ; Alt-Entrée, Ctrl-Entrée (ou Ctrl-J, ce que beaucoup de terminaux envoient pour Ctrl-Entrée) et Maj-Entrée (si le terminal la distingue) passent à la ligne ; ↑ dans une saisie vide modifie son dernier message.
- Émoticônes : à l'envoi (et à la modification), un mot entier comme `:)` `;-)` `:D` `:P` `:(` `<3` ou un code `:+1:` `:tada:` `:fire:` devient son emoji (🙂 😉 😀 😛 🙁 ❤ 👍 🎉 🔥) ; rien n'est touché dans un mot plus long (`f(x:)`, une adresse) ni entre accents graves. `ChatEmoji enabled: false` coupe, `ChatEmoji at: ':-]' put: '…'` en ajoute. Les réactions s'affichent en emoji.
- Ctrl-↑ / Ctrl-↓ : conversation précédente / suivante ; Page↑ en haut de la liste charge les messages plus anciens.
- Un clic sur un message ouvre son menu : répondre, réagir, ouvrir le fil, fil dans une fenêtre, copier, message direct, et pour ses propres messages modifier ou supprimer.
- **Fils** (plats, comme Slack : répondre à une réponse répond au message de départ) : « Répondre », « Ouvrir le fil », un clic sur « ↳ n réponses » ou **Ctrl-T** (fil du dernier message) ouvrent le fil dans un **volet à droite** ; « Fil dans une fenêtre » l'ouvre dans sa propre fenêtre (une par fil ; aussi depuis le volet, menu Fil). Un fil a un fil d'Ariane (`#canal › auteur heure « début » · n réponses` ; clic : retour à la conversation, ✕ : fermer), les messages comme la conversation, et sa propre saisie : Entrée répond, ↑ dans une saisie vide modifie sa dernière réponse, Échap ferme le fil (aussi Échap dans la saisie principale pour le volet). Il garde sa conversation : ses actions la visent même si la fenêtre principale en montre une autre ; il se met à jour en direct.
- **#canal et @pseudo** dans un message sont soulignés en couleur (sa propre mention en jaune). **Ctrl+clic** dessus : aller au canal (si on n'en est pas membre, l'outil propose de le rejoindre ; le rejoindre le crée s'il n'existe pas) ou à la conversation directe avec la personne. Le menu du message propose les mêmes destinations (« Aller à #dev », « Message direct à @bob »), pour les terminaux qui ne transmettent pas Ctrl avec la souris. Une référence est un `#` ou un `@` suivi de lettres minuscules, chiffres, `-` et `_`, sans rien de collé devant (`a@b.org` ou `x.org/#ancre` ne comptent pas) ; rien entre accents graves.
- **@pseudo notifie la personne** : dans le canal, comme avant (`@` dans la barre latérale, barre d'état) ; si elle n'est pas membre du canal mais connectée, elle reçoit une notification (barre d'état et bulle en bas à droite) avec le texte et le canal. Pas pour un message direct (il reste privé).
- **Tab** après un `@` ou un `#` commencé dans la saisie : complète le pseudo (connectés, membres du canal, conversations directes) ou le canal (rejoints, et ceux de la dernière `/list`) ; plusieurs possibilités : leur début commun, et la liste dans la barre d'état.
- Commandes : `/join`, `/leave`, `/topic`, `/msg`, `/list`, `/password`, `/help`.

**Limites** :

- Un serveur dont l'empreinte a changé est refusé.
- Pas de pièces jointes.
- Le serveur limite le débit à 30 requêtes par 10 s.

## Forum (serveur de discussion)

**Présentation** : le serveur de la discussion, dans ce système : le démarrer, l'arrêter, le régler, et gérer ses utilisateurs (login, mot de passe, courriel).

**Ouvrir** : menu (F), ou le lanceur (Alt-L). Une seule instance.

**Utilisation** :

- En haut : état (adresse et port, TLS), **empreinte** du certificat à donner aux utilisateurs (leur client la demande à la première connexion), répertoire, nombre d'utilisateurs et d'utilisateurs en ligne (relu chaque seconde).
- Menu **Serveur** : Démarrer, Arrêter, Réglages… (serveur arrêté : répertoire, adresse, port, TLS, inscription libre, base objet, débit par 10 s (0 : sans limite), itérations PBKDF2, messages gardés en mémoire ; gardés dans `~/.st/chat/server`), Relire (Ctrl-R).
- Tableau des **utilisateurs** (login, ● en ligne, courriel), menu **Utilisateurs** ou lettres quand le tableau a le focus : **n** nouvel utilisateur (login en minuscules, chiffres, `-` `_` ; mot de passe masqué, 4 caractères au moins ; courriel facultatif), **m** (ou Entrée) changer le courriel, **p** changer le mot de passe (les connexions ouvertes restent), **k** déconnecter, **d** / Suppr supprimer (confirmation ; ses connexions sont fermées).
- Les comptes se gèrent aussi serveur arrêté (fichier `accounts` du répertoire, ou la base objet).
- Fermer l'application (ou quitter le bureau) pendant que le serveur tourne demande confirmation, puis l'arrête.

**Limites** : le serveur tourne dans ce processus `st` (il s'arrête avec lui) ; pour un serveur permanent, `st --chat-server`. Le courriel n'est vu que par l'administrateur (pas d'envoi de courriel).

## Objets (base)

**Présentation** : une vue en lecture seule d'une base objet (`ObjectDB`) : les clés de sa racine et leurs valeurs, avec des outils d'entretien.

**Ouvrir** : menu (O) ; l'outil demande le répertoire de la base. Depuis un shell : `odb browse: 'base'`.

**Utilisation** :

- Entrée inspecte la valeur.
- `r` recharge (les commits faits ailleurs apparaissent), `v` vérifie, `i` inspecte la racine.
- Menu : statistiques, empreintes des formes (classe, empreinte, à jour / dépassée / disparue), compacter… (confirmation), sauvegarder… (destination demandée).

**Limites** :

- La vue est en lecture seule : on modifie une base par le code, dans des transactions.
- Le compactage exige que personne d'autre n'ait la base ouverte.

## Lisp (runtime)

**Présentation** : un navigateur du **Lisp qui fait tourner le Smalltalk**. On y voit les fonctions, globales et structures du runtime, avec leur source, leur désassemblage, leurs appelants et appelés, et la pile Lisp. On peut y modifier une fonction à chaud et la tracer.

**Ouvrir** : menu (L).

**Utilisation** : trois colonnes, sources (plus `(globales)` et `(structures)`) | éléments | texte.

| Touche | Action |
|---|---|
| d | source / désassemblage |
| c / e | appelants / appelés |
| r | références (endroits qui prennent l'adresse de la fonction) |
| i | fonctions où elle a été inlinée |
| t | tracer / ne plus tracer (nombre d'appels dans la ligne d'état) |
| / | aller à une fonction |
| p | pile Lisp |
| Entrée | inspecter (pour une globale : l'objet qu'elle désigne) |
| Retour arrière | liste précédente |
| Ctrl-S | dans le source d'une fonction : compiler et installer la nouvelle version |

Quand une fonction est redéfinie, tous ses appels passent par la nouvelle version, et les fonctions qui l'avaient inlinée sont recompilées. La modification est notée dans le journal des sessions interactives et rejouée au démarrage suivant.

**Limites** :

- On travaille sur le runtime **en marche** : une fonction cassée peut arrêter la session. Pour essayer, utiliser plutôt la [Mise au point Lisp](#mise-au-point-lisp) sur un programme à part.
- Une structure déjà déclarée ne peut pas être redéfinie.
- La réserve de globales du runtime est limitée (1024 cellules).
- Refusé dans un conteneur.

## Mise au point Lisp

**Présentation** : déboguer pas à pas un programme Lisp, isolé de la session. Il y a deux façons de le faire tourner :

- **dans une VM imbriquée** : un conteneur Lisp, avec sa mémoire et son code ; rien n'est partagé avec la session ;
- **dans un autre processus** : `lisp --debug-server`, le binaire `lisp` posé à côté de `st`.

Le programme est compilé sans inlining (chaque fonction a ses points d'arrêt et son cadre), puis arrêté à sa première instruction.

**Ouvrir** : menu (M). Ou bien, dans l'éditeur de texte, menu « Déboguer ce fichier Lisp » (texte de l'éditeur, VM imbriquée).

**Utilisation de la liste des sessions** :

| Touche | Action |
|---|---|
| n | nouvelle session sur un fichier, en VM imbriquée |
| p | nouvelle session sur un fichier, dans un autre processus |
| Entrée | ouvrir la fenêtre du débogueur (activée si elle est déjà ouverte) |
| r | redémarrer (rouvre une session fermée) |
| d / x | fermer / oublier la session |
| g | relire l'état |

**Utilisation de la fenêtre du débogueur** : elle montre le source avec la ligne en cours, la pile (choisir un cadre montre ses variables), les variables, la sortie et l'état.

| Touche | Action |
|---|---|
| s | step : instruction suivante, en entrant dans les appels |
| n | next : sans entrer dans les appels |
| f | finish : jusqu'au retour de la fonction |
| c | continue : jusqu'à un point d'arrêt ou la fin |
| i | stepi : une instruction de la VM |
| r | redémarrer depuis le début (points d'arrêt gardés) |
| b | point d'arrêt sur la ligne du curseur |
| a | point d'arrêt sur une fonction |

Fermer la fenêtre garde la session : on la rouvre depuis la liste.

**Limites** :

- Chaque commande a un budget de 10 millions d'instructions ; au-delà, l'état est `budget` et `c` continue.
- Après une erreur d'exécution, le programme reste inspectable mais ne repart que par `r`.
- Pas de modification du code pendant la session : on modifie le fichier, puis on redémarre.
- Le mode « autre processus » exige le binaire `lisp` à côté de `st`. En VM imbriquée, le tas et la pile du programme sont bornés.
- Un fichier n'est lu qu'à l'ouverture de la session : un redémarrage ne le relit pas.

## Conteneurs

**Présentation** : des mondes Smalltalk isolés dans la même VM, chacun avec son tas, ses classes et ses globales. L'outil sert à les créer, y évaluer du code, inspecter leurs valeurs, lire leurs erreurs, parcourir et modifier leurs classes. Rien n'est partagé avec la session : tout passe par des copies de données (entiers, chaînes, symboles, tableaux). On s'en sert pour essayer du code sans risque : une erreur, une boucle sans fin ou un tas plein n'atteignent que le conteneur.

**Ouvrir** : menu (C).

**Utilisation** : la liste des conteneurs à gauche ; à droite, l'état, le journal des évaluations et la ligne d'évaluation.

| Touche (liste) | Action |
|---|---|
| n | nouveau conteneur : base, taille du tas, limites |
| Entrée | aller à la ligne d'évaluation (Entrée y évalue le code) |
| c | continuer une évaluation suspendue |
| Ctrl-C | interrompre l'évaluation en cours |
| e | dernière erreur : message, classe, sortie et pile (relevée dans le conteneur, lignes comptées depuis le code tapé) |
| i | inspecter la dernière valeur |
| g | inspecter la valeur d'une expression |
| b | navigateur de classes du conteneur |
| l | limites |
| p | priorité (1 à 9) |
| f | charger un fichier source (classes GNU, `Eval`) |
| r | remettre à zéro depuis sa base (ses navigateurs relisent leurs classes, ses inspecteurs et listes de méthodes se ferment) |
| d | détruire le conteneur (sa VM s'arrête, sa mémoire est rendue ; ses navigateurs, inspecteurs et listes de méthodes se ferment, comme s'il meurt de lui-même) |

- **Évaluations en parallèle** : chaque conteneur a son évaluation, ils calculent en même temps (chacun dans sa VM) ; ⟳ devant un conteneur de la liste = évaluation en cours. Ctrl-C, l'inspecteur, le navigateur, le chargement et la remise à zéro portent sur le conteneur choisi, refusés tant qu'il calcule.

- **Bases** :
  - `clone` : copie de la session au moment de la création ;
  - `modele` : modèle propre fait au démarrage, sans les données de la session ;
  - `bac` : noyau réduit, démarré à vide, plus la réflexion ; ni fichiers, ni terminal, ni bureau.
- **Limites**, en une ligne `clé=valeur` (0 = aucune) :
  - `lisp=` mémoire Lisp en octets ; au-delà, le conteneur meurt ;
  - `temps=` ms pour toute une évaluation, reprises par `c` comprises ; une fois atteinte, l'évaluation ne se reprend plus ;
  - `sortie=` octets ; au-delà, la sortie est tronquée ;
  - `réponse=` octets copiés vers la session ;
  - `source=` taille du code ;
  - `scellé=oui|non` : plus de modification de classes, de méthodes ni de globales ;
  - `priorité=` de 1 à 9 (5 par défaut), aussi par `p` ;
  - `vms=` nombre de VM que le conteneur peut avoir dans toute sa descendance (`-` : pas de limite ; 32 par défaut à la création depuis l'outil) : au-delà, `VmWorld new` y échoue.
- **Priorité** : la part du processeur d'un conteneur parmi les autres, comme le *nice* de Linux. Elle double à chaque cran : un conteneur à 9 reçoit environ 16 fois plus de temps qu'un conteneur à 5, et 256 fois plus qu'un conteneur à 1. Ce n'est pas une priorité stricte : un conteneur qui boucle à 9 laisse toujours avancer les autres, et un conteneur seul à tourner va à pleine vitesse, quelle que soit sa priorité. Elle est affichée dans la liste quand elle n'est pas 5.
- **Évaluation** : elle tourne par tranches en tâche de fond. Au-delà de 30 s, elle est suspendue, et `c` la reprend pour 30 s de plus ; seule la limite `temps=` borne la durée totale.
- **Inspecteur d'un conteneur** : Entrée descend dans un champ, ← remonte. Dans sa ligne du bas, `it` désigne l'objet inspecté.
- **Navigateur d'un conteneur** : c'est le navigateur habituel, mais Ctrl-S compile dans le conteneur ; c'est refusé s'il est scellé.

**Limites** :

- Pas de pas à pas dans un conteneur : une erreur donne son message et sa pile, mais le débogueur ne s'y ouvre pas.
- Une nouvelle évaluation, ou une requête du navigateur ou de l'inspecteur, **abandonne une évaluation suspendue**.
- Dans un conteneur scellé, les valeurs ne sont pas gardées : rien à inspecter.
- Le terminal, les fichiers, le réseau, les programmes, les interruptions et les `Delay` y sont refusés, et on ne peut pas créer de conteneur dans un conteneur.
- La mémoire d'un conteneur n'est pas rendue quand on l'oublie.
- Les conteneurs ne sont pas gardés dans l'image : ils disparaissent à la fin de la session.
- Le navigateur ne peut ni définir ni supprimer de classe ; pour cela, utiliser `f` (charger un source) ou l'évaluation.

## Une application qui ne répond pas

Chaque application tourne dans son propre processus : une application occupée ou bloquée ne fige
qu'elle-même, le bureau et les autres applications restent utilisables. Au bout de 3 secondes sans
réponse :

- son titre devient « … (ne répond pas) » et la barre d'état le rappelle quand elle est au premier
  plan ;
- **Ctrl-C** interrompt ce qu'elle fait (elle répond de nouveau) ;
- un **clic droit** sur sa fenêtre propose Interrompre, Fermer de force ou Attendre ;
- les raccourcis du bureau (F8, F10, Alt-L, Ctrl-Q…) et la souris sur les autres fenêtres passent
  devant elle ; elle partage le processeur au lieu de le prendre.

Les touches tapées pendant qu'une application travaille ne sont pas perdues : elles lui sont
données dans l'ordre quand elle a fini (ou à la fenêtre qu'elle vient d'ouvrir). Une touche
maintenue sur une vue lente est traitée par lots, avec une image à la fin de chaque lot.

## Recette (tests)

Application « Recette (tests) » (F10, Applications, `R`) : les tests du système (sous-classes de
`TestCase`) et les scénarios Gherkin ajoutés (Ctrl-O : un fichier `.feature`), dans un arbre ; à
droite, l'issue de l'élément choisi (message, différence attendu/obtenu, pile, étapes d'un scénario,
sortie). Guide : [`tests.md`](tests.md).

| Touche | Action |
|---|---|
| `r`, Entrée | lancer la sélection (un test, une classe, une fonctionnalité) |
| Ctrl-R | tout lancer |
| `f` | relancer ce qui n'est pas passé |
| Ctrl-C | interrompre |
| `d` | relancer le test choisi sous le débogueur |
| `b` | aller au code (Browser ; éditeur pour un scénario) |
| `w` | surveiller : relancer quand le code change |
| Ctrl-F | filtrer (texte dans `Classe>>sélecteur`, ou `@tag`) ; Entrée revient à l'arbre |
| `*` | tout déplier |
| Ctrl-O, menu Fichiers | ajouter une fonctionnalité, exporter en JUnit |

Les tests tournent en arrière-plan : l'interface reste libre, l'arbre se marque au fil de l'eau
(✓ réussi, ✗ échec, ⚠ erreur, ⊘ ignoré ; une classe prend la pire marque de ses tests). Dans le
Browser, une classe de test montre l'état du dernier lancement à côté de ses méthodes, et le menu
Code offre « Lancer les tests de la classe ».

## Galerie des composants

Une application exemple (initiale G) qui montre les composants du bureau, un onglet par famille (Alt-1 à Alt-5) :

- **Contrôles** : boutons (dont un inactif, et une bulle d'aide au survol), case à cocher, interrupteur, choix exclusif, liste déroulante, champ de saisie filtré et validé, barre de progression, indicateur d'activité ;
- **Données** : un `DataTable` de toutes les classes, aux rangées lues à la demande (s trie la colonne, + et - changent sa largeur), et un `Tree` de la hiérarchie, dont les nœuds sont calculés au premier dépliement ;
- **Texte** : un `MarkdownViewer` ;
- **Graphiques** : `Sparkline`, `BarChart`, `Gauge`, `Calendar` ;
- **Dialogues** : message, confirmation, question, formulaire, progression (annulable) et notification.

Chaque événement s'inscrit dans le journal du bas (`RichLog`). Le menu Démo et les séquences Ctrl-X m / f / p / n ouvrent les dialogues au clavier. Son source (`st/kernel/99-zgallery.st`) sert de modèle pour [écrire une application](applications.md).

## Limites générales

- Le Smalltalk est interprété deux fois (un interpréteur de bytecodes écrit en Lisp, lui-même compilé pour la VM) : compter environ 30 µs par envoi de message. Une touche dans la fenêtre active coûte environ 20 ms, un redessin complet environ 60 ms.
- Pas de flottants, pas de grands entiers (`21 factorial` déborde).
- Le texte affiché dans le bureau est filtré : aucune séquence d'échappement ne peut atteindre le terminal. La sortie du REPL, elle, ne l'est pas, car elle porte les couleurs du shell.
- Les tests du bureau (`tests/tui.rs`, `tests/stl/*.st`) donnent des exemples d'utilisation pilotés au clavier.
