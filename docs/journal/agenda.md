# Agenda objet (épique #202)

L'application Agenda, qui ne montrait que les tâches des plans, devient un agenda : calendriers
d'événements écrits en Smalltalk, récurrences, vues Mois / Heures / Jour / À venir, rappels,
iCalendar, partage par une session répliquée, en console et dans l'IHM native. Heures et durées :
`st/kernel/86-datetime.st` (`Duration`, `Time`, `DateTime`) ; modèle : `99-calendar.st`
(`Recurrence`, `CalendarEvent`, `CalendarOccurrence`, `EventCalendar`, `CalendarReader`) ;
réunion avec les tâches et rappels : `99-planner.st` (`TaskOccurrence`, `Planner`, `Reminders`) ;
vue : `99-plannerview.st` (`PlannerView`) ; application : `99-plannertool.st` (extensions
d'`AgendaTool` et d'`AgendaCommand`, `99-outlineviews.st` garde la classe) ; échanges :
`99-calendarics.st` (`ICalendar`, `PlannerHtml`) ; partage : `99-calendarshared.st`. Tests :
`tests/sunit/datetime.st` (19), `tests/sunit/calendar.st` (64), `tests/stl/99-sharedcalendar.st` ;
banc : `bench/calendar.st` ; fuzz : cibles `calendar` et `ics`. Guide : `docs/agenda.md`.

## Étape 0 (#192) : inventaire et choix

