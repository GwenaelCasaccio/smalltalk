# Écrire une application du bureau

Une application du bureau est une sous-classe d'`Application` (`st/kernel/93-desktopapps.st`). Elle déclare ses **commandes** (des actions), ses **raccourcis** (une keymap) et ouvre sa **fenêtre principale** ; le bureau en tire tout le reste : menus de la barre du haut, menu contextuel, palette de commandes (Alt-X), aide (F1), pied de page, lanceur (Alt-L), premier plan.

Tous les outils du bureau sont écrits ainsi ; la [galerie des composants](../st/kernel/99-zgallery.st) (initiale G dans « Applications ») sert d'exemple complet.

Sommaire :

- [Une application en vingt lignes](#une-application-en-vingt-lignes)
- [Cycle de vie](#cycle-de-vie)
- [Actions](#actions)
- [Raccourcis](#raccourcis)
- [Menus](#menus)
- [Mise en page](#mise-en-page)
- [Composants](#composants)
- [Messages entre vues](#messages-entre-vues)
- [Dialogues](#dialogues)
- [Minuteries et notifications](#minuteries-et-notifications)
- [Styles](#styles)
- [Calculs longs](#calculs-longs)
- [Dans un vat léger](#dans-un-vat-léger)
- [Dans sa VM](#dans-sa-vm)
- [Tester une application](#tester-une-application)
- [Pièges](#pièges)

## Une application en vingt lignes

```smalltalk
Application subclass: Notes [
  | text |
  Notes class >> appName [ ^'Notes' ]
  Notes class >> appDescription [ ^'prise de notes' ]
  Notes class >> appCategory [ ^'Outils' ]
  Notes class >> defineActions: a [
    super defineActions: a.
    (a name: #clear label: 'Effacer' do: [:app | app clear]) category: 'Édition'.
    ((a name: #wrap label: 'Retour à la ligne' do: [:app | app toggleWrap])
      category: 'Affichage'; yourself) checked: [:app | app wraps]
  ]
  Notes class >> defineKeys: k [
    super defineKeys: k.
    k bind: 'Ctrl-L' to: #clear.
    k bind: 'Ctrl-X w' to: #wrap
  ]
  start [
    text := TextView new.
    (self open: text title: 'Notes') menuBlock: [self contextMenuEntries]
  ]
  clear [ text text: '' ]
  wraps [ ^false ]
  toggleWrap [ ]
]

Eval [ Application register: Notes ]
```

`Application register:` l'inscrit dans le lanceur et dans le menu « Applications » (initiale : `appInitial`, sinon la première lettre de `appName` ; deux applications ne doivent pas avoir la même, la première inscrite l'emporte). Pour la lancer depuis du code : `desktop launch: Notes` (ou `Notes launchIn: desktop`), qui rend l'instance.

Une application peut se charger après le démarrage, par exemple depuis une extension (`~/.st/extensions/*.st`).

## Cycle de vie

| Méthode | Quand |
|---|---|
| `start` | au lancement : ouvrir la fenêtre principale par `self open: vue title: '…'` (une fenêtre ouverte ainsi appartient à l'application) |
| `activated` / `deactivated` | elle passe au premier plan (sa fenêtre devient active) / le quitte |
| `canQuit` | avant de quitter le bureau ; faux par défaut si une de ses fenêtres est modifiée (`Window dirtyBlock:`) |
| `stopped` | à la fin, quand sa dernière fenêtre est fermée ou par `quit` |

Côté classe : `appName`, `appDescription`, `appCategory`, `appInitial`, `isSingleInstance` (vrai : le lanceur ramène l'instance existante au lieu d'en créer une autre). `launchIn: bureau` peut être redéfinie pour demander quelque chose avant d'ouvrir (la discussion demande serveur et pseudo, la base objet un répertoire).

Une application qui s'ouvre par ses propres méthodes (`MonOutil openIn: bureau sur: objet`) appelle d'abord `self attachTo: bureau`.

Instance : `desktop`, `windows`, `mainWindow`, `appState`, `isAppRunning`, `bringToFront`, `requestQuit` (avec les gardes de fermeture), `quit`.

## Actions

Une action est une commande nommée (`Action`, `st/kernel/91-keys.st`) : nom (symbole), libellé, catégorie (le menu où elle apparaît), bloc qui reçoit l'application.

```smalltalk
((a name: #save label: 'Enregistrer' do: [:app | app save])
  category: 'Fichier'; yourself)
    enabled: [:app | app isModified]
```

- `enabled: [:app | …]` : inactive, elle est grisée dans les menus et sa touche passe à la couche suivante (la vue, le bureau) ;
- `checked: [:app | …]` : une case ✓ dans les menus ;
- `visible: [:app | …]` : invisible, elle n'est ni dans les menus, ni dans la palette, ni exécutée par sa touche (le navigateur cache les commandes propres aux modèles sur le système vivant) ;
- `shortcutText: 'Ctrl-Z'` : raccourci affiché quand la touche est traitée par une vue et pas par la keymap ;
- catégorie `#hidden` : action interne, ni menu ni palette.

`defineActions:` commence par `super defineActions: a`, qui ajoute « Fermer la fenêtre » et « Quitter l'application », placées en fin du menu Fichier, et le menu **Édition** du presse-papiers : `#cut` `#copy` `#paste` `#selectAll` (Couper, Copier, Coller, Tout sélectionner, placées après `#undo` / `#redo` si l'application en a), qui agissent sur la vue focalisée de la fenêtre active. Une vue y participe par `clipboardText` (texte à copier, ou nil : sélection d'un texte, élément choisi d'une `ListView`, rangée d'une `DataTable`, nœud d'un `Tree`), et une vue de texte par `canCutText`, `canPasteText`, `canSelectAll`, `cutToClipboard`, `pasteFromClipboard`, `selectAllContent` ; les mêmes entrées viennent au menu du clic droit (`Window>>editEntries`) et Ctrl-C copie hors d'un texte (fenêtre, si la vue ne traite pas la touche). Les actions sont créées une fois par classe ; `MaClasse resetActions` les refait (après avoir modifié `defineActions:` à chaud).

## Raccourcis

`defineKeys: k` lie des accords ou des séquences à des noms d'actions :

```smalltalk
k bind: 'Ctrl-S' to: #save.
k bind: 'Ctrl-X Ctrl-S' to: #saveAll.
k bind: 'Alt-Enter' to: #openSelected.
k bind: 'd' to: #diff.
```

Écriture : modificateurs `Ctrl- Alt- Shift- Super-` (`Cmd-`/`⌘-` = Super, `Meta-`/`Option-` = Alt), puis une touche : lettre, chiffre, ponctuation, ou `Enter Tab Escape Backspace Delete Insert Up Down Left Right Home End PageUp PageDown Space F1`…`F12`. Une lettre écrite en majuscule est la même touche (`Ctrl-Q` = Ctrl+q) ; `Shift-` seulement s'il est écrit. Les raccourcis s'affichent pareil (`Ctrl-D`, et une lettre seule telle quelle : `d`).

La keymap d'une application est partagée par son nom de classe : `Keymap shared: #Notes`. L'utilisateur la change dans `~/.st/keys.st`, évalué au lancement du bureau. Une keymap garde l'ordre des liaisons : la première d'une action est celle des menus.

**Ordre des couches** pour une touche : vue focalisée (`View>>keymap`, rarement), fenêtre (`Window>>bind:name:label:do:`), application, bureau. La première couche qui lie la touche à une action **active** l'exécute ; sinon la touche va à la vue focalisée (texte, liste…), puis remonte à ses parents (`bubbleKey:`). Une lettre liée seulement quand une liste a le focus se règle par `enabled:` :

```smalltalk
((a name: #reload label: 'Recharger' do: [:app | app reload]) category: 'Base'; yourself)
  enabled: [:app | app window focusView == app list]
```

Pour ce qui n'est pas une commande (le mode de sélection d'une rangée, une lettre qui insère un genre de nœud), `Window onKey: [:ev | …]` reste disponible : il est essayé après les keymaps, avant la vue.

## Menus

Les menus de la barre du haut sont les catégories des actions, dans l'ordre où elles apparaissent (`MaClasse menuBar`). Le menu contextuel (clic droit) les met à la suite : `window menuBlock: [self contextMenuEntries]`. Un outil dont le menu contextuel dépend de l'objet visé (le nœud d'un plan) garde son propre `menuEntries`.

## Mise en page

Les conteneurs (`st/kernel/92-wlayout.st`) placent leurs enfants selon des contraintes, comme ratatui :

```smalltalk
v := Vertical new.
v add: header size: (Constraint fixed: 1).
v add: body size: (Constraint fr: 1).
v add: footer.                          "taille préférée de la vue"
h := Horizontal new gap: 1; yourself.
h add: list size: (Constraint percent: 30).
h add: (Block on: detail title: 'Détail') size: ((Constraint fr: 2) min: 20; yourself).
```

`Constraint fixed: n`, `percent: p`, `fr: f` (une part du reste), `auto` (taille préférée), bornes `min:` / `max:`. Conteneurs : `Vertical`, `Horizontal`, `Grid` (`columns:`, `rows:`, `span:`), `Stack` (couches), `ScrollView on:` (défilement), `Block on:title:` (cadre, titre, `padding:`). `SplitView` (frontière déplaçable à la souris) reste disponible.

Alignement (`Vertical`, `Horizontal`) : `align: #start | #center | #end | #stretch` sur l'axe secondaire (défaut `#stretch`), `justify: #start | #center | #end | #spaceBetween | #spaceAround` sur l'axe principal quand il reste de la place, `alignSelf:` pour un enfant ; `Grid verticalAlign:`. Une vue dont la hauteur dépend de la largeur répond à `preferredHeightForWidth:` (texte replié, `Flow`).

| Mise en page | Usage |
|---|---|
| `Flow` | enfants à la suite, passent à la ligne (`gap:`, `rowGap:`) : étiquettes, boutons d'une barre étroite |
| `Adaptive` | côte à côte au-dessus de `breakpoint:` (60 colonnes), empilés au-dessous ; `hideBelow: n` retire un enfant sous n colonnes, `narrowSize:` sa contrainte empilé |
| `FormLayout` | formulaire hors des dialogues : `add:label:field:`, étiquettes alignées, message sous un champ invalide, `values`, `isValid` (`FormDialog` s'en sert) |
| `DockView` | panneaux ancrés autour d'un centre : `center:`, `add:title:edge:size:` ; glisser le séparateur, ▾ replie, ⇄ change de bord ; `layoutState` / `layoutState:` gardent la disposition |
| `Accordion` | sections repliables, une ouverte à la fois (`multiple: true` : plusieurs) |

Plein écran : `desktop fullScreen: aWindow` montre une seule fenêtre sur tout l'écran, sans cadre, barre des menus ni ligne d'état (les dialogues ouverts ensuite passent par-dessus) ; `desktop exitFullScreen` en sort, la fermeture de la fenêtre aussi (`isFullScreen`). Le mode présentation des Présentations s'en sert (`docs/presentation.md`).

## Composants

`st/kernel/92-wparts.st` et `92-wxdata.st` :

| Composant | Usage |
|---|---|
| `Button label:do:` | Entrée, Espace, clic ; `variant: #warning`, `disabled: true`, `tooltip:` |
| `Checkbox label:`, `Switch label:` | `value`, message `#changed` |
| `RadioSet options:`, `Select options:` | `selected`, `selectedOption`, `#changed` |
| `Input` | `placeholder:`, `filter: [:c | …]`, `maxLength:`, `validator: [:t | nil ou message]`, `#changed`, `#submitted` |
| `TextArea`, `TextView` | texte multiligne |
| `RichLabel markup:`, `RichText parse:` | `[b]gras[/b]`, `[i]`, `[u]`, genres de style `[error]…[/error]` |
| `ProgressBar`, `Gauge`, `Spinner` | `total:`, `value:`, `advance:` ; `Spinner start` l'anime |
| `Collapsible title:child:`, `Header`, `Footer`, `Rule` | structure |
| `DataTable columns:` | `rows:` ou paresseux `rowCount:rowAt:` (chaque rangée lue une fois, largeurs calculées une fois : `reload` si les données changent), tri, largeurs, `#selected` |
| `Tree roots:children:` | enfants calculés au premier dépliement, `labelBlock:`, `leafBlock:` (une fois par nœud), `reload` |
| `Tabs titles:`, `TabbedContent` | `add:title:`, Ctrl-PageUp / PageDown |
| `RichLog`, `MarkdownViewer` | journal, texte Markdown (liens `[texte](cible)` : clic, Tab puis Entrée → `onLink:`) |
| `Sparkline`, `BarChart`, `Calendar` | graphiques, dates |

Épique #504 (`92-wyinputs.st`, `92-wynav.st`, `92-wypanels.st`, `92-wyviews.st`, `92-wzdrag.st`, `92-wzfocus.st`, `93-dialogswizard.st`) :

| Composant | Usage |
|---|---|
| `Slider` | `min:max:`, `step:`, `value:`, `vertical:` ; flèches, pages, souris, molette ; `#changed` |
| `NumberInput` | nombre exact (`decimals:`), `min:max:`, `step:`, ↑↓ et boutons −/+, message d'erreur sous la borne |
| `ComboBox`, `Input suggestions:` | liste filtrée sous le champ (`options:` ou `source: [:texte | …]`, `restricted:`) ; `#selected` |
| `DatePicker`, `ColorPicker` | date AAAA-MM-JJ avec calendrier, couleur des 256 avec palette et `#rrggbb` |
| `Toolbar` | `add:icon:do:`, `addToggle:do:`, `addAction:target:` (une `Action`), `addSeparator` ; ce qui ne tient pas passe dans le menu » |
| `Breadcrumb`, `Pagination` | chemin cliquable (`onSelect:`), pages `‹ 1 … 4 [5] 6 … 20 ›` (`#changed`) |
| `BadgeView`, `badge:` | pastille seule, ou sur un `Button` et un onglet de `Tabs` (`badge:at:`) |
| `LinkButton`, liens du texte riche | lien souligné ; `[link:nom]…[/link]` dans un `RichLabel` avec `onLink:` (clic, Tab puis Entrée) |
| `ListBox` | `items:` ou paresseuse `count:item:` (un élément n'est demandé que pour être montré), `multiple: true` : Maj étend, Ctrl bascule, Ctrl+A ; `onOpen:` |
| `TreeTable` | arbre à colonnes (`DataColumn key:`, `align: #right`), tri par l'en-tête au sein de chaque parent |
| `ScrollBar` | barre commune (`total:visible:position:`, `onScroll:`) : `ScrollView`, `ListBox`, `TreeTable` |
| `ImageView form:`, `DrawingView` | image (demi-blocs au terminal, décoration `#image` à l'écran natif ; `mode: #fit | #fill | #actual`) ; dessin de l'application `drawBlock: [:pixelCanvas | …]`, refait par `redraw`, `onMouse:` en pixels |
| `Wizard title:` | dialogue en pages : `addPage:title:validate:`, Précédent / Suivant / Terminer, `finish:` |

Les champs qui ouvrent une liste (`ComboBox`, `DatePicker`, `ColorPicker`) la posent en surimpression de leur fenêtre, même dans un dialogue (`openPopup:for:`, `closePopup`) : elle reçoit la souris d'abord, un clic ailleurs la ferme.

Focus : Tab / Maj-Tab / F6 parcourent les vues (`tabIndex:`) ; un clic sur une vue qui ne prend pas le focus le donne à son plus proche parent qui le prend (`focusTarget`) ; `mnemonic: $n` donne une touche d'accès Alt+lettre (soulignée sur un bouton, qu'elle presse).

Glisser-déposer : une vue offre un objet (`dragObjectAtX:y:`, `dragLabelFor:`), une autre l'accepte (`acceptsDrop:`, `drop:atX:y:`) ; le glissé part à deux cellules de l'appui, Échap l'annule, la source apprend la fin (`dragFinished:accepted:`). `ListBox draggable: true` et `onDrop:accepts:` ; un texte se dépose dans un champ modifiable. Vers une autre application, seule une donnée simple passe (texte, nombre, symbole, booléen, tableaux de ces valeurs), copiée comme par le presse-papiers ; dans une même application, l'objet tel quel.

## Messages entre vues

Une vue émet un message nommé qui remonte ses parents jusqu'à ce qu'un gestionnaire l'arrête :

```smalltalk
button on: #pressed do: [:m | self save].
self on: #changed do: [:m | m stop. self refresh: m data].
```

`emit: #nom with: donnée` (`ViewMessage` : `name sender data stop`). `#focus` et `#blur` sont émis à chaque changement de focus. `tabIndex:` règle l'ordre de tabulation. `invalidate` marque une vue à redessiner ; une fenêtre en `partialRedraw: true` ne redessine que ses vues marquées.

## Dialogues

Un dialogue s'ouvre dans une fenêtre et ne bloque qu'elle (et son application) :

```smalltalk
window alert: 'Fichier [b]enregistré[/b].'.
window confirm: 'Supprimer ?' then: [:oui | oui ifTrue: [self remove]].
window ask: 'Nom :' initial: 'sans titre' then: [:s | self rename: s].
window chooseFile: 'Ouvrir' in: nil filter: '*.st' then: [:chemin | self load: chemin].
f := FormDialog title: 'Préférences'.
f add: #nom label: 'Nom' field: (Input new validator: [:t | t isEmpty ifTrue: ['obligatoire']]; yourself).
f add: #taille label: 'Taille' field: (Select options: #('petit' 'grand')).
window openDialog: f then: [:valeurs | (valeurs at: #nom) displayNl].
window progress: 'Calcul' do: [:pd | pd total: 100. 1 to: 100 do: [:i | pd value: i]. 42] then: [:r | …].
```

Le bloc `then:` ne reçoit rien si le dialogue est annulé (Échap). Depuis un processus de calcul, `dialogue wait` attend la réponse. Toute vue peut servir de dialogue (`openDialog:then:`) : `Dialog title:body:` avec `addButton:value:` pour composer le sien.

## Long file operations

File work that can take long (copying, moving or deleting trees, searching, extracting) is not a `ToolJob` nor a loop in the application's process: submit a **job** to the domain's I/O manager. It runs in its own process with the authority of the submitter (vat, `FileAccess`), reports progress, can be paused and cancelled, asks the jobs panel on conflicts and errors, and goes into the undo history:

```smalltalk
job := IoCopyJob sources: selection into: folder.
job onConflict: #ask.                    "or #replace #skip #rename"
job when: [:event :j | event == #finished ifTrue: [self post: [self refresh]]].
IoManager default submit: job.
```

`IoManager default undo` undoes the last operation. An application that opens documents claims them with `Application class >> opensDocument: aPath` (the file manager then opens them with it). To write a new kind of job, see [files.md](files.md#for-developers-the-io-manager).

## Minuteries et notifications

```smalltalk
t := desktop every: 1000 do: [:timer | self tick].
t owner: window.                      "arrêtée à la fermeture de la fenêtre"
desktop after: 500 do: [self refresh].
desktop notify: 'Copie terminée' severity: #success ms: 3000.
```

Le bloc d'une minuterie s'exécute dans le processus de l'application de sa fenêtre (`owner:`), sinon
de l'application qui l'a créée.

Après chaque bloc qu'elle exécute, une application redessine ses fenêtres et le bureau recompose
l'écran. Pour une minuterie qui, le plus souvent, ne change rien (sondage, animation), la rendre
**discrète** : `(desktop every: 1000 do: [...]) quiet; owner: window`. Ses fenêtres ne sont alors
redessinées que si le bloc a marqué une vue (`invalidate`) ou demandé un dessin complet : il doit
donc appeler `invalidate` sur ce qu'il change. `Application>>postQuiet:` fait de même pour un bloc
posté. Au repos, un bureau dont les minuteries sont discrètes ne consomme rien ; mieux encore,
remplacer un sondage par une notification (exemple : `ChatServer>>onChange:` pour l'application
Forum).

## Styles

Les attributs viennent du thème, par genre de vue et par état : `Theme current styleFor: #button state: #focus` (`Style` : `fg bg bold dim italic underline inverse border padding`). Une vue choisit son genre par `styleKind` et son état par `styleState` (`#normal`, `#focus`, `#hover`, `#disabled`).

## Processus : une application, un processus

Quand le bureau tourne, **chaque application a son propre processus** (priorité 5) : ses touches,
ses actions, ses clics, ses dialogues et ses minuteries y sont exécutés, l'un après l'autre, et ses
fenêtres y sont dessinées (chacune dans son tampon). Le **bureau** (le compositeur, priorité 6) ne
fait que lire les événements, gérer les fenêtres, les menus du bureau et la barre d'état, et
composer l'écran : une application lente ou bloquée ne fige qu'elle-même. Au-delà de 3 s sans
répondre, son titre l'indique, Ctrl-C l'interrompt et son clic droit propose de la fermer de force.

Règles :

- **Seule l'application touche à ses vues.** Depuis un autre processus (calcul, client réseau…),
  passer par elle : `self post: [ … ]` (sans attendre) ou `self sync: [ … ]` (en attendant la
  valeur). `desktop defer:` / `desktop sync:` font de même pour l'application du processus appelant
  (un calcul lancé par une application lui appartient).
- **Un calcul long** passe par `ToolJob run: [ … ] in: desktop then: [:résultat | … ]` (priorité
  4) : l'application reste libre, Ctrl-C l'interrompt, et le bloc `then:` revient dans
  l'application.
- **Ouvrir un outil depuis du code** : `MonOutil runNew: [:app | app openIn: desktop …] in: desktop`
  crée l'outil, le rattache au bureau et exécute le bloc dans **son** processus (ce qu'il charge et
  les calculs qu'il lance lui appartiennent).
- `desktop isUIProcess` : vrai dans le compositeur et dans le processus d'une application ;
  `Application current` : l'application du processus courant.
- Sans bureau qui tourne (tests sur `Desktop on: aScreen`), il n'y a pas de processus : tout est
  exécuté tout de suite, dans l'ordre.

La préemption n'a jamais lieu dans une primitive. Les primitives qui pouvaient durer longtemps sont
donc bornées : grands entiers (multiplication, division, écriture, lecture : au-delà d'une taille,
le code Smalltalk de repli enchaîne des appels courts), `Smalltalk gc` (collecte par tranches), copies
et ops système (leur travail compte dans le temps virtuel et raccourcit la tranche). Un calcul de
priorité 4 qui fait ces opérations laisse passer l'application et le compositeur en quelques ms. La
section « Primitives les plus longues » du profileur (`Alt-P`) montre ce qui reste d'un bloc.

Les touches tapées d'avance restent dans l'ordre : tant que l'application occupée n'a pas fini (une
fenêtre qu'elle ouvre comprise), les suivantes l'attendent, puis vont à la fenêtre alors active.
Seuls les gestes du bureau (ses raccourcis, la barre du haut, les cadres, une autre fenêtre)
passent devant une application qui ne répond plus.

## Dans un vat léger

Une application peut tourner dans un **vat léger** à elle (voir [vats](vats.md)) : son processus, et
tout processus qu'elle crée, en font partie.

```smalltalk
Notes placement: #vat.                 "#host par défaut ; Application placement: #vat pour toutes"
Notes class >> defaultPlacement [ ^#vat ]  "ou dans la classe (un réglage placement: l'emporte)"
Notes class >> vatKinds [ ^#(#system) ]   "genres de capacité accordés (Capability kindNames)"
```

Le placement est un préréglage de domaine ([domaines.md](domaines.md)) : `#host`, ou `#vat`, qui
s'écrit aussi `#hostCode` (du code de l'hôte dans un vat léger sans table de symboles) ; un
`DomainSpec` de ces deux préréglages est accepté (`MyApp placement: DomainSpec hostCode`), et
`MyApp domainPreset` rend le préréglage.

Un outil du système vivant placé dans un vat (`Browser placement: #vat`) reçoit de l'hôte, au
rattachement (`prepareForVat:`), ce qu'il lui faut : le Browser, un `LiveEnvironment` qui garde
une capacité — complet, ou en lecture seule (`Browser readOnlyInVat: true` : compiler, définir,
supprimer, ranger refusés, « Refusé : read-only environment » dans la barre d'état).

Le Workspace a un **bac à sable** (action « Bac à sable », `Workspace sandboxIn: desktop`) : ses
évaluations (Print it, Do it) sont compilées contre la vue d'un vat léger à la fenêtre et y
tournent — pas de globales du système à écrire, ni fichiers, ni classes ; la valeur est affichée
dans le vat. Placé dans un vat (`Workspace placement: #vat`), il y est par défaut ; l'action
« Hôte : évaluer avec ses droits… », confirmée, rend à la fenêtre l'évaluation dans le système.

L'inspecteur lit et écrit l'objet par un miroir (`LiveObjectMirror`) ; action « Changer la valeur
du champ… » (expression évaluée avec `self` = l'objet). En lecture seule (`Inspector readOnly:
true`, ou placé dans un vat sans `Inspector readOnly: false`), écrire et évaluer sont refusés ;
placé dans un vat en écriture, ses évaluations passent par une capacité prise dans l'hôte.

Placées dans un vat par défaut : la galerie des composants, l'outil de la base objet, l'historique
des évaluations, la discussion et l'agenda (l'éditeur de texte est dans sa VM : section suivante). Restent dans l'hôte les outils du
système vivant (Workspace, Browser, inspecteur, débogueur, shell, plans, recette, conteneurs…), le
serveur de discussion et l'assistant.

- les primitives d'autorité lui sont refusées (fichiers, réseau, globales du système, compilation,
  tout le tas…), sauf les genres de `vatKinds`, accordés à chaque bloc de sa file et aux calculs
  qu'elle lance par `ToolJob` (`Application granted: [ … ]` pour un processus à elle) ;
- **fichiers, programmes, réseau** : un accès (`FileAccess`) borné par la classe —
  `vatFiles` (racines : `'~/notes'` inscriptible, ou `#('/data' false)` en lecture), `vatExec`
  (programmes), `vatNetwork` (`#any` ou `#('hôte:port')`) — plus les fichiers et répertoires que
  l'utilisateur choisit dans un **dialogue des fichiers** du bureau (`chooseFile:…`,
  `chooseNewFile:…`, `chooseDirectory:…`) : le dialogue lit les répertoires lui-même (powerbox) et
  accorde le chemin choisi (lecture et écriture), mémorisé pour la classe (`grantedPaths`,
  `revokePath:`, `revokeAllPaths`) ; un refus est une `FileError` « Operation not permitted » ;
- celui qui l'ouvre sur un fichier ou un serveur le lui accorde :
  `self runNew: [:app | …] in: aDesktop granting: [:app :cap | app grantPath: p by: cap]`
  (`grantNetwork: 'hôte:port' by:`) — il faut une capacité `#system` (la racine de l'hôte, celle du
  dialogue), jamais l'application elle-même ;
- son vat est un vat **pour du code de l'hôte** (`Vat forHostCode:`) : ni vue ni table de symboles
  (`asSymbol` y rend les symboles de l'hôte), pas d'`evaluate:` ;
- la base objet y marche (la session remplace ses stubs sous sa propre capacité) ;
- presse-papiers et réveil du compositeur marchent (le bureau sert ses propres capacités) ;
- quotas du vat : `vatMaxProcesses` (100), `vatMaxMemory` (nil : sans limite) ;
- quand elle se termine, son vat est arrêté (avec les processus qu'elle a créés) et sa capacité
  révoquée ; une erreur non rattrapée d'un de ses processus va dans la barre d'état ;
- son code reste du code de l'hôte : le vat borne ses erreurs, pas une malveillance (le code non
  fiable se compile pour un vat) ;
- ne pas ranger de cache dans `Smalltalk` (`Smalltalk at: #X put:` y est refusé) : une variable
  de classe ;
- `Vat denialsDuring: [ … ]` dit ce qui lui est refusé.

L'application **Isolation des applications** (menu des applications, `GrantsTool`) montre le
placement de chaque application (`[hôte]` / `[vat]` / `[VM]`, Espace le change pour les lancements suivants)
et les chemins accordés par le dialogue des fichiers (Suppr les retire).

Outils de développement placés dans un vat : le Browser y prend son environnement de l'hôte
(`LiveEnvironment`, lecture seule avec `Browser readOnlyInVat: true`), le Workspace y évalue en bac
à sable (vat léger neuf) sauf si l'utilisateur lui rend les droits de l'hôte, l'inspecteur y est en
lecture seule (`Inspector readOnly: false`), le débogueur redémarre un cadre par un `ContextMirror`
(vérifié avant de dérouler la pile).

Navigation dans le code (Ctrl-B, Ctrl-M, Ctrl-N depuis un texte) : elle passe par
`Application>>codeEnvironment` (celui du Browser, des miroirs d'une liste de méthodes ; dans un vat,
par défaut, un environnement en lecture seule que l'hôte a pris au chargement). Une liste de
méthodes ouverte en lecture seule refuse de compiler (message dans la barre d'état).

Processus d'un vat : dans l'outil des vats, `p` ouvre « Processus d'un vat », placé dans son propre
vat, qui ne reçoit que les `ProcessMirror` bornés au vat choisi (processus, cadres, source,
variables ; `s` suspendre, `r` reprendre, `t` terminer, `i` interrompre, `g` relire).

### Extensions dans un vat

`~/.st/extensions/vat/*.st` : chaque fichier est un module (définitions et extensions de classes,
pas d'`Eval`) instancié par `st` dans le vat léger « extensions » (`VatExtensions`). Sa vue est la vue
standard plus `Bureau`, une facette du bureau (`DesktopFacet` : `message:` dans la barre d'état,
`show:title:` ouvre le texte dans un éditeur ; textes seulement, révocable). Une classe qui répond à
`startExtension` (côté classe) est démarrée dans un tour du vat. Un nom que la vue ne donne pas
(`Fs`, `Smalltalk`…) arrête le démarrage avec une `LinkError`.

```smalltalk
Object subclass: Rappel [
  Rappel class >> startExtension [ Bureau message: 'extension chargée' ]
]
```

## Dans sa VM

Un vat léger borne l'autorité d'une application, pas ses pannes : un tas plein ou une erreur fatale
du runtime y arrête toute la session. Placée **dans sa VM** (`#vm`), une application tourne dans une
VM enfant à elle : son tas, ses pannes, ses fichiers.

```smalltalk
MonApp placement: #vm.            "ou DomainSpec container"
MonApp launchIn: Desktop current. "lanceur, menus : une VM neuve (≈ 130 ms, 36 Mo)"
TextEditor openIn: Desktop current file: '/notes/a.txt'.   "sur un document, accordé"
```

Placé dans sa VM par défaut : l'éditeur de texte (`TextEditor defaultPlacement`). Les autres
applications isolées ont besoin du réseau (discussion), de la base objet (historique, outil de la
base, agenda) ou sont des outils ouverts sur un objet du système : elles restent dans un vat léger.

- La fenêtre s'ouvre tout de suite ; ce qu'on y tape avant que la VM ait démarré est rejoué
  ensuite. Le bureau qui ne tourne pas (tests, `Desktop on:`) lance tout dans l'hôte, dans un vat
  léger, sauf `hostsVms: true`.
- Lancée par `launchIn:` (lanceur, menus, `Desktop>>launch:`) ou sur un document
  (`Application>>openDocument:`, à redéfinir : l'éditeur ouvre le fichier). Ouverte autrement
  (`runNew:` et un bloc à exécuter dans l'application), elle tourne dans l'hôte.
- L'hôte n'en voit que des fenêtres (`RemoteWindow`) : l'enfant dessine tout et n'envoie que les
  rangées modifiées. Les touches, la souris et le collage partent sans attendre ; une application
  qui tarde est marquée « ne répond pas » comme une autre.
- Ce qu'elle demande au bureau s'ouvre dans l'hôte : invites de la barre du bas, menus, menu
  contextuel, dialogue des fichiers. Ses actions (menus de la barre, palette, pied de page,
  raccourcis) sont celles de sa classe, annoncées par l'enfant. Le presse-papiers est celui de
  l'hôte.
- Fichiers : les mêmes déclarations que dans un vat léger (`vatFiles`, chemins choisis dans le
  dialogue des fichiers, mémorisés pour la classe). Réseau, programmes et conteneurs lui sont
  refusés ; la base objet ne s'ouvre pas depuis deux VM : ces applications restent dans un vat léger.
- Sa sortie (Transcript) est gardée par l'application (`RemoteApplication>>output`).
- Si sa VM meurt (erreur fatale du runtime, tas plein, même une panique de la VM elle-même), sa
  fenêtre principale reste, « Application arrêtée » avec la raison : `r` la relance (même
  document), une autre touche la ferme. Le reste du bureau continue.
- Si elle ne répond plus, Ctrl-C (ou « Interrompre » du clic droit) arrête sa VM : un événement en
  cours dans l'enfant ne s'interrompt pas. Fenêtre « Application arrêtée : interrompue », `r` la
  relance ; ce qui n'était pas enregistré est perdu.
- L'outil **Isolation des applications** fait passer une application de l'hôte à un vat léger puis
  à sa VM (Espace).
- `RemoteApplication launch: #MaClasse in: unBureau` la lance sans changer son placement.

## Tester une application

Un bureau sans terminal se crée sur un écran en mémoire, puis on lui envoie des événements :

```smalltalk
s := Screen width: 100 height: 30.
d := Desktop on: s.
app := d launch: Notes.
d handleEvent: (Key withCtrl: $l value).
d handleEvent: (Key function: 9).         "F9 : premier menu"
d draw.
(s lines anySatisfy: [:l | (l indexOfSubstring: 'Effacer') > 0]) printNl.
```

Les tests `tests/stl/93-apps.st`, `93-menubar.st`, `93-dialogs.st` et `99-zgallery.st` en sont des exemples (harnais : `STL_ONLY=nom cargo test --test smalltalk smalltalk_programs`).

## Pièges

- Un bloc créé dans un `1 to: n do: [:i | …]` (boucle inlinée) partage la variable `i` avec les autres tours : pour des actions numérotées, écrire `(1 to: n) do: [:i | …]`.
- Dans une cascade, `(act value: …) shortcutText: '…'` : sans parenthèses, le message va au receveur de la cascade.
- Les sélecteurs d'instance d'`Application` (`appName`, `appState`, `isAppRunning`, `desktop`, `windows`, `actions`, `keymap`, `quit`, `start`, `post:`, `sync:`, `process`, `interrupt`…) ne doivent pas être redéfinis avec un autre sens.
- Ne pas modifier les vues d'une autre application directement : son processus ne saura pas qu'il
  faut redessiner (passer par son `sync:`).
