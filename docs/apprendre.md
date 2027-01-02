# Apprendre, an adaptive learning platform

Apprendre (epic #753) is a learning environment for every age, in mathematics, physics, chemistry
and history. A language model (the Claude CLI, off by default: see [the setting](#turning-the-language-model-on))
explains and adapts. Code checks every
computable result: the computer algebra `Cas` judges maths answers.

The code is in `st/kernel/99-learn*.st` (package *Apprendre*). The design notes and history are in
[the journal](journal/apprendre.md).

## Knowledge graph

A `Notion` is one thing to learn. It holds its subject, programme level, domain, prerequisites,
objectives, named misconceptions, representations, and a *university reading* (what the notion
becomes at university). Notions are literal data:

```smalltalk
#(#'fraction-sum' 'Additionner et soustraire des fractions' #'4e' #numbers #(#'fraction-compare')
  #('Réduire au même dénominateur' …)
  #(#(#'add-denominators' 'Additionner les numérateurs entre eux et les dénominateurs entre eux'))
  #(#symbolic #numeric #graphic)
  'Construction de Q comme corps des fractions de Z …')
```

`KnowledgeGraph fromData: notions subject: #maths` reads and checks them. Vocabularies are closed,
texts are bounded, and prerequisites must be known notions of the same or an earlier level, with no
cycle. Any failure is a `KnowledgeError`. `KnowledgeGraph maths` holds the 55 notions of 4e and 3e.

```smalltalk
g := KnowledgeGraph maths.
g notions.                          "prerequisites first"
g allPrerequisitesOf: #'zero-product'.
g dependentsOf: #pythagoras.
g notionOfMisconception: #'add-denominators'.
```

## Learners

A `Learner` has a name, an audience (`#child #teen #adult #student #teacher`), a level, a goal
(`#programme #university #curiosity #exam`), a session length in minutes, tastes, and attempts. A
`LearnerStore` keeps learners in an ObjectDB directory, so the data stays on the machine. A stored
learner changes only inside one of the store's transactions:

```smalltalk
store := LearnerStore on: '/home/ada/.st/apprendre'.
l := store add: (Learner id: 'ada' name: 'Ada').
store update: l do: [:x | x level: #'3e'; addTaste: 'astronomie'].
store record: (Attempt item: item response: '5/6' verdict: v time: now) for: l.
store close.
```

## Exercises

An `ExerciseGenerator` makes the `Item` for a seed, so the seed alone replays an exercise:

```smalltalk
item := (ExerciseGenerator forKind: #'linear-equation') itemFor: 42.
item statement.      "'Résoudre l''équation : …'"
item replay.         "the same exercise"
(item correct: 'x = -7/2') verdict.
```

`Item>>correct:` answers a `Verdict`. It checks the value first, then the form, then the
misconception a known wrong answer reveals:

| Verdict | Meaning |
|---|---|
| `#correct` | right value, in the asked form |
| `#wrongForm` | right value, but not the asked form (`10/12` for an irreducible fraction, `2(x + 1)` when expanding) |
| `#wrong` | wrong value; `misconception` names it when the answer is a known wrong one |
| `#unreadable` | the answer could not be read (`detail` says why) |

Forms: `#any`, `#simplified` (integer, decimal or irreducible fraction), `#reduced`, `#expanded`,
`#factored`, `#solution` (`x = v` or `v`, simplified). `Verdict>>message` is the learner's text
(I18n, French first).

There are 15 kinds of maths exercises: `ExerciseGenerator all`.

## Computer algebra

`Cas` reads what a learner types: `2x + 2`, `2(x + 1)`, `(x + 1)(x − 1)`, `x²`, `1,5`, `3 × 4 ÷ 2`,
`√8`, `sqrt(12)`, `[x + 1]`, `ab` (a × b). An implicit product binds like `*`, so `1/2x` is
`(1/2)x`. A number after a factor needs an operator (`x2` and `2 3` are refused).

```smalltalk
Cas equivalent: '2x + 2' to: '2(x + 1)'.     "true"
Cas canonical: '(2x - 3)(x + 4)'.            "'2x² + 5x - 12'"
Cas equivalent: '1/√2' to: '√2/2'.           "true"
Cas solve: '3x + 2 = x - 5'.                 "(-7/2); #none, #all"
Cas evaluate: '(x + 1)^2' at: bindings.      "exact value"
Cas isFactored: '3(x + 2)'.                  "also isExpanded:, isReduced:, isSimplifiedNumber:"
```

An expression normalizes to a quotient of polynomials with rational coefficients. It uses the
kernel's fractions and large integers; square roots of rational constants are atoms. Two expressions
are equivalent when their cross product difference is zero. The domain of definition is ignored, so
`x/x` is equivalent to `1`.

Input is untrusted. It is bounded to 400 characters, 40 levels of nesting, 30 digits per number and
exponents up to 64, and expansion to 2,000 terms and degree 128. Every failure is a `CasError`.

## Mastery, memory and sessions

Each learner has a `LearnerModel` (`learner model`). It holds one `Mastery` and one `MemoryModel`
per notion started, and the misconceptions diagnosed, with the day each was last seen.
`observe: anAttempt day: d` updates it. An unreadable answer changes nothing.

- `Mastery` uses Bayesian knowledge tracing: `known` is the probability that the notion is known.
  It starts at 0.2, with slip 0.1, guess 0.2 and learning rate 0.15. A notion is mastered from 0.95
  and fragile below 0.6 once tried. `grade` is out of 20. `predictedSuccess` is the chance of a
  right answer.
- `MemoryModel` does spaced repetition (SM-2): intervals of 1, 6, then × ease, in whole days. A
  wrong answer starts again at 1 day.

`SessionPlanner` plans a session of the learner's length (90 seconds per exercise):

```smalltalk
plan := (SessionPlanner graph: g model: l model day: today minutes: 15 learner: l id) plan.
plan first item.      "the Item of the first activity"
plan first reason.    "an I18n key: why it is there"
```

A plan is built in this order:
1. reviews that are due, at most a third of the session;
2. remediation: the notions of misconceptions seen and not mastered since, with their fragile
   prerequisites first;
3. practice of notions in progress, closest to the 70-85 % success zone first;
4. one or two new notions whose prerequisites are mastered (a prerequisite without exercises does
   not block);
5. a challenge on a mastered notion.

Seeds come from the learner, the day and the position, so a plan can be replayed.

## Diagnosis

`Diagnoser` finds the misconception behind closed answers. The hypotheses are:
- the misconceptions that an exercise of the notion, or of one of its prerequisites, can reveal;
- `#none`, no misconception;
- `#other`, errors that no known wrong answer explains.

Each answer updates the hypotheses by Bayes' rule. The next exercise is the one whose answer is
expected to leave the least uncertainty. The diagnosis stops after at least 3 questions, once one
hypothesis reaches 0.9, or after 12 questions.

```smalltalk
d := Diagnoser graph: g notion: #'fraction-sum' model: l model.
d runWith: [:item | self ask: item].      "#add-denominators, #none, #other or nil"
d prerequisitesToCheck.                   "when #other wins: fragile prerequisites first"
```

`SimulatedLearner misconception: m skill: p seed: s` answers like a learner with that misconception.
The tests and the evaluation (step 13) use it.

## The application

*Apprendre* is a desktop application (category *Apprendre*, menu letter **K**). It works the same
at the terminal and in the native GUI. The list on the left chooses a screen:

| Screen | Content |
|---|---|
| Home | the learner, the profile, a link to start a session, progress |
| Session | the question (number, kind of activity, notion, reason), the statement, then the verdict, the expected answer and the confusion spotted |
| Notion map | each notion by level: mastery bar, grade out of 20, state and its reason (mastered, due for review, in progress, ready, "first: …" prerequisites, fragile prerequisite) |
| Summary | right answers and the session's grade out of 20, the notions worked on, the misconceptions to work on |

Keys:
- **Ctrl-S** starts a session. Each question opens a prompt at the bottom; Enter answers.
- **Enter** on "Continuer" goes on to the next question.
- **Escape** on the prompt ends the session and shows the summary.
- **Ctrl-T** ends the session.
- **Ctrl-M** opens the notion map.
- The home screen also opens the chapter path, history, assignments and class, and accessibility
  (see those sections).
- Typing **?** as an answer opens the teacher on the current question (see *The virtual teacher*).
- After the verdict, **"Signaler une erreur dans cet exercice"** reports an error in one click
  (the text is optional). The report goes to the store's database, for review.

Grades are shown, out of 20, next to the mastery map (user decision).

`LearnTool` starts with a local learner kept in memory. `app openOn: aLearner store: aStore day: n`
switches to a stored learner. `LearnSession` plays a session without the GUI:

```smalltalk
s := LearnSession learner: l store: store graph: KnowledgeGraph maths day: today.
[s isOver] whileFalse: [s answer: (self ask: s item statement). s next].
s grade.
```

## Figures

Some exercises come with a figure (`Item>>figure`, a `VecScene`, or nil):

| Exercise | Figure |
|---|---|
| Pythagoras | the triangle, right-angled at A and drawn to scale, with the known lengths and `?` on the one asked |
| Image by an affine function | the axes and the line of f, with the abscissa asked marked (not its image) |
| Sum of fractions | one bar per fraction, cut into its denominator (proper fractions only) |
| Percentages | grids of 10 × 10 squares, with p squares shaded |

`MathsFigures` builds them. A figure never shows the answer.

In the application, the figure pane under the session lines shows the current question's figure.
At the terminal it is drawn with Braille dots; in the native GUI, in pixels.

### The vector engine (package *Vectoriel*)

`st/kernel/93-vector.st` is generic: City Hall (epic #734) can use it too.

```smalltalk
s := VecScene width: 100 height: 60.                  "units, y downwards as in SVG"
s add: (VecPolyline points: #(10 50 90 50 10 10) closed: true)
  style: (VecStyle stroke: 0 width: 2 fill: 16rFFE0A0).
s add: (VecCircle cx: 70 cy: 20 r: 8) style: (VecStyle stroke: 16r2050C0 width: 1.5).
s add: (VecText x: 45 y: 58 text: 'AB' size: 8).
s svg.                                  "SVG text, numbers rounded to hundredths"
s fingerprint.                          "SHA-256 of the SVG text"
s formWidth: 400 height: 240.           "a Form, rasterised in Smalltalk, cached"
s brailleColumns: 40 rows: 10.          "console lines, 2 × 4 dots per cell"
VecView on: s.                          "a view: pixels in the native GUI, Braille at the terminal"
```

- Shapes: `VecLine`, `VecPolyline` (open or closed), `VecCircle`, `VecRect`, `VecText`, `VecGroup`.
- Colours are `16rRRGGBB` integers, nil for none.
- A scene is bounded data: 5,000 shapes at most, coordinates within ±10⁶, and texts of 200
  characters at most. A bad scene raises `VectorError`.

### Geometry figures with constraints

`GeoFigure` (`st/kernel/93-vectorfigure.st`) works like dynamic geometry software. Each element is
defined from earlier ones:

```smalltalk
f := GeoFigure width: 120 height: 90.
f point: #A x: 10 y: 80; point: #B x: 110 y: 80; point: #C x: 40 y: 10.
f segment: #AB from: #A to: #B; segment: #BC from: #B to: #C; segment: #CA from: #C to: #A.
f midpoint: #I of: #B and: #C.          "I midpoint of [BC]"
f segment: #AI from: #A to: #I.
f foot: #H from: #C to: #AB.            "foot of the altitude from C"
f pointOn: #P segment: #AB at: 1/4.     "P slides on [AB]"
f move: #C x: 60 y: 30.                 "I, H and the segments follow"
f violations.                           "#(): every constraint holds"
GeoView on: f.                          "drag with the mouse; Space and the arrows with the keyboard"
```

- Element kinds:
  - free points, the only ones that move freely;
  - points on a segment, which slide along it;
  - midpoints, intersections of two lines, feet of perpendiculars;
  - segments, lines through two points, and circles given by their centre and one point on them.
- Coordinates are exact integers and fractions, so the constraints hold exactly after any move.
- A move that would leave a construction without meaning (parallel lines, two equal points) is
  refused with `GeoError`, and nothing changes.

## Language model

Apprendre asks a language model for explanations and for readings of free answers. The model is a
local command: by default the **Claude CLI** in print mode. The system holds no network code and no
key for it.

```smalltalk
c := LlmClient claude.                          "claude -p --output-format json, one turn, no tools"
c := LlmClient command: (LlmCommand argv: #('my-model' '--json') format: #json).
(c ask: (LlmRequest system: 'Tu es…' prompt: 'Explique…' model: nil maxChars: 4000)) text.
c offline: true.                                "only the cache answers"
c journal entries.                              "one LlmEntry per call"
```

`st/kernel/89-llm.st` (package *Llm*) is generic, and City Hall's advisers can use it too.

How a call runs:
- The prompt goes to the command on standard input, never on the command line.
- A call has a timeout (`timeoutMs:`, 120 s by default) and a bound on what it reads (`maxBytes:`,
  1 MB). Past either, the program is killed and `LlmError` is raised (`LlmTimeout` for the time).
- The model name is checked, so it can never be taken as an option of the command.
- The answer is cut to the request's `maxChars`.
- Only the calling process waits; the rest of the system goes on.

Cache, journal and tests:
- Answers are cached by the request's key (SHA-256 of the system text, prompt, model and bound). The
  cache lives in memory, or in an ObjectDB with `LlmCache on: db`, which outlives the session.
- Offline, only the cache answers. A request it does not hold raises `LlmOffline`.
- The journal keeps, for each call, the time, key, sizes, duration, whether it was cached, the
  outcome, and the texts cut to 2,000 characters.
- In tests, `LlmReplay answers: #(…)` stands in for the command: it answers recorded texts in turn.

### Turning the language model on

The application does **not** call the model by default: the teacher uses its built-in lines and
explanations, with no model client. The setting is a persisted preference (`LearnSettings`):
- Menu **Réglages › Professeur : modèle de langage…** (Ctrl-P) opens it in the main list.
- One line turns the model on or off. Others set the command (name or path of the Claude CLI,
  `claude` by default), the model (empty: the command's default) and the timeout (5 to 3,600 s,
  120 by default). A bad value is refused and the previous one kept.
- With a learner store, the setting is kept in its database (key `#learnSettings`), so it outlives
  the session. Without one it lasts until the application closes.
- When it is on and the command is missing, fails or times out, the teacher falls back on its
  built-in lines for that turn (`Tutor>>replyTo:about:` answers nil on `LlmError`).

```smalltalk
s := LearnSettings for: store.
s useModel: true; command: '/usr/local/bin/claude'; model: 'claude-opus-5-5'; timeoutSeconds: 60.
s client.       "an LlmClient on that command, or nil while the model is off"
```

### Checked explanations

`Explainer client: c graph: g` explains an exercise and the learner's answer.
- The model must answer in JSON: `{"steps": [{"text": …, "calc": …}], "answer": …}`.
- Every `calc` must be a true equality, checked by `Cas`. For an equation exercise, a step may
  instead be an equation with the same solution as the exercise.
- The final answer must be the expected one.
- A rejected explanation is dropped from the cache and asked for again, with the reason, at most 3
  times.
- Without a checked explanation (no model, offline, a failing command, or three refusals), the
  built-in explanation is shown: the misconception the answer reveals and the expected answer.

`FreeAnswerAnalysis of: answer question: q notion: n client: c` reads a free answer. It accepts only
a known verdict (`correct`, `partial`, `wrong`), a misconception of the notion or none, and a short
feedback. Anything else gives nil.

## The virtual teacher

Each subject has a teacher with a style, and invented names (no real person):

| Subject | Teacher | Style |
|---|---|---|
| maths | Claire | rigorous, asks "why?" and has each step justified |
| physics | Paul | starts from an experiment or an observation |
| chemistry | Inès | the laboratory: units and safety |
| history | Marc | tells, places in time, compares sources |

`TutorPortrait scene: persona expression: e` draws the portrait as a vector scene, with the
expression `#attentive`, `#happy` or `#puzzled`. The application shows it in the figure pane.

`(Tutor forLearner: l client: c graph: g) dialogueOn: item` opens a dialogue (`open`, then
`say: text`, which answers the teacher's new turns). The learner can:
- **answer**: anything the exercise can read is a real attempt. A right answer is praised, with
  the number of hints used, and a close exercise follows (same kind, next seed). A wrong one is
  answered with "not yet" and the trap it reveals, never with the answer.
- **ask for a hint** ("indice", "aide", "je ne sais pas"): three graded hints. The first gives the
  rule (the notion's objective), the second the classic trap, the third a first step of a checked
  explanation, or the calculation to write.
- **ask for the solution**: before an attempt, the teacher refuses kindly and gives a hint. After
  one, it shows the checked explanation and the answer, then a close exercise.
- **say they are stuck** ("j'en ai marre", "trop dur"): the teacher suggests a pause or an easier
  exercise. It does the same after three wrong answers in a row. "plus simple" gives an exercise
  of a prerequisite.
- **ask anything else**: the model answers in the teacher's voice, in JSON, with a confidence.
  "low" is said ("Je ne suis pas certain : …"). Without a model, the teacher says so and offers a
  hint.

Rules:
- **The solution never comes before an attempt.** `SolutionGuard text: t reveals: item` looks for
  the item's answer in a text: each run of mathematical writing, its sub-runs and the sides of its
  equalities are judged by the item itself. Before an attempt, a reply of the model that gives the
  answer away is dropped (`rejected`) for a built-in line.
- The model gets a summary of the profile (level, audience, tastes, fragile notions), never the
  raw history.
- The welcome says what the teacher remembers (the last misconception, a taste), never how long the
  learner was away. There are no streaks to lose and no reproach.

## Lessons, quizzes and exams

`Lesson builtIn: notion register: r` writes the lesson of a notion in a register:
- `#concrete`: an example before the rule;
- `#standard`: the rule, an example, then you;
- `#formal`: definitions, statement, proof, plus the notion's university reading.
It has the objectives, the traps and two worked examples from the generators (their answers are
computed). `Lesson registerFor: learner` chooses concrete for a child, formal for a student or a
university goal, and standard otherwise.

`(LessonWriter client: c graph: g) write: notion register: r` asks the model for a lesson in JSON,
with the calculations it uses. Every calculation must be a true equality (`Cas`). A model lesson is
`#provisional` until `publish`. Without a model, or when the lesson is wrong, the built-in lesson is
used.

`Quiz for: learner graph: g seed: n` picks five items that measure best: one per notion, for the
notions whose predicted success is closest to one half. Only notions started or ready are used.
`grade:` gives the grade out of 20.

`Exam format: f level: l graph: g seed: n` writes a test:

| Format | Title | Duration | Points per question |
|---|---|---|---|
| `#brevet` | format brevet | 60 min | 2 |
| `#bac` | format baccalauréat | 120 min | 3 |
| `#licence` | partiel, format licence | 120 min | 4 |

- There is one exercise of three questions per domain of the level.
- `answerKey` lists each question's expected answer and points.
- `recompute` computes every answer again, independently of its generator: exact value of the
  task, or solution of its equation, then the item's own check. It answers the questions that do
  not agree (none for a generated test).
- `grade:` applies the rubric: full points for a right answer, half for the right value in
  another form, none otherwise. `gradeOutOf20:` converts to a grade out of 20.
- `gradeWritten: text question: n client: c` has the model grade a written answer against the
  rubric. The points must be within the question's, and the final result of the writing is
  checked by the code: a wrong one keeps at most half the points (the method).

Item statistics and reports:
- `ItemStats of: learners` gives, per kind of exercise, the attempts, the success rate, the
  success by level, the discrimination (success of the better half of learners minus the weaker
  half) and the misconceptions revealed.
- `flagOf:` answers `#reported`, `#tooEasy`, `#tooHard` or `#notDiscriminating` (the last three
  from 20 attempts), or nil.
- `ContentReport item: it text: t learner: id day: d` (or `lesson:`) is the one-click report of an
  error. `ReportBox` keeps reports in memory or in an ObjectDB. A report on a lesson makes it
  provisional again.

## Physics

`st/kernel/99-learnphysics.st` holds the physics: units, simulations, measurements, circuits and
questions whose answers are quantities.

Units and quantities:
- `Units parseUnit: 'km/h'` answers the factor to SI and the dimensions over (m kg s A K mol). It
  reads prefixes (G M k c m µ n p), products (`N.m`, `m·s⁻²`), powers, `/`, and a few named units (N,
  J, W, V, Ω, F, Hz, Pa, min, h, L, °).
- `Units parseNumber:` reads a French or English decimal, with `× 10^n` or `e`, exactly, and counts
  its significant figures. `Units format: x sig: n` writes one back (scientific notation past 1,000).
- `Quantity parse: '2,02 s'` gives the value in SI, the dimensions, the significant figures and the
  unit as written. Bad input raises `LearnError`.

Simulations are deterministic: a fixed step and fourth-order Runge-Kutta, so the same parameters
always give the same numbers.
- `FreeFallSim` (optional linear drag), `InclinedPlaneSim` (friction; no motion when static),
  `PendulumSim` (large angles), `RCCircuitSim`, and `Refraction` (Snell-Descartes, total reflection).
- `timeWhen:` stops at an event (the ground, a distance, a voltage) and interpolates inside the last
  step.
- `samples` and `lines:units:every:` give the table of a run; `PhysicsFigures plot:…` draws it.

Other parts:
- `Measurement`: mean, standard deviation and type A uncertainty of a series, written as
  `(11,00 ± 0,71) s`.
- `CircuitDiagram series:` draws a series circuit (battery, switch, resistor, lamp, capacitor,
  ammeter, motor).
- The physics notions (`KnowledgeGraph physics`): units, Ohm's law, free fall, kinetic energy,
  significant figures, measurement uncertainty, inclined plane, pendulum, refraction, RC circuit.

Questions (`PhysicsGenerator`, `PhysicsItem`). The **free fall** question is a simulation: the
expected time is the simulation's. An answer is judged in this order:
1. unreadable text;
2. a missing unit (a form error);
3. another dimension (misconception `unit-dimension`);
4. a value off by 1,000, 3.6 or 60 (misconception `unit-prefix`);
5. the generator's distractors;
6. the unit asked for, if any;
7. the significant figures (one more or one less is accepted).

Any correct unit is accepted: `2020 ms` is as right as `2,02 s`. `InclineSetting` asks for a setting
(an angle); the answer is checked by running the simulation with it.

## Chemistry

`st/kernel/99-learnchemistry.st` holds the chemistry:
- `PeriodicTable`: the elements of periods 1 to 4 and the usual heavier ones, with exact molar
  masses, and the table as a vector scene.
- `ChemFormula parse:` reads groups, hydrates and charges (`Ca(OH)2`, `CuSO4·5H2O`, `SO4^2-`,
  `Na+`). It gives the composition, the exact molar mass and the Hill writing.
- `ChemEquation parse: 'CH4 + O2 -> CO2 + H2O'` accepts `->`, `→` or `=`, and keeps the written
  coefficients (`given`).
  - `balance` solves the conservation of the elements and of the charge exactly: Gauss-Jordan
    elimination over fractions, then the smallest positive integers. An impossible or ambiguous
    reaction raises `LearnError`.
  - `progressTable:` gives the progress table: x max, the limiting reagent, the final amounts.
- `ChemCorpus all`: more than 200 reactions with their expected coefficients, written without the
  solver. The series are combustions, oxides, metals with an acid, neutralisations, and classic and
  ionic reactions.
- `Molecule`: structural formulas checked against the valences, drawn with single, double and
  triple bonds. The library has twelve small molecules.
- `LabSetup`: the titration and filtration set-ups, drawn.

The virtual laboratory:
- `Titration strongAcid:volume:base:` or `weakAcid:pKa:volume:base:`: the pH comes from the charge
  balance, exact for a strong acid and by bisection for a weak one. The indicator is bromothymol
  blue or phenolphthalein.
- In the application, **Séance › Laboratoire virtuel : titrage** (Ctrl-L) plays it. Pour 5 mL, 1 mL
  or one drop, watch the pH, the indicator's colour and the curve, start again, or switch to a weak
  acid.

Safety: no dangerous real manipulation is ever suggested.
- Every set-up says it is virtual.
- `ChemSafety isSafe:` refuses a text that asks to mix, heat, pour or breathe a hazardous product,
  or to do anything at home.
- The teacher drops such a reply of the model (kept in `rejected`) and says it only suggests virtual
  experiments.

Questions:
- `ChemGenerator`: molar mass, stoichiometry, and titration concentration. Their answers are
  quantities, judged like physics answers. The misconceptions are forgotten indices, forgotten
  coefficients, and the inverted relation at equivalence.
- `BalanceItem`: the answer is the list of coefficients or the balanced equation.
  - Changing a formula is the misconception `balance-subscripts`.
  - A multiple of the balance is a form error.
  - An equation that is not balanced is `balance-partial`.

## History

`st/kernel/99-learnhistory.st` holds the history. Its rule: **every date shown comes from the
corpus**, never from a text.

`SourceCorpus builtIn` has 44 events in seven periods. Each event has a date, keywords, a source (the
title of a French Wikipedia article) and a status:

| Status | Meaning | Shown |
|---|---|---|
| `#checked` | the date was found in the cited article | the date |
| `#provisional` | uncertain, or written by the model | the date, then "(à relire)" |
| `#reviewed` | a person reviewed it | the date |

The corpus was written by a language model (user decision), so no built-in event or text claims a
person's review. The period texts show "(texte à relire)" until a teacher reviews them.

```smalltalk
c := SourceCorpus for: store.                     "with the reviews kept in the store; builtIn without"
c dateTextOf: #bastille.                          "'14 juillet 1789'"
c citationOf: #bastille.                          "'Wikipédia (fr), « Prise de la Bastille »'"
(Timeline corpus: c from: 1700 to: 1820) lines.   "also: scene"
(DatedMap corpus: c at: #bastille span: 300) scene.
(FactChecker corpus: c) check: 'Waterloo date de 1814.'.
```

- `extendFrom: client topic: t` asks the model for a note with its events. It is refused if an event
  has no source, or if a date contradicts the corpus. The events stay provisional until
  `review:`.
- `DocumentStudy` situates a document (nature, author, date, context). The two built-in ones are
  the Declaration of 1789 and the law of 1905.
- `EssayCorrector` corrects a written answer: method, argument, facts and sources. Every year is
  checked against the events its sentence names. With a model, comments whose dates are not the
  corpus's are dropped, as are citations of unknown events.
- `HistoryGenerator` makes date questions (`52 av. J.-C.`, `XVIIIe siècle` are read) and chronologies
  of four events.

In the application, **Histoire** lists the periods. A period shows its timeline; an event shows its
source and its map. "Faire corriger une réponse rédigée" corrects a pasted text.

## Every audience

`AudienceProfile for: learner access: a` chooses among four profiles:

| Profile | Register | A chapter goes |
|---|---|---|
| child | concrete | figure, lesson, a few exercises, with pauses |
| secondary pupil | standard | lesson, worked example, exercises, quizzes, brevet test |
| student (or a university goal) | formal | formal lesson, exercises, university reading, licence test |
| adult (teachers included) | standard | placement test, applied lesson, exercises |

`ChapterPath chapter: Chapter fractions profile: p` gives the steps. In the application, **Le
chapitre « Fractions »** shows the learner's path; lessons and exercises open from it.

`AudienceProfile>>summary` is what the language model gets: audience, register, tone, tastes and
accessibility needs. It holds no name and no history.

**Accessibilité** in the application sets, per learner:
- the size of texts in figures (100 to 200 %) and high contrast in figures (the size of the other
  texts is the terminal's or the desktop's);
- short lines, one idea per line (dyslexia);
- numbers grouped by thousands and also written in words (dyscalculia);
- no time limit, the default.

## Assignments and class

A teacher is a learner whose audience is `#teacher`. Everything below needs a learner store.

- **Devoirs et classe** in the application shows the assignments to do, and what each teacher sees.
- **The learner decides** what a teacher sees: nothing (the default), their progress, or their
  progress and errors. It can be taken back at any time.
- A teacher creates a group, adds learners by their identifier, and gives an assignment: a notion of
  any subject and a number of exercises, the same for everyone.
- The results show each learner who agreed (right answers, mastery) and the group's **frequent errors**
  in words. The others are only counted.
- "Contenus à relire" lists the error reports and the history texts nobody reviewed yet.

```smalltalk
room := Classroom on: store.
room createGroup: '4e-b' name: 'Quatrième B' teacher: 'mme-martin'.
room add: 'ada' to: '4e-b'.
a := room assign: #'fraction-sum' to: '4e-b' count: 4 day: 3 by: 'mme-martin'.
Consent grant: #errors to: 'mme-martin' by: 'ada' in: store.
(room dashboard: a id by: 'mme-martin' graph: a graph) lines.
```

These rules are for people who share one store in good faith. The store has no password: who can open
its directory can read it.

A lesson can be shared live through a replicated session (`docs/croquet.md`): `SharedLesson join:
room at: reflector`. The first to `open:` it leads: `show:` a question, `mark:as:`, `reveal:`. The
others `answer:`. Answers travel to every participant's machine.

The parental role for minors is deferred (user decision). `GuardianPolicy` is its hook: today it allows
the model and sets no time limit.

## Does adapting help?

`LearnEvaluation` gives simulated learners the same number of exercises twice: with the session
planner, and notion after notion in the order of the programme. It runs in child VMs.

```smalltalk
(LearnEvaluation new run: 1000) lines do: [:l | l displayNl].
```

Result with 1,000 simulated learners, 20 sessions of 10 exercises two days apart, 15 notions with
exercises. Notions really known, on average:

| After session | Session planner | Fixed order, whole programme once | Fixed order, 8 exercises a notion, then again |
|---|---|---|---|
| 1 | 3.2 | 2.9 | 3.1 |
| 5 | 6.0 | 4.5 | 5.4 |
| 10 | 9.3 | 6.5 | 7.9 |
| 20 | 13.0 | 9.7 | 9.9 |

With the planner, 973 learners end with more notions than in the first fixed order, and 27 with fewer
(960 and 40 for the second).

This is a simulation: it compares two orders under its hypotheses, and it is not evidence about real
learners. The hypotheses (`SimulatedStudent`):
- an exercise teaches its notion 10 to 25 times out of 100, depending on the learner, and four times
  less while a prerequisite is unknown;
- a known notion gives a right answer 9 times out of 10, an unknown one 2 times out of 10;
- a known notion is forgotten with time, more slowly after each spaced recall;
- the planner sees only the answers, never what the learner really knows.