- Ce qui existait : `Date` (jours depuis 1970, `86-date.st`), l'heure murale par `Fs wallClock`
  (secondes UTC, microsecondes, décalage), l'Agenda des tâches (`99-outlineviews.st`, initiale A) et
  un widget `Calendar` (`92-wxdata.st`, choix d'une date) : le modèle s'appelle donc
  `EventCalendar`.
- **Pas de fuseaux nommés ni d'heure d'été** : un instant est une heure locale et un décalage fixe ;
  la base des fuseaux (tzdata) serait une donnée de plus à suivre, et le décalage suffit à
  échanger avec iCalendar (en UTC). Un décalage autre que le local est gardé tel quel dans le DSL.
- **Calendriers en fichiers DSL** (`~/.st/agenda/*.st`), comme les présentations, **relus sans rien
  exécuter** : il n'y a aucun code dans un calendrier, donc rien à enfermer (pas de conteneur).
- On garde le nom et l'initiale de l'Agenda : les vues du calendrier s'ajoutent à celles des tâches
  (5 à 8), et l'Agenda s'ouvre sur le Mois quand des calendriers existent.

## Étapes 1 à 3 (#193-#195) : heures, modèle, DSL

- `Duration` (secondes ; `90 minutes`, `fromString:` lit `'1h30'`, `'45 min'`, `'2 j'`…),
  `Time` (secondes depuis minuit), `DateTime` (secondes locales et décalage ; comparaisons sur
  l'instant UTC ; `fromString:` lit date, `T` ou espace, heure, `Z` ou `±HH:MM`).
  `DateTime class>>wallClock` est le seul accès à l'heure murale (cliquet des services).
- `Recurrence` : fréquence, intervalle (1 à 1000), jours de la semaine (hebdomadaire), fin, nombre
  (au plus 100 000), exceptions (au plus 1000, comptées dans le nombre) ; sans `count:`, le calcul
  saute directement à la première période utile ; au plus 200 000 tours par requête.
- `EventCalendar` : constructeurs du DSL, requêtes triées, annulation par instantanés (200),
  `onChange:`. `CalendarReader` n'applique que les messages des listes `calendarBuilders` et
  `eventBuilders` sur des littéraux (`StParser`), borne son travail (100 000 nœuds, profondeur 32)
  et ne lève que `CalendarError`, préfixée de la ligne.
- `String>>printString` ne double pas les apostrophes : les écritures passent par `quotedLiteral` ;
  un symbole non ASCII s'écrit `#'…'` (le parseur ne lit pas `#équipe`).

## Étapes 4 à 6 (#196-#198) : tâches, vues, application

- `Planner` réunit les calendriers montrés et les échéances des tâches ouvertes des plans
  (`TaskOccurrence`, rouge si en retard ; une tâche en retard apparaît aussi aujourd'hui).
- `PlannerView` : Mois (`+n` quand un jour déborde), Heures et Jour (couloirs des événements
  simultanés, deux rangées par heure si la hauteur le permet), À venir ; occurrences de la période
  en cache, rangées par jour une fois par période.
- `AgendaTool` : formulaire d'un événement, déplacements et durées au clavier, annulation à travers
  les calendriers (journal des calendriers modifiés), recherche, menu Calendriers, enregistrement
  à chaque modification. Commande `agenda calendars | events | on: | add:at:for:`.

## Étape 7 (#199) : rappels

`Reminders` (pur, testé avec une horloge donnée) rend une fois chaque occurrence dont l'heure du
rappel est passée depuis la dernière vérification, et les reports échus. Son horloge part de l'heure
murale lue à la création et avance par `Delay millisecondClock` : sous MemFs (heure murale fixe),
elle suit l'horloge virtuelle. Un minuteur du bureau (`every:do:`, `owner:` la fenêtre) vérifie
toutes les 30 s tant que l'Agenda est ouvert : notification et dialogue « Reporter (5 min) /
Ignorer ». Pas de processus de fond hors de l'application (choix : un rappel n'a de sens que si le
bureau tourne, et l'Agenda ouvert suffit ; documenté dans le guide).

## Étape 8 (#200) : iCalendar, HTML, IHM native

- `ICalendar` écrit et lit un sous-ensemble de la RFC 5545 (voir le guide). Texte non fiable :
  lignes dépliées, chaque nombre borné par sa taille, au plus 16 composants imbriqués, 1000
  exceptions par événement ; toute autre erreur devient `CalendarError`. Les chaînes sont des
  octets UTF-8 : le repli à 75 octets ne coupe jamais un caractère.
- `PlannerHtml month:of:` : page autonome d'un mois, textes échappés.
- Décoration `#eventblock` (`PixelLook`) pour les blocs de la vue Heures, notée seulement sous
  `c isDecorating` ; données `{titre. heure. couleur. choisi}` vérifiées ; couleur prise dans la
  palette du thème (`cellColors:`), comme en cellules.
- Cible de fuzz `ics` : un texte lu ne lève que `CalendarError`, un calendrier lu s'écrit et se
  relit en la même écriture. Campagne de 90 s : 517 exécutions, aucun constat. Cible `calendar`
  (DSL) : 60 s, 970 exécutions, aucun constat.

## Étape 9 (#201) : partage, banc

- `SharedCalendarModel` (réplique) ne tient que le texte (1 Mo au plus) et une version ; une
  écriture porte la version sur laquelle elle a été faite, refusée si une autre est passée
  (`#conflict` : l'auteur reprend le texte de la salle). `SharedCalendarLink` (hôte) relit le texte
  par `CalendarReader` et remplace les événements du calendrier dans le processus de l'application ;
  un changement reçu entre dans l'annulation. Le lanceur des sessions a un genre `a` (« agenda »).
- `bench/calendar.st` (100 unités : un calendrier de 100 événements dont 20 récurrents écrit, relu,
  ses occurrences d'une année, mois et semaine de douze mois rendus, deux fois) : 24,1 M par unité.
  La première version faisait 65,9 M : le tri recalculait la clé de chaque occurrence (deux
  allocations, un jour et une heure) à chaque comparaison, chaque case du mois filtrait toutes les
  occurrences de la période, et chaque case lisait `Date today` (un appel système). Clé, jour et
  dernier jour sont calculés une fois par occurrence, les occurrences rangées par jour une fois par
  période, et aujourd'hui lu une fois par dessin (−63 %). Bancs `desktop` et `decorations`
  inchangés.

## CI

- Le modèle des conteneurs (`World class>>template`, noyau refait depuis ses sources) passe de 16 à
  24 Mo : le noyau seul en occupait déjà 15,4 Mo sur master (91 %, alerte de mémoire basse au niveau
  2), l'agenda ajoute 0,33 Mo ; `99-world-lispmem` mourait alors de « tas plein » au lieu du quota
  de mémoire Lisp. Avec 24 Mo, un conteneur démarré est au niveau 0 et son démarrage fait trois fois
  moins de travail de GC (205 M d'instructions au lieu de 600 M).
- `88-imagecommand` : l'éditeur d'image (tout le graphe de l'image en objets) est rendu avant la
  migration, qui en relit un autre ; sinon le harnais (64 Mo) est plein.
- `92-xdata` : les sous-classes de `Magnitude` comptent `DateTime`, `Duration` et `Time`.

## Cliquets

`#serviceMethods` 782 → 785 : `DateTime class>>wallClock` (heure murale), `EventCalendar class>>fs`
(fichiers des calendriers), `AgendaTool>>askShare:` (Platform, adresse du réflecteur). Les listes du
lecteur sont des méthodes qui rendent des littéraux.
