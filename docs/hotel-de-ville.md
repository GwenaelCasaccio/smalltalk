# City Hall (Hôtel de Ville)

A game of political, administrative and financial management of a town, played on the desktop
(console or native GUI). You are the mayor: you decide, delegate, negotiate and finance. The map is
not the point: the town is a set of districts, population groups, services and named people.
Epic #734; history and measurements in [journal/hotel-de-ville.md](journal/hotel-de-ville.md).

## Playing

- Desktop: menu **Applications → Jeux → Hôtel de Ville** (English UI: *Games → City Hall*), or the
  shell command `cityhall`.
- The window lists the screens on the left; the right side shows the chosen screen. Enter on a
  line acts on it.

| Screen | Content | Enter does |
|---|---|---|
| Mayor's desk | date, population, pupils, cash, approval, signature book, budget and council status, the town clerk's tip, what people say | — |
| Signature book | open dossiers: title, brief, options `a)`, `b)`…, deadline and default | choose an option by its letter |
| Budget | operating section (revenue and expense lines), gross and net savings, golden rule, debt, years to repay, cash, works in progress, tax rates, past accounts | change a tax rate (in %) or a spending line (euros a year) |
| Council | the 15 members: role, majority or opposition, hamlet, relation to you, pet topic; forecast of the budget vote | — |
| Indicators | what you know of population, pupils, cash, approval and roads: value, range, source, week measured and received; your sources and what you caught them at; what is said at the café (in a small town: the general manager's monthly notes) | order an audit of the indicator |
| Map | the districts drawn as a map coloured by a layer (approval, roads, housing prices, vacancy, neighbourhood councils), hatched where what you know is uncertain or older than eight weeks; each district with its value (`?` when uncertain); the council chamber as a hemicycle; the approval readings with their uncertainty band. After the game the map and the chart show the truth | on the title: next layer; on the drawing: open it in a window (pixels in the native GUI, Braille at the terminal); on a district: its homes, prices and vacancy |
| Town | tier and population, zoning plan, social housing and the quota, the local paper's line and headlines | revise the zoning plan, order social housing |
| Economy | metropolis: the council (member towns, barons, support, paralysis), directives, agencies, the centre's share, rent control, strategy, a crisis; mid-size town: the credit rating and its margin, debt capacity and the finance alert, jobs and unemployment, the six sectors, housing by district (homes, price index, vacancy), the staff level and absenteeism, delegated services, the next visit of the audit chamber; large city: the satellites (director, reported quality, subsidy, debt) and the consolidated debt, the neighbourhood councils' mood, the tram | set the staff level, appoint a satellite's director, consult a council, steer the tram |
| Country and world | the government and whether it is your party, national opinion and the next elections, the economic cycle, growth, inflation, unemployment, the policy rate and the rate of new loans, energy, the version of the country's rules, the mayors' association, bills and laws with their stage, the forced grouping (deal, competences, neighbours and what each thinks of it); the world: climate, sanctions, commodity prices, the town's resources (state, jobs, price, the announced end of a mine) and the reconversion | lobby on a bill, join or leave the association, add or remove a partner, change seats or competences, choose a reconversion |
| Politics | the council with each member's price, the coalition, the campaign and its lists, your promises, interest groups, the climate in town, known affairs, opinions by group and topic | pay a price, promise, merge with a list, answer an affair |
| Org chart | the posts under the mayor, as a tree: holder, status, load, competence as you judge it, delegations; the union section; the legal number of cabinet collaborators | recruit on a vacant post, delegate on a held one, negotiate, appoint a collaborator |
| Replay | after the game: readings that were notably wrong, false rumours, what was hidden and how you learnt it | — |

| Key or menu | Action |
|---|---|
| Ctrl-N (Partie → Semaine suivante) | play one week |
| Ctrl-M (Partie → Quatre semaines) | play four weeks |
| Ctrl-S (Partie → Enregistrer…) | save the game in a directory (one ObjectDB) |
| Partie → Ouvrir… / Nouvelle partie | open a saved game / start again |
| Partie → Bourg : nouvelle partie | start in Val-de-Serre, a commuter town of 1 950 inhabitants |
| Partie → Ville moyenne : nouvelle partie | start in Sainte-Claire, a mid-size town of 28 000 inhabitants |
| Partie → Grande ville : nouvelle partie | start in Fonderange, an industrial city of 60 000 inhabitants with its satellites and the tram project |
| Partie → Mine : nouvelle partie | start in Cuivreville, a mine town of 22 000 inhabitants whose copper price falls the second year |
| Partie → Présidence de métropole : nouvelle partie | preside over the metropolis of Val-d'Orne: 690 000 inhabitants, 48 member towns, four barons |
| Partie → Arrière : nouvelle partie (guerre, option explicite)… | the home-front town of Bréval-sur-Loue in a country at war; asks you to type *oui* first, since it plays war and an authoritarian regime in full |
| Outils → Plan de la ville (dessin) | the map in its own window |
| Outils → Budget dans le tableur | this year's operating section in a new spreadsheet |
| Outils → Cahier du programme (plan) | your promises as an outline |
| Outils → Agenda (iCalendar)… | deadlines, the budget vote and the election written as an `.ics` file |
| Outils → Exporter le plan en SVG… | the map as an SVG file |
| Outils → Demander au directeur de cabinet… | ask the adviser a question: a scripted line, or the language model's answer when it is enabled |
| Outils → Modèle de langue des conseillers (activer ou non) | off by default; on, questions go to the local Claude CLI (saved in the preference `cityhall-settings`) |
| Outils → Installer une extension (nouvelle partie)… | read a mod (JSON) and start a new game of the same scenario and seed with it |
| Mairie → Voter le budget | put this year's budget to the council |
| Mairie → Emprunter… | borrow: amount and years (the council votes) |
| Mairie → Recruter… | fill a vacant post: contract (at once, 15 % dearer) or titular (after a competition) |
| Mairie → Déléguer… | give a post the dossiers of a topic (or all), with an instruction |
| Mairie → Licencier… | dismiss: a contract agent (three months' pay) or a collaborator at once; a titular only for a known fault, after a 26-week procedure |
| Mairie → Négocier avec le syndicat… | answer the union's yearly demand with a pay rise (percent) |
| Mairie → Plan d'urbanisme… | small town: open land for building or protect it (council vote, 3 years, 2 slots) |
| Mairie → Commander des logements sociaux… | small town: 10 to 300 homes at 1 500 € each, delivered in two years (council vote) |
| Mairie → Fixer les effectifs… | mid-size town: staff level, 70 to 130 % of the needs |
| Mairie → Tramway… | large city: launch the tram (council vote), provide a 10 % contingency, or abandon it (2 slots) |
| Mairie → Quartiers : consulter un conseil… | large city: consult a district's neighbourhood council (1 slot) |
| Mairie → Satellites : nommer un directeur… | large city: a professional or a loyal friend at the head of a satellite |
| Mairie → Métropole : directives… | metropolis: cautious, balanced or bold handling of a topic's files (1 slot) |
| Mairie → Investissements : part de la ville-centre… | metropolis: the centre's share of investment, 0 to 100 % (council vote, 2 slots) |
| Mairie → Urbanisme : encadrer les loyers (ou non) | metropolis: rent control on or off (council vote, 2 slots) |
| Mairie → Attractivité ou quartiers… | metropolis: balanced, international attractiveness or the neighbourhoods (2 slots) |
| Mairie → Barons : accord avec un maire… | metropolis: an equipment of 2 M€ in a member town for its support (1 slot) |
| Mairie → Gérer la crise (cellule de crise) | metropolis: take a crisis in hand, 200 k€ (3 slots) |
| Politique → Promettre… | during the campaign: promise to act on a topic (up to 8) |
| Politique → Fusionner avec une liste… | between the rounds: absorb a list above 5 % |
| Politique → Négocier avec un élu… | pay a councillor's price: a delegation, or an equipment in his district (30 k€) |
| Politique → Répondre à une affaire… | deny, minimise, blame a member of staff, take responsibility, counter-attack |
| Politique → Conférence de presse… | set the paper's topic of the week (2 slots) |
| Politique → Mettre sous protection… | protect a witness of an investigation (20 k€) |
| Terrain → Rencontrer un groupe… | hear one population group (2 slots) |
| Terrain → Visiter un hameau… | see the roads for yourself (3 slots) |
| Terrain → Commander un audit… | the truth on an indicator in 6 weeks, for 3 000 € (1 slot) |
| Terrain → Sondage (15 k€) | mid-size town: the approval within 2 points, in 3 weeks |
| Pays → Faire pression sur une loi… | lobby on an announced bill or one in debate (2 slots); the association doubles it, a minister from the town triples it |
| Pays → Association des maires | join (dues of 0.10 € per inhabitant a year) or leave |
| Pays → Intercommunalité : partenaires… / Sièges proposés… / Compétences transférées… / Taux harmonisé… | shape the grouping the law requires |
| Pays → Proposer l'accord | the partners sign if the grouping is large enough and each of them accepts (2 slots) |
| Pays → Reconversion… | a town with a mine: an industrial zone, heritage tourism or keeping the mine open (2 slots, once) |
| Pays → Opposition, exil ou collaboration : votre position… | dark times only: your stance under the regime (2 slots); resigning ends the game |
| Pays → Guerre : accueillir des réfugiés… | dark times only: 0 to 5 000 people (1 slot) |
| Pays → Entretenir les abris (300 k€ par an) | dark times only, at war: fewer people flee when the front comes near |
| Pays → Justice transitionnelle : épuration ou amnistie… | during the transition: dismiss the disloyal agents of the old regime, or not (2 slots) |
| Pays → Dettes de l'ancien régime… | during the transition: honour or repudiate the loans taken under the regime (repudiating costs 3 points on new loans) |
| Pays → Manière de reconstruire… | after a ceasefire: rebuild as before (faster) or otherwise (slower, then leisure and living) |

## Rules of the village (step 1)

- **Time**: one turn is a week; 52 weeks a year; a term is 6 years (312 weeks). Economy and
  population move monthly, accounts close yearly.
- **Budget**: two sections. Operating revenue: property tax, second-homes tax, business tax
  (rate × base per inhabitant × population), the State grant (40 000 € + 190 € per inhabitant),
  school meals, hall rental, recurring revenue from decisions. Operating expenses: staff,
  maintenance, general charges, subsidies, intercommunal bodies, interest, recurring expenses.
  *Gross savings* = revenue − expenses; *golden rule*: they must cover the capital repaid.
- **Budget calendar**: rates change only before the yearly vote. Submit the budget before week 15.
  If you have not, the town clerk puts a continuation budget to the council at week 12; with no
  clerk, the prefect settles the budget at week 16 and raises the property tax by 10 %. A budget
  that breaks the golden rule is sent back. Two closed years in a row that break it put the town
  under State trusteeship: the game is lost.
- **Council**: each member votes by relation to you, majority or opposition, pet topic and a little
  chance. Options marked *(vote du conseil)*, loans and the budget need a majority.
- **Dossiers**: events arrive in the signature book with a deadline; an unanswered dossier takes its
  default option. Some options start works (paid week by week, stopped when cash runs out), add a
  yearly line for some years, move opinions, relations, services or population, or schedule a
  later dossier.
- **Population**: 8 segments × 5 age bands per district (the village and two hamlets). Opinions
  on 10 topics drift toward what the services and taxes justify; events move them at once.
  Migration follows how attractive the town is to each segment; births, deaths and ageing once a
  year.
- **Election**: in the last week of the term. Each adult group votes for your list in proportion
  to its approval; candidates are ranked by their list's score plus their own. You stay mayor if you
  keep your seat and a majority. Then the legacy report: finances, quality of life, cohesion,
  integrity and facilities (each out of 20), judged by four observers.
- **Staff**: a town clerk and four agents. Without a technician roads decay faster; without a clerk,
  nobody prepares the budget.

## Information and attention (step 2)

- **Attention**: 6 slots a week (8 with a competent cabinet collaborator). Deciding a dossier
  costs 1, the budget 2, a loan, hiring, delegating or dismissing 1, a meeting 2, a visit 3, an
  audit 1, negotiating 2; rates and spending lines are free. When the slots are spent, the rest
  waits: unanswered dossiers take their default.
- **Nothing is certain**: every figure comes from a source, late and with a range. The register
  (the clerk, every quarter, 4 weeks late), the teacher (pupils, monthly, a little optimistic),
  the accounts (the clerk), the café (your approval, every week, with a mood of its own), the
  technician's report (the roads). The census gives the exact population once a year.
- **Reports go up the chain**: a report passes through every post above its author. A disloyal
  link hides bad news (it repeats the last good figure); an incompetent one widens the range. With
  nobody in the reporting post there is no report.
- **Sources earn a reputation**: an exact reading (census, audit, your visit) checks the last word
  of the other sources on that indicator; the indicators screen then says "reliable", or
  "optimistic by 3".
- **Rumours**: the café says a topic is going badly; about a third of it is wrong.
- **Replay**: at the end of the game, the replay screen shows what was notably wrong (the truth
  outside the range by more than a set gap), the false rumours and the hidden facts.

## The org chart (step 3)

- **Posts** are held by people with a competence, a loyalty, an ambition and an integrity. You
  see the competence as the hiring showed it (solid, average, weak), never the loyalty: you learn it
  when they are caught.
- **Load**: a base per post, plus 15 % per delegated dossier waiting and 20 % per vacant post below.
  Above 100 % the union grows bitter.
- **Delegation**: a post takes the dossiers of a topic (or all) with an instruction: *cost first*,
  *no waves*, *whatever it takes before the election*. It comes into force after 4 weeks (8 when
  the staff is angry). The delegate decides without costing you attention, a week or two after the
  dossier opens; an incompetent one may choose badly; a disloyal one buries the dossier and lets
  it expire.
- **Hiring**: a *titular* comes after a 12-week competition, is always a professional and cannot
  be dismissed without a fault you know of (then a 26-week procedure); a *contract* agent comes at
  once, costs 15 % more and may leave for a better contract; a *cabinet* collaborator is appointed
  freely, one per 20 000 inhabitants started, and leaves with the term.
- **A friend or a professional**: on a contract or in the cabinet you may appoint someone you
  trust: loyal, less competent, and people talk of favouritism.
- **Hidden drifts**: when a disloyal reporter hides a decaying indicator, the fact is recorded
  hidden. It breaks out by itself after 26 weeks (a scandal, opinion falls), or sooner and more
  quietly when you visit or order an audit. The person is then known to have hidden things.
- **The union**: the staff's section asks for a rise in week 40; answer by week 44 (at least half
  the demand, or it is an insult). Ignored, the staff grows bitter, then strikes for two weeks:
  canteen closed, streets not cleaned.

## The small town (step 4)

- **Tiers** are strategy objects (`CityTier`): a village up to 2 000 inhabitants, a small town
  (*bourg*) above. The population is checked each month; the town goes back to a village under
  1 800, so it does not flip back and forth.
- **Crossing 2 000** opens a dossier: hire a professional general manager (DGS), promote the town
  clerk, appoint someone you trust, or wait. The town hall gets three departments (administration,
  technical services, childhood and local life), each with a head; the staff moves under them.
- **The manager's notes** replace the café: once a month he sums up what he knows, the dossiers
  waiting and the staff's mood. A disloyal manager leaves out the bad figures and the angry staff.
  Attention grows to 10 slots a week.
- **Zoning plan**: open land for building (more young households, property base +5 %, the
  wealthy retirees grumble) or protect it (quality of life, fewer newcomers); three years of
  procedure.
- **Social housing**: from 3 500 inhabitants, 20 % of the households must have a social home, or
  the town pays 400 € a year per missing home. Homes ordered now are delivered in two years.
- **The local paper** (*L'Écho du canton*) writes every week on one of the three topics that go
  worst; its readers think a little better or worse of it depending on its tone.
- **50 events**: 30 of the small town's own (municipal police, a supermarket extension, a housing
  estate on farmland, the nursery, the station car park, the manager and the first deputy at odds…)
  and 20 shared with the village.

## The mid-size town and the local economy (step 6)

- **The mid-size town** (*ville moyenne*) starts at 10 000 inhabitants (back to a small town under
  9 000). The hall gets three deputy managers (resources, technical services, population) over ten
  directions, and a head of the mayor's office. The finance, works and education directions report
  every quarter, late, through their chain (a disloyal link still hides bad news). Attention grows
  to 14 slots. A commissioned poll gives the approval within 2 points in 3 weeks.
- **Economy** (`CityEconomy`), from the mid-size town on:
  - six sectors (town-centre shops, out-of-town retail, crafts and building, industry, services,
    tourism) whose health follows the business tax, roads, cleanliness, safety, leisure, building
    permits and the national economy; their jobs make the business base and unemployment;
  - housing by district: homes, a price index and vacancy. Permits add homes (1 % a year, 3 % with
    land open for building, 0.3 % when it is protected); vacancy follows what is built against the
    pressure of demand; prices follow vacancy, and the property base follows prices;
  - migration by segment: dear housing pushes modest households out and draws the wealthy in; a
    property tax above 25 % drives out the mobile; new homes bring families; unemployment makes
    people leave;
  - the staff as a whole: a level below the needs raises the load, then absenteeism, and the
    services slip; pupils beyond the school seats bring prefabricated classrooms.
- **Public procurement**: works in a mid-size town go through a tender, 3 to 9 months more.
- **Delegated services**: the pool can be run directly (900 k€ a year), by a local public company
  (750 k€, seen as it is) or by a 12-year concession (600 k€, whose real quality slips faster than
  people see).
- **The regional audit chamber** visits about every five years: a fair, critical or severe report
  on the debt capacity and the delegated services; it sets the perceived quality back to the truth
  and makes hidden affairs likelier to come out.
- **Credit rating**, once a year from the debt capacity: AAA to B, a margin of 30 to 250 basis
  points over the national rate on new loans. Loans are fixed, variable (the national rate plus the
  margin, revised) or structured (a low rate for three years, then indexed on a currency). The
  finance alert: watched above 10 years of savings to repay the debt, alert above 12, red above 15.
- **Sainte-Claire**, the mid-size scenario: 28 000 inhabitants in six districts, 35 seats, 480
  agents, a debt of 24 M€, a country that moves (step 7).
- **The loops** of the plan are built in: the town centre (clean and busy streets draw shops and
  raise prices, which push modest households out), the tax spiral, debt and rating, densification
  (homes, families, pupils, prefabricated classrooms), organisation (staff, absence, services) and
  information (the directions' reports).
- The finance director's projection, `city forecast: months`, runs the economy alone on a copy.

## The nation (step 7)

- Every game lives in a country that moves (`CityNation`, stepped every month on its own
  random stream): the government and its party, national opinion, an economic cycle (expansion,
  overheating, recession, recovery) with growth, inflation and unemployment, a central bank that
  steers the policy rate toward 2 % inflation (25 basis points a month at most) and sets the rate of
  new and variable loans (policy rate + 2.5 points + the town's margin), an energy price.
- **At village scale** the country stays light: the village loan is variable (national rate + 0.5
  point), a commune under 3 500 inhabitants feels half the national wave at its election, transfers
  and mandatory services are scaled to the population, and a rural-schools law pays 300 € a pupil
  to small communes. The village tutorial opens with a grant cut announced by the State and a hint
  to lobby against it or join the mayors' association; the commuter town has the same hint.
- **Inflation**, every January: salaries, maintenance and general spending (plus energy) rise with
  it; tax bases at half its pace.
- **Laws** follow a calendar: announced (8 weeks), debate (12, the window for lobbying), vote,
  decrees (12, or 6 months more when lobbying won an amendment), in force. A bill passes with a
  chance that falls with lobbying and rises with national opinion; an amended law compensates 20
  points more. Each law in force gives the country's rules (`CountryModel`) a new version. The 16
  laws: decentralisation (30 agents and the roads, with a compensation), the forced grouping, early
  childhood care, the business tax replaced by a share of VAT that follows growth, the staff
  statute, office-holding limits, a spending cap (+1.2 % a year, a fine of half the excess), a grant
  cut, a social housing quota at 25 %, a municipal police, the renovation of public buildings, rural
  revival, a participatory budget, a debt rule (no new loan above 15 years), the school week and the rural-schools pact.
- **National elections** every five years: an unpopular government is likely to fall. A mayor of
  the government's party pays for its unpopularity at the local election; a mayor of the opposition
  gains a little. A former deputy may become minister while the party governs.
- **The forced grouping**: the law requires a grouping of at least 40 000 inhabitants. Sainte-Claire
  can join Villeneuve-sur-Serre (46 000, which wants the presidency) or gather the three small
  neighbours (13 500). Each partner weighs its seats against its share of the population, the gap
  between the harmonised business tax and its own, and whether economic development is pooled. After
  18 months without an agreement the prefect imposes the big neighbour, with seats by population and
  every competence. The grouping takes part of the general spending (6 % per competence) into the
  intercommunal line, with 2 % of overhead; a town without the majority of the seats loses its grip.

## The large city (step 9)

- From **50 000 inhabitants** (back under 45 000) the town is a large city: 18 slots of attention,
  the directions of the mid-size town, and **satellites**: a development company, a housing office,
  a water board, a transport company and a tourist office. Each has a director, a quality, a yearly
  subsidy from the town and a debt of its own. You see the quality through the satellite's own
  report: a loyal director flattens it by about 12 points and raises the risk of a scandal. An audit
  (the yearly satellite-report event, 80 k€) corrects the reports and replaces a loyal director
  caught with favours. The water board's quality feeds public health.
- The rating reads the **guaranteed debt**: the town's debt plus a quarter of the satellites'.
- **Neighbourhood councils** are mandatory: one per district, with a mood that fades a point a month.
  Consulting one costs a slot and raises its mood by 20.
- **The tram** (380 M€, eight years, two terms) goes through four phases: study (a year),
  declaration of public utility (a year), works (six years), service. The transport company carries
  70 % of the works on its own debt, the town pays 30 %. Each month of study or works may slip by
  8 weeks: 4 % a month when every council was consulted before the declaration, 10 % otherwise,
  2.5 points less with a 10 % contingency. **Legality control**: at the declaration, if the councils
  were not all consulted, the prefect refers the project to the administrative court: six months of
  suspension. Each slip adds 4 % to the forecast cost; a project 15 % over budget or nine months late
  is **drifting** (transport opinion falls). In service, the tram improves roads, the town-centre
  shops and transport opinion. **Abandoning** it loses what was spent and pays the contractors a
  tenth of what remained.
- **The industrial city** (Fonderange): 60 000 inhabitants in six districts, the factory closing
  (industry at a health of 25), 95 M€ of debt, 135 M€ more in the satellites, a left-wing mayor, and
  the tram project on the desk in the first week.

## Resources and the world (step 10)

- Every game has a **world**, stepped monthly on its own random stream: five commodities (copper,
  energy, grain, timber, freight) whose price index walks with noise, a slow pull back toward 100 and
  shocks; a **climate** that warms a point a year and makes summer droughts more frequent (4 % a
  summer month at the start, one point more each year); rare **sanctions** (a year: freight −30 %,
  energy +20 %). Two games with the same seed see the same prices.
- **Resources** come from the scenario's geography (none in the village and the commuter town): a
  mine, a port, water, energy, farmland, a forest. Each pays a royalty that follows its price and
  gives jobs counted with the local sectors. A **mine** has a reserve that falls with extraction; the
  Country and world screen announces its end as a range of years that narrows as it runs out. Below
  its break-even price for six months, the company closes it; at the end of its reserve it is
  exhausted. A drought lowers public health where the town draws water, costs the farmland its
  royalty and hurts the forest.
- **Reconversion**, once, when the mine closes or before: an **industrial zone** (6 M€; two years of
  works, then about 1 200 industrial jobs over two years), **heritage tourism** (2 M€; from the sixth
  month, about 430 tourism jobs over three years, and leisure), or **keeping the mine open** (the
  town pays the company the gap to its break-even price; useless once the reserve is gone).
- **The mine town** (Cuivreville): 22 000 inhabitants, a copper mine fifteen years from exhaustion
  (1 400 jobs), water and a forest; the copper price falls by 45 % in the second year, which closes
  the mine about six months later unless the town pays. Measured over four years after the closure
  (seed 3): without a strategy, 14 % unemployment and a red finance alert; the industrial zone, 4 %
  once its firms settle; tourism, 11 %; keeping the mine, 7 % and the largest population, as long as
  the price comes back.

## Drawings and tools (step 8)

- Drawings are vector scenes (the shared `Vectoriel` package): one drawing, three outputs. The Map
  screen shows them in Braille cells; the drawing window shows the same scene in pixels in the
  native GUI; the SVG export writes it as a file. Rasters are cached by the scene's fingerprint and
  size: a drawing that did not change is not drawn again.
- The map lays the districts out on a grid; their outlines are drawn from the district ids, so a town
  keeps its map. Layers show what you perceive: the latest reading of approval or roads (hatched
  when it is older than eight weeks or wider than 20 points), housing prices and vacancy by district
  from the mid-size town, the neighbourhood councils' mood in a large city. After the game they show
  the truth. Nothing is built with the mouse.
- The budget goes to the spreadsheet, the programme to an outline, the agenda to an iCalendar file.

## Mods and the adviser (step 11)

A mod is a JSON file, never code: nothing of it runs, so it cannot read the truth of the town or act
outside what it is allowed to propose. It is installed in a new game and becomes part of the game's
options (saved and replayed with it).

```json
{"name": "fete",
 "events": [{"key": "bal", "weight": 100, "cooldown": 52, "deadline": 4, "topic": "living",
   "title": {"fr": "Le bal du 14 juillet", "en": "The Bastille Day ball"},
   "brief": {"fr": "Le comité des fêtes demande 5 000 euros.", "en": "The festival committee asks for 5,000 euros."},
   "when": [["after", 1], ["seenAbove", "approval", 0]],
   "options": [{"key": "pay", "label": {"fr": "Payer", "en": "Pay"},
                "fx": [["cash", -5000], ["opinion", "living", 5], ["flag", "ball"], ["chain", "bill", 4]]},
               {"key": "refuse", "label": {"fr": "Refuser", "en": "Refuse"}, "fx": [["opinion", "living", -3]]}]}],
 "advisers": [{"topic": "living", "when": [["flag", "ball"]], "line": {"fr": "Le bal a plu.", "en": "People liked the ball."}}],
 "drawings": [{"width": 100, "height": 60, "shapes": [["rect", 10, 10, 80, 40, 0, 16777215], ["text", 20, 55, "Bal", 8]]}]}
```

- **Conditions** read only what the mayor perceives: `seenBelow`/`seenAbove` an indicator
  (population, pupils, cash, approval, roads: its latest reading, not the truth), `after` a number
  of weeks, and the mod's own `flag`/`noFlag`.
- **Effects (fx)**: `cash` (±1 M€), `opinion` on a topic (±20), `relation` with the council, the
  opposition or everyone (±20), `service` (±20), the mod's own `flag`/`unflag`, `chain` to another
  event of the same mod (1 to 52 weeks), `risk` (0 to 50). Keys and flags are prefixed with the
  mod's name: a mod cannot replace an event of the game nor touch its flags.
- **Drawings**: lines, polylines, polygons, circles, rectangles, texts and groups; at most 200
  shapes, 500 points, three levels of groups, 1 000 × 1 000 units. They appear on the Map screen.
- Bounds: 64 KB of text, 30 events, 30 adviser lines, 10 drawings, four options of six effects.
  Anything else is refused with `CityModError`.
- **The adviser** answers with scripted lines (the game's and the mods'). If you enable the
  language model, your question goes to the local Claude CLI with what you perceive (the latest
  readings with their range), never the truth; if the command fails, the scripted line comes back.
  The answer is dialogue only: it costs nothing and has no effect. It is recorded in the game's
  journal and chronicle, so a replay, a save or the other players read it there and never call the
  command. A line `command=mytool --flag` in the preference `cityhall-settings` replaces the Claude
  CLI with another local command that reads the prompt and prints text.

## The metropolis (step 12)

- From **250 000 inhabitants** (back under 225 000) you preside over a metropolis: 22 slots of
  attention, and a **metropolitan council** of member towns. Each member has seats (one per 10 000
  inhabitants, at least one; a baron's count twice), a party and a relation to you that drifts each
  month toward what the metropolis does for it: the centre wants its share of investment, the
  periphery the rest; the right dislikes rent control, barons are harder to please. A vote passes
  with more than half the seats. Each quarter the council weighs you: **two weak quarters paralyse
  it** until a quarter with a majority.
- **Directives**: you no longer see most files. Each month the services handle about one per 5 000
  inhabitants, nine in ten out of your sight, under your directive per topic (housing, transport,
  jobs, living, safety): *cautious* lets the topic slip now and then, *balanced* costs 100 k€ a month,
  *bold* 300 k€, improves the topic and signs files too fast (the scandal risk rises).
- **Agencies**: attractiveness (the services sector), planning (new homes), data. **Rent control**
  lowers housing prices toward the index 100. **Strategy**: international attractiveness pleases the
  centre and business, the neighbourhoods please the periphery.
- **Crisis mode**: about once in four years a flood, riots or a strike break out. Without a crisis
  cell the severity grows each month and costs cash and opinion; past 120 the crisis is lost
  (integrity falls). A cell brings it down.
- **The barons' metropolis** (Val-d'Orne): 690 000 inhabitants in six districts, 48 member towns and
  120 seats, four barons (the centre and three big suburbs of both sides), a fragile coalition.
- A metropolis week costs about 24 M VM instructions on average (about 20 ms) and 50 M at a month's
  start; the issue asked for under 50 ms.

## Dark times: regime and war (step 13)

War and authoritarian regimes are distant by default. With the option **`darkTimes`** off, the
regime never changes, nobody is mobilised, and a war abroad is only news that raises the price of
energy. The full version is there for players who choose it (the home-front scenario requires it
and asks for confirmation), and treats its subject with gravity: no heroism for sale, choices with
consequences that outlive the regime.

- **The regime** moves on its own stream, or as the scenario writes it: a **state of emergency**
  (curfew, gatherings banned, the prefect takes the municipal police), an **authoritarian drift**
  (the paper is censored and repeats the official line, a delegate sits beside the mayor, local
  elections are postponed, associations are branded foreign agents), a **junta** (a mayor who does
  not collaborate is removed and leaves into exile), then a **democratic transition** and, a year
  later, democracy again. Under censorship every reading of the indicators widens and the chain of
  command hides bad news.
- **Your stance** (Pays → votre position): collaborate, resist from within, join an organised
  opposition, go into exile, resign. Each month under the regime leaves a **record with its
  witnesses**, hidden. Resisting and opposing risk arrest (6 or 12 per mille a month, one more per
  disloyal agent around you, 25 at most; in the home-front town about half of the resisting mayors
  are arrested); arrest ends the game. In exile you keep only your stance. Resigning
  ends the game.
- **The transition re-reads the records**: months of collaboration lower integrity and relations,
  months of resistance and opposition raise them; a long collaboration (two years or more) may end in
  a purge that bars you from office. The new council chooses between **purge** and **amnesty** of
  the administration, and whether to **honour or repudiate** the loans taken under the regime.
- **War**: mobilisation (a tenth of the 20-40 year-olds leave, the administration loses 3 % of its
  agents, the town pays allowances), **requisitions** (the gymnasium as a sorting centre, the buses;
  comply or negotiate), **refugees** (solidarity at first, then tension after six months when the
  school or housing is saturated), a **blockade** (energy and grain prices, a black market), a **near
  front** (curfew, damaged roads and buildings, people flee, fewer with shelters). After the
  **ceasefire** the mobilised come back and national aid arrives in slow tranches over two years:
  rebuild as before, or otherwise (slower, then leisure and a better living opinion).
- **The home-front town** (Bréval-sur-Loue): 35 000 inhabitants, an arms factory that hires, a state
  of emergency and a war from the first week; refugees in week 6, requisitions in week 10, the
  authoritarian drift in week 40, a ceasefire in week 120, the transition in week 180 (the regime
  may fall earlier on its own).

## The end of a term: the legacy review (step 16)

After the election, the desk shows the result, five marks out of twenty (finances, quality of life,
cohesion, integrity, facilities), what four observers make of them, and **what you received against
what you leave**: inhabitants, debt and net savings per inhabitant, services.

- *Finances*: how many years of savings the debt is worth, and the cash. An account left full while
  the services stay poor loses five points.
- *Quality of life*: the level of the services, plus what they gained or lost since you arrived: a mayor
  who inherited ruins is not judged like one who inherited a well-kept town.
- *Cohesion* follows your approval, *integrity* the risk of scandal, *facilities* the finished projects.

Balance: over a thousand generated terms, a mayor who does nothing almost never wins, and none of
the three characters the bots play (austere, spender, clientelist) always wins or always loses. The
austere one leaves the best accounts of the three, the spender the best services, and the clientelist risks a
conviction. To measure it again: `./bench/cityhall.sh`.

## Generated towns and pictures (step 15)

**Create a town (sandbox)…** (menu *Partie*) asks for a line of one to three words: the seed, the
size (`village`, `smallTown`, `midTown`, `largeCity`, `metropolis`, `any`) and the times (`calm`,
`troubled`, `any`; `dark` needs the explicit option of the home front). `12 village calm` always
gives the same town. A town is drawn in a fixed order: geography (coast, mountain, river, plain),
history (a founding era, then the eras that left their marks: textile, mines, steel, railway, spa,
rebuilding, estates, university, decline, suburbs, tourism, renewal), districts, economy, political
culture, country and world, characters, and **three to ten files the previous mayor left**, which
arrive during the first half-year. There is no victory condition but the election.

**Life after the scandal**: a mid-size town whose mayor was indicted. Half the senior staff is
disloyal, the finance post is empty, bills are hidden, and the trial of your predecessor goes on.

The **Town seen** screen (*La ville*) tells where the town comes from, its arms, its skyline, the town
from above and the faces of the council. Enter on a line opens the picture in a window (also menu
*Outils*):

- the **coat of arms**, drawn by the heraldic rules (metal on colour, colour on metal), with its
  blazon; its charges come from the town's history, and its crown from its size;
- the **logo**, from the mid-size town on; changing it is an event of the game;
- the **skyline**, which follows the size, the economy and the projects;
- the **town from above**: `+` and `-` zoom (town, district, block, street), the left and right arrows change
  district, `h` moves the hour. Building sites, closed factories, the tram, a demonstration, a
  flood, the season and war damage show when the town lives them;
- the **front page** of the paper, a campaign **poster** and a **leaflet**; the **face** of a councillor
  follows his relation to you.

The map now shows the districts as the cells of their sites, with the river or the sea and the roads.
Pictures show only what the mayor perceives, and looking at them never changes the game.

## Several players (step 14)

Open *Hôtel de Ville à plusieurs* in the desktop. The first page is the setup: Enter on a line
changes it, and the last three lines open a game. Two settings are fixed when the game is created.

**Who plays what**

- *One council*: 2 to 8 players around one town. Seat 1 is the mayor and plays the town as in a
  single-player game. Seat 2 is a partner of the majority, the others are opposition groups. A group
  has three actions a week: give its councillors a **voting line** on a dossier or the budget (secret
  until the vote), **propose an amendment** to a rate or a spending (the mayor answers yes or no),
  **investigate** (a hidden fact it finds is known to its seat only) and **publish** what it found.
  The partner may leave the majority. Each group has a private objective.
- *Towns of one country*: 2 to 8 mayors, each with a town, in the same country and the same world:
  the same laws and prices reach everybody, and lobbying adds up. Towns pay into a joint fund and
  vote joint projects; a project needs a majority of the towns and of their inhabitants.

**How secrets travel**

- *Among friends*: every machine simulates the whole game in a replicated session (`docs/croquet.md`).
  No machine is special, but a player who opens the replica in an inspector can read the truth: it is
  a choice for people who trust each other.
- *With an arbiter*: one machine holds the game and sends each player only the pages of his seat.
  Players send commands and never receive the model. The player who hosts is the arbiter: he could
  read everything, so for a serious game let somebody who does not play hold the table. A secret set
  on the setup page is then asked of every player. The key shown after joining gives the seat back
  after a lost connection.

**The clock.** A week is played when every present player has validated it (menu *Partie*, one week or
four in advance), or when the timer set at creation runs out. The mayor's validated weeks stop at a
new dossier. An absent player does not hold the table, and his seat can be taken back.

*Commande…* takes any command as words, for instance `propose spending maintenance 60000`.
The drawings (map, portraits) are not part of a shared game: pages are text. A game that imposes war and
regimes (*Home front*) cannot be chosen for a table.

## Local politics (step 5)

- **The election**: under 1 000 inhabitants, a vote for candidates (the village). From 1 000, a
  **list vote in two rounds** with a majority bonus: the winning list takes half the seats, plus
  its share of the other half among lists of 5 % and more.
- **The campaign** opens 26 weeks before the end of the term. Three lists stand: yours, the
  opposition's, and a citizens' list on the topic that goes worst. Make up to 8 **promises**: each
  one pleases the groups unhappy with its topic; it must raise the opinion on that topic by 5
  points within a term, or it is broken (integrity falls, and the groups of that topic remember).
- **Between the rounds** (one week), a list above 5 % can merge into yours: it brings 70 % of its
  voters and gets places on your list in proportion to its votes. If you do not, the opposition may.
  A list elected with more than half in the first round ends the election there.
- **Coalition**: a merged list joins your majority and watches its topic; after one bad quarter it
  warns you, after two it leaves.
- **Councillors have a price**: an ambitious one wants a delegation, the others an equipment in
  their district. Paying it improves the relation a lot (and can bring an opponent into your
  majority); each bargain is a little favouritism.
- **Interest groups** (shopkeepers, developers, residents, environmentalists, social landlords, the
  main employer, the football club): a relation that follows their figure in the events, a power
  that grows with the town, a memory of broken promises. Together they move your list's score by up
  to 6 points.
- **The press**: the paper's line follows its editor's mood and falls with each scandal; a press
  conference sets its topic of the week.
- **Opinion** is a matrix of population groups × topics, shown on the Politics screen.

## Affairs, organised crime and the courts (step 5)

Some dossiers are arrangements: a developer who would pay for the stadium if the zoning passes, the
usual firm without real competition, a deputy's brother-in-law in a tender, a firm nobody knows with
an abnormally low bid. Accepting brings a real and immediate gain, and records a **hidden affair**
with its **witnesses** (who knew). Refusing is always possible and affordable.

- **Discovery**: each month a hidden affair may come out; the more serious it is, the less honest
  or the more aggrieved its witnesses, the more likely, and more so with a paper or an ethics
  officer in town; fear keeps people quiet.
- **Your answer** (within 4 weeks, or it is *minimise*): deny (nothing now, but a denial that falls
  weighs at the trial and costs dearly), minimise, blame a member of staff who knew (he loses his
  post, and an honest one may talk), take responsibility (it costs now, the court is lenient),
  counter-attack (the paper and the opposition harden).
- **The judicial chain** runs on its own clock: preliminary investigation (6 months to 4 years),
  dropped or an **indictment** (calls for resignation), the trial, the verdict: acquittal,
  conviction, or for a serious affair of the mayor, **ineligibility**, which ends the game.
- **Organised crime**: a gang rackets the shopkeepers. Report it to the prosecutor (the fear rises
  for a while, then the trial sends the gang away), or keep out of it (fear grows month after month
  and the town feels less safe). Where crime is at work, witnesses get threatened (protect them, or
  they fall silent) and the mayor receives threats (complain, or give in, which is itself an
  affair). The climate in town (calm, uneasy, afraid) is shown, not the number.
- **Integrity measures**: an ethics officer, an independent tender committee: they cost money and
  make arrangements harder and their discovery likelier, for you too.

## Tutorial: The dying village

Saint-Aubrac, 640 inhabitants, a slow exodus, a one-class school that the inspectorate threatens in
week 6 (it closes under 24 pupils at the verdict), a fragile budget. The clerk's tips on the desk
guide the first moves: decide on a dossier, have the budget voted, bring families back, finish a
first project.

## Settings

`CityOptions` (data, saved with the game):

| Setting | Values | Default |
|---|---|---|
| `termYears:` (on `CountryModel`) | length of a term | 6 |
| `socialHousingFrom:` (on `CountryModel`) | population from which the social-housing quota applies | 3 500 |
| `loanRateBp:` (on `CountryModel`) | the national rate of new loans (the central bank moves it in a moving country) | 400, or the policy rate + 250 |
| `realism:` | `#faithful` (real procedures and delays), `#simplified` (delays halved) | `#faithful` |
| `terms:` | 1 to 6 | 2 (12 years) |
| `darkTimes:` | regime change and war in full; off, they stay at a distance (a war abroad is news and an energy price) | off |

The law is data too (`CountryModel generic`: term length, council size by population, list vote
threshold, budget deadline, grant formula, rate ceilings, loan rate).

## Design decisions

The plan's open questions, as decided so far (provisional defaults are data or settings, so they
can change):

- Country: a generic fictional country, law as data; other `CountryModel`s can be added.
- Realism: faithful by default, a simplified setting compresses delays.
- Length: a game starts at a chosen tier; two terms by default.
- Role: the player is the mayor.
- Tone: serious, with light irony.
- Map: none to build; the town is a district graph, watched and never built.
- National simulation: coarse-grained (step 7), in every game, tutorials included (user decision),
  scaled so that it stays light in a village.
- War and authoritarian regimes: distant by default; in full only behind an explicit option and
  dedicated scenarios (step 13).
- **Corruption** (user decision): beyond favouritism and clientelism, organised crime, racketeering,
  infiltration of public contracts, threats and physical pressure on the mayor, staff or witnesses,
  as hidden facts with consequences (investigations, trials, protection, fear in the population);
  treated seriously, never glorified; an honest player can still win, with more difficulty (steps 5
  and 13). The village has only favouritism (the land sale, the nephew's job) as a hidden risk
  that surfaces as talk of favouritism.
- **Advisers** (user decision): scripted advisers (rules in a light vat) propose and act; on top,
  optional dialogue written by a language model through a *local command line* (configurable, off
  by default), never a network API. The model sees only the perceived view, can at most pick among
  the effects the scripted side offers, and its answers are recorded in the command journal, so a
  replay never calls it again. Timeout and fallback to the scripted text; its output is untrusted
  (bounded, checked). Tests use a fake command (with step 11).
- **Multiplayer secrets** (user decision): both modes, a setting fixed when the game is created
  (step 14). *Friends*: a plain replicated model, every participant simulates the whole town and
  could read the truth in its replica; no server. *Arbiter*: one participant or a node holds the
  full model and its secrets, runs the simulation and sends each player only its perceived view
  (a verified format); players send commands, so reading a replica reveals nothing. Both share the
  deterministic engine and the command journal.
- Language: code and docs in English; player-facing text through `I18n`, French first.

## For developers

- Engine (`st/kernel/99-cityhall.st`): `City` (the state), `CitySim` (`step`: phases in a fixed
  order: decisions, nation, organization, economy, demography, finances, politics, media,
  information, events), `CityRandom` (one stream per subsystem: `city random: #events`),
  `Decision` (the only input; the journal), `CitySim replay:`, `City>>fingerprint` (SHA-256 of
  the Wire bytes of `asData`), `CitySave write:to:` / `read:` (one ObjectDB per game).
- Model state is a tree of plain data: references between model objects are ids. `CityData`
  encodes and decodes it; reading is bounded and raises only `CityError`.
- Information and attention: `st/kernel/99-cityhallinfo.st` (`CityInfo`, `CitySource`, `CityReading`,
  `CityRumour`, `CityReplay`); org chart, hidden facts and union: `99-cityhallorg.st` (`CityFact`,
  `CityUnion`). Screens read only `city info`; the truth is for the engine, tests and the replay.
- Politics: `st/kernel/99-cityhallpolitics.st` (`CityList`, `CityCampaign`, `CityPromise`, `CityGroup`,
  `CityAffair`; campaign, rounds and seats, coalition, prices, the press, affairs and the courts,
  fear; the corruption and crime events).
- Small town: `st/kernel/99-cityhalltown.st` (`CityTier`, `VillageTier`, `SmallTownTier`,
  `CityTownPlan`, `CityMedia`, the `CommuterTown` scenario and its events).
- Mid-size town and economy: `st/kernel/99-cityhalltowneconomy.st` (`MidTownTier`, `CityEconomy`, `CitySector`,
  `CityHousing`, `CityUtility`, `CityForecast`, the `MidTown` scenario and its events).
- Large city: `st/kernel/99-cityhalltownlarge.st` (`LargeCityTier`, `CitySatellite`, `CityBigProject`, the
  `IndustrialCity` scenario and its events).
- World: `st/kernel/99-cityhalltownworld.st` (`CityWorld`, `CityCommodity`, `CityResource`, the `MineTown`
  scenario).
- Nation: `st/kernel/99-cityhallnation.st` (`CityNation`, `CityLaw`, `CityMerger`, `CityNeighbour`); the
  country's rules changed by laws are `CountryModel>>rule:`.
- Generated towns: `st/kernel/99-cityhalltownzgen.st` (`CityOrigin`, kept with the game: relief, eras,
  culture, a site per district, employers; `CityBlueprint`, a whole town from a seed; `SandboxTown`,
  `AfterScandal`, the handover's files).
- Pictures: `st/kernel/99-cityhallart.st` (`CityScene` and its flat raster, `CityGeometry`, `CityArms`,
  `CityLogo`, `CitySkyline`, `CityPortrait`, `CityPress`, `CityIso`), each on its own random stream
  (`CityArt random:for:`); `99-cityhallview.st` (the screen, `CityIsoView`).
- Several players: `st/kernel/99-cityhalltowntable.st` (`CityTable`, deterministic: seats, towns, one
  journal, `command:args:seat:` is the only input, `replay:`), `99-cityhallzonline.st` (`CityTableServer`,
  `CitySharedTable` for a replicated session, `CityArbiter` and `CitySeatPort` on a node, `CityTableView`
  the verified page format, `CityFriendsLink`, `CityArbiterLink`, `CityTableTool`).
- Village systems: `st/kernel/99-cityhallmodel.st`; events: `99-cityhallevents.st` (literal data
  checked against the closed vocabularies of `CityCondition` and `CityEffects`); screens and
  application: `99-cityhallui.st` (`CityScreens`, `CityHallTool`, texts in `CityTexts`).
- A scripted game: `(CitySim scenario: #dyingVillage seed: 7) run: 312 with: (CityBot named: #spender)`.
  Bots: `#idle`, `#austere`, `#spender`, `#clientelist`.
- Balance: `st/kernel/99-cityhallzbalance.st` (`CityGame`, one bot's term as plain data; `CityBalance`, many
  terms on child VMs, a report and the bounds), `bench/cityhall.sh [GAMES]` (exit code 1 when a bound
  is broken). Run it after a change of costs, events or rules.
- Tests: `tests/sunit/cityhallbalance.st` (the bounds, a sample), `cityhallgen.st` (generated towns), `cityhallart.st` (pictures), `cityhalltable.st` (several players), `tests/stl/99-cityhall-friends.st` (three
  replicas play half a year; `bench/realtime/cityhallfriends.st` plays the whole term), `tests/sunit/cityhall.st` (engine and village), `cityhallinfo.st`, `cityhallorg.st`, `cityhalltown.st`,
  `cityhallpolitics.st`, `cityhalleconomy.st`, `cityhallnation.st`, `cityhalllarge.st`, `cityhallworld.st` (one suite per area, each under 3
  minutes), `tests/features/cityhall.feature`. Loop tests compare two copies of a town run by
  `CityForecast advance: aCity months: n`, one with a lever and one without.
