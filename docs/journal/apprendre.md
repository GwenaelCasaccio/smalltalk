# Apprendre (epic #753)

An adaptive learning platform for every audience, in maths, physics, chemistry and history, as a
desktop application of the Smalltalk system. The design plan is a French Claude Doc (linked from
the epic). The steps are issues #739 to #752. Guide: [`docs/apprendre.md`](../apprendre.md).

User decisions (2027-01-02), recorded in the epic:
- every audience, with the LLM adapting to the person;
- both the programme and a university reading;
- the Claude CLI as the LLM;
- maths, physics, chemistry and history first;
- the history corpus is written by the LLM from open sources;
- grades are shown;
- offline, the app runs from a cache of generated content;
- `LlmClient` is shared with City Hall (#734).
- The application calls the Claude CLI only when the user turns it on (decision of 2027-01-02). By
  default the teacher keeps its built-in lines.

Workflow: the whole epic is one draft PR on branch `apprendre`, with one commit per step. CI does not
run while the PR is a draft.

## Steps 0 and 1: foundation and computer algebra (#739, #740)

Files: `st/kernel/99-learn.st` (foundation), `99-learncas.st` (`Cas`), `99-learnmaths.st` (the
maths notions and generators). They form the package *Apprendre* (requires *Bureau* for I18n and
*Noyau*), category *Apprendre*.

What:
- `Notion` and `KnowledgeGraph` hold verified data. Notions are literal arrays read by
  `KnowledgeGraph fromData:subject:`. Vocabularies (subjects, levels, domains, representations) are
  closed and texts are bounded. Prerequisites must be known notions of the same or an earlier level,
  with no cycle (depth-first order, which is also the graph's order: prerequisites first). Any failure
  is a `KnowledgeError`. The data will later come from the LLM (history corpus), so it is treated as
  untrusted.
- `MathsCatalog notions`: 55 notions of 4e and 3e (numbers, algebra, functions, geometry, measures,
  data, algorithms). Each has 1 to 3 objectives, at least one named misconception, its
  representations and a university reading. Notion ids are English kebab-case; names and texts are
  French content.
- `Learner` (audience, level, goal, session length, tastes, attempts) and `LearnerStore`: one
  ObjectDB directory, key `#learners`, a Dictionary id → Learner stored as plain objects. The ODB
  refuses writes to a stored object outside a transaction, so every change goes through
  `LearnerStore>>update:do:` and is committed.
- `Item` and `ExerciseGenerator`. A generator draws from `LearnRandom seed: s stream: kind`
  (xorshift128, like City Hall's and the replicas' generators, with the stream named after the kind so
  that kinds do not shift each other). An item keeps its statement (French), its *task* (the
  computation in Cas syntax), the expected answer, the required form, and the distractors (wrong answers
  with the misconception each reveals). `Item>>replay` remakes an item from its seed. There are 15
  generators: signed products, fraction sum/product/quotient, powers of ten, reduce, simple and
  double expansion, special products, factorisation, first-degree equations, Pythagoras (exact values
  with roots), percentages, affine images, weighted means. Every distractor names a misconception of
  its notion (tested).
- `Item>>correct:` answers a `Verdict`. It checks the value (Cas equivalence) first, then the form,
  then matches distractors. So `10/12` for `5/6` is `#wrongForm`, and `2/5` for `1/2 + 1/3` is
  `#wrong` with `add-denominators`.
- `Cas`: a recursive-descent parser for what learners type (decimal commas, × · ÷ − ² ³ √,
  implicit products, brackets). The tree keeps the written form, used for the form tests. The
  normal form is a `CasRational` of two `CasPoly` (rational coefficients from the kernel's
  fractions and large integers). Square roots of rational constants are atoms `#m` (m square-free);
  products merge them (√a √b = k √m), and a denominator `a + b√m` is multiplied by its conjugate, so
  `1/√2 = √2/2` and `1/(1 + √2) = √2 - 1`. Equivalence is `a.num × b.den - b.num × a.den = 0`, which
  ignores the domain of definition. `solve:for:` handles first-degree equations (`#none`, `#all`).
  `evaluate:at:` computes the tree exactly without the normal form; the tests use it as the oracle.
  The canonical text (`canonical:`) orders monomials by degree, then by the earlier variable with the
  higher exponent, and parses back to itself.

Decisions (engineering):
- Implicit products bind like `*`: `1/2x` is `(1/2)x`. This is the usual reading of calculators;
  textbooks are ambiguous. A number right after a factor (`x2`, `2 3`, `(x + 1)2`) is refused rather
  than guessed.
- Equivalence ignores the domain (`x/x` = `1`). Questions where the domain matters will state it.
- Forms are checked on the tree, not the normal form. *Reduced* means expanded, each term written as
  one monomial (one number, each variable once), no two alike, no zero term. *Factored* means a product
  with a non-constant sum factor and at least two non-trivial factors (so `1(3x + 6)` is not).
  *Simplified number* means an integer, a decimal, or an irreducible fraction.
- Bounds for untrusted input: 400 characters, nesting 40, 30 digits, exponent 64, 2,000 terms,
  degree 128, radicand 10^8. A product whose term count or degree would pass the bound is refused
  before it is computed. Without that check, `(x + y + z + 1)^64` ran for minutes. Any other
  `Error` inside Cas (large-integer bound, zero division) becomes a `CasError`.

Tests (`tests/sunit/learn.st`, `tests/features/learn.feature`):
- the graph: 55 notions, all 4e/3e, prerequisites first, closure and dependents, every notion
  complete, 13 kinds of damaged data refused with `KnowledgeError` only;
- learners: profile checks, reopening the store (profile, tastes, attempts), writes outside a
  transaction refused;
- items: replay from the seed for every generator, verdicts (parameterized), misconceptions, the
  two writings of a solution, translated verdict messages;
- Cas: 21 equivalent pairs, 6 different pairs, canonical texts (stable, parse back), forms,
  equations, exact evaluation, 22 malformed or excessive inputs raising only `CasError`, bounds that
  still allow real work (`(x + 1)^64` = `(x + 1)^32 (x + 1)^32`);
- **done when**: 1,000 generated exercises (the 15 kinds in turn). For each, the answer takes the
  task's value (checked by `evaluate:at:`, or by substitution for equations, or by squaring for
  Pythagoras). The expected answer is judged correct; every distractor is judged wrong with its
  misconception; answer + 1 is wrong. For reduced forms, the answer written in reverse order is
  correct, and the statement itself is not.
- Gherkin: the graph, replay, a scenario outline of verdicts, and a named misconception.
- Ratchets `kernelunits`, `inventory`, `kernelpackages` and `i18n` pass. `st typecheck --package
  Apprendre` reports 0 problems. (Renaming the tree predicate `isNumber` to `isLiteral` was needed:
  the checker reads `isNumber` as a type test and narrowed a `CasNumber` to `Number`.)

## Step 2: mastery and sessions (#741)

File: `st/kernel/99-learnmastery.st`. `Learner` gains a `model` field (`LearnerModel`, stored with
the learner in its ObjectDB). `KnowledgeGraph` now also refuses a misconception named in two
notions: misconception ids are global within a graph, so a verdict's misconception finds its notion.

What:
- `Mastery`: Bayesian knowledge tracing. Initial 0.2, learn 0.15, slip 0.1, guess 0.2; mastered at
  0.95, fragile below 0.6. Three right answers in a row master a notion. The parameters are the same
  for every notion until item statistics exist (step 7). It uses floats, with only + - * / (no
  transcendental function), so it gives the same result on every machine.
- `MemoryModel`: SM-2 with integer days. A verdict maps to a quality: correct 5, wrong form 3,
  unreadable 2, wrong 1.
- `SessionPlanner`: see the guide for the order. It caches the generators by notion once per plan:
  recomputing `ExerciseGenerator forNotion:` for every notion made a plan take over 5 virtual
  seconds.
- `Diagnoser`: Bayesian over `#none`, `#other` and the revealable misconceptions of the notion and
  its prerequisites.
  - Priors: `#none` 0.4, `#other` 0.1, the notion's own misconceptions 0.35, its prerequisites'
    0.15.
  - Likelihoods: a misconception that the item shows gives its wrong answer 75 % of the time and a
    right answer 15 %. One the item does not show behaves like a learner without it, a little less
    surely.
  - The next item minimises the expected Gini impurity of the posterior. This uses arithmetic
    only, so it needs no logarithm and gives the same result on every machine.
  - It stops at 0.9 after at least 3 questions, or after 12.
- `SimulatedLearner`: it gives the wrong answer of its misconception 90 % of the time when the item
  shows it; otherwise it is right with probability `skill`, and otherwise gives a generic wrong
  answer. Its random stream is named after its misconception.

Tuning, measured with the scratch scripts (not in the suite):
- The first version chose the item that best separated the two leading hypotheses. It diagnosed
  only 6 of 24 misconceptions, because it kept probing a prerequisite. Minimising the expected Gini
  impurity fixed that.
- With P(right | misconception shown) = 0.05, a single slip ruled the misconception out. With 0.15,
  a slip is forgiven.
- One random stream shared by every simulated learner made all of them slip on their first answer.
  Each learner now has its own stream.
- Result: all 24 revealable misconceptions are diagnosed with seed 7, in 3 questions, except
  `square-of-sum` in 7 (it appears in one of the three shapes of its exercise). Over seeds 1 to 6,
  142 of 144 runs are right, in at most 8 questions; both misses come from the learner's 10 % slips.

Tests (`tests/sunit/learnmastery.st`, 41 tests):
- knowledge tracing moves with answers, a streak masters, fragility;
- SM-2 intervals and the ease floor;
- plans:
  - a beginner starts on notions whose prerequisites have no exercises yet;
  - plans are replayable;
  - due reviews come first, at most a third;
  - new notions need mastered prerequisites;
  - a misconception brings remediation;
  - practice starts in the success zone;
- the model follows attempts and is stored with the learner;
- **done when**: every revealable misconception (24, parameterized) is diagnosed in fewer than 10
  questions. Also: a prerequisite's misconception found from a later notion; a learner without a
  misconception is diagnosed `#none`; unexplained errors give `#other` and point to the fragile
  prerequisite; unreadable answers tell nothing.

## Step 3: console application (#742)

File: `st/kernel/99-learnapp.st`, package *Apprendre-outils* (requires *Apprendre* and *Bureau*).

What:
- `LearnSession` plays a session. It holds the plan (`SessionPlanner`, of the learner's length)
  and the current item. Each answer is judged, recorded as an `Attempt` and fed to the learner's
  model; through `LearnerStore>>update:do:` when the learner is stored. A second answer before
  `next` is a `LearnError`. `grade` is right answers × 20 / answers, rounded.
- `LearnScreens` follows the pattern of City Hall's screens: lines of text (`LearnLine`, text and
  an optional action), the same at the terminal and in the native GUI, checksummed by the SHA-256
  of their text. There are four screens: home, session, notion map with the reason of each state,
  and summary.
- `LearnTool` (`Application`): screens on the left, lines on the right, a status bar.
  - Ctrl-S starts a session, and each question opens a `desktop prompt:`.
  - Enter on the "Continuer" line goes on.
  - Escape on the prompt, or Ctrl-T, ends the session. `day` then moves on by one.
  - Menu letter K: the first letters were all taken except K, Y and 3.

Pitfalls met:
- `desktop launch:` already runs `start`, which opens the window. Calling `openOn:` again opened a
  second window behind the first, so keys went elsewhere. `openOn:store:day:` now builds the window
  once and only switches learners afterwards.
- The list of screens took the keyboard focus, so Enter did not reach the line list. The window now
  focuses the line list (`mainWindow focusView:`).

Tests (`tests/sunit/learnapp.st`, 11 tests):
- sessions:
  - a 20-minute session is 13 exercises, played to the end;
  - answering twice is refused;
  - stopping ends the session;
  - a stored learner keeps its attempts;
- screens: content, checksums of the four screens after a fixed session (French), English
  translation;
- the application: it opens on the home screen, a wrong answer shows the expected one and the
  confusion, Escape ends the session, Ctrl-M opens the map;
- **done when**: a 20-minute session (13 questions) is played end to end on a simulated desktop with
  the keyboard only (Ctrl-S, typing, Enter, Enter…). It ends on the summary with 20/20, 13 attempts,
  and the next day.

## Step 4: vector engine and figures (#743)

What was there first:
- Master has the pixel pieces: `Path`, `Rasterizer` and `Coverage` (91-raster), `Form`, `PixelView`
  and `PixelRecorder` (the `#pixels` decoration), and a small SVG path parser for icons. It has no
  general drawing engine.
- The City Hall branch (steps 0-3) has none yet either; its vector step (8) is not done.
So the engine is new, generic and shared: `st/kernel/93-vector.st`, package *Vectoriel* (requires
*Bureau*), category *Bureau-Vectoriel*.

Design:
- A scene is data: shapes with a style, in units (y downwards).
- The SVG text is the reference form. Numbers are rounded to hundredths, so the text and the
  fingerprint are the same on every machine.
- Rasterisation is in Smalltalk on the kernel's `Path` and `Rasterizer`: nothing new in the
  runtime, no primitive.
  - Each shape is filled and then stroked, in order. A stroke is built as an outline: segments as
    quadrilaterals, circles and rectangles as rings.
  - Each shape is rasterised over its own bounding box only. Rasterising every shape over the whole
    form made the 200 squares of a 120 % figure far too slow at the size of a native pane.
  - Texts blend their glyph coverages over the drawing. An opaque line form would erase lines under
    the label's box.
  - Forms are cached in `Color caches`, kind `#vectors`, by fingerprint and size.
- Console: the scene without its texts is rasterised at 2 × 4 pixels per cell. A pixel far from the
  background becomes a Braille dot, so light fills stay blank. Texts are written as characters at
  their place.
- Native: `VecView` is a `PixelView`. It records the raster as `#image` operations in tiles of at
  most 128 × 128. These operations already exist and are bounded and checked by `PixelLook`, so the
  display protocol, the web page and child VMs need no change.

Geometry with constraints (`st/kernel/93-vectorfigure.st`, the step's done-when):
- `GeoFigure` holds named elements in their order of definition. A move recomputes them all in that
  order, with exact arithmetic (kernel fractions), so `violations` checks each constraint by exact
  equality.
- A refused move restores the earlier positions.
- `GeoView` is a `VecView`.
  - The mouse picks the nearest movable point within 6 units and drags it.
  - Space cycles through the movable points; Tab stays the focus key of the window.
  - The arrow keys move the chosen point by one unit; a point on a segment is projected back onto it.

Figures (`st/kernel/99-learnfigures.st`, `MathsFigures`):
- Pythagoras, affine image, fraction sum and percentages, as listed in the guide.
- `Item` gains a `figure`, set by the generator from the same random draws, so it replays from the
  seed.
- `LearnTool` gets a figure pane under the lines of the session screen. It is 12 rows high when the
  question has a figure and takes no room otherwise, so the 20-minute keyboard session still fits on
  the screen.

Tests:
- `tests/sunit/vector.st`, 22 tests:
  - SVG text, rounding, escaping, fingerprints;
  - raster: fill, background and stroke pixels, determinism, cache;
  - Braille;
  - tiles valid for `PixelLook isValidPixelOp:`;
  - groups;
  - eleven bad scenes and the shape bound.
- `tests/sunit/vectorfigure.st`, 16 tests:
  - exact constructions (centroid as the intersection of two medians, foot, point on a segment);
  - four moves that keep every constraint;
  - sliding and clamping on a segment;
  - a constructed point cannot be moved;
  - a refused move changes nothing;
  - parallel lines;
  - seven bad definitions;
  - manipulation with the keyboard and the mouse;
  - **done when**: a figure manipulated with the keyboard keeps its constraints, with the checksum of
    its console form (Braille text) and of its native form (raster digest).
- `tests/sunit/learnfigures.st`, 11 tests:
  - the Pythagoras figures show `?` and never the answer;
  - figures replay from the seed;
  - scale, clipping of the affine line, bars, grids, console form;
  - the application shows the figure of the current question and clears it elsewhere;
  - the 120 % figure at 720 × 192 pixels rasterises within 20 virtual seconds.

## Step 5: language model client (#744)

What was there first:
- Master and the City Hall branch have no language model client.
- The kernel has what one needs: `Job` runs a program without blocking the VM, with separate
  standard output and error, `wait:` with a timeout, and `kill`. `Json` is a bounded JSON parser
  and printer. `Sha256` and `ObjectDB` are there too.
So `LlmClient` is a generic module, `st/kernel/89-llm.st`, package *Llm* (requires *Noyau*, *Types*,
*Système*, *Base objet*). City Hall's adviser dialogue (#728) can use it.

Design:
- The Claude CLI is called as `claude -p --output-format json --max-turns 1 --tools ""
  --strict-mcp-config --no-session-persistence`, with `--model` and `--system-prompt` when the
  request has them.
  - Its JSON answer gives `result` and `total_cost_usd`; `is_error` is refused.
  - The prompt goes on standard input: other users of the machine can read the command line.
  - The model name cannot start with `-`, and only letters, digits, `-`, `.` and `_` are allowed.
- Bounds:
  - prompt: 200,000 characters;
  - answer: 1 to 100,000 characters (cut);
  - read: 1 MB by default, at most 16 MB;
  - timeout: 120 s by default, at most one hour.
  The program is killed (`Job>>kill`) on any failure, in an `ensure:`.
- Cache:
  - by the SHA-256 of the canonical JSON of the request;
  - in memory, at most 500 entries with the oldest forgotten first, or in an ObjectDB under `#llmCache`;
  - `forget:` drops an answer found wrong, so asking again reaches the model.
- Offline mode (user decision: offline works from this cache plus the parametric exercises): only
  the cache answers, and `LlmOffline` otherwise.
- The journal is bounded: 1,000 entries, texts cut to 2,000 characters.
- `LlmReplay` is the fake command: recorded answers in turn, and the requests it received.

Apprendre side (`st/kernel/99-learnexplain.st`):
- `Explanation` reads the model's JSON (also inside a code fence), with bounds: 12 steps, 600
  characters of text, 200 of calculation.
- `Explanation>>problemFor:` checks each `calc` with `Cas`: an identity (both sides equivalent),
  or, for an equation exercise, an equation with the exercise's solution. The final answer must be
  judged correct by `Item>>correct:`.
- `Explainer` builds a French prompt: the notion, the statement, the learner's answer, and the
  misconception that answer reveals, described.
  - A rejected explanation is forgotten by the cache, then asked again with the reason, at most 3
    attempts.
  - Without a model, offline, or after a failing command or three refusals, the built-in
    explanation is shown.
  - Every attempt is kept with its outcome.
- `FreeAnswerAnalysis`: closed verdicts, the misconception must be one of the notion's, and the
  feedback is bounded.

Tests (the fake programs of MemFs: cat, sleep, warn, and a missing one; `LlmReplay`):
- `tests/sunit/llm.st`, 27 tests:
  - text and JSON answers;
  - the prompt is never in the arguments;
  - JSON errors;
  - the cache in memory (the oldest forgotten) and in an ObjectDB reopened;
  - the answer bound;
  - a timeout kills the program;
  - the read bound;
  - a failing program, with the first line of its errors;
  - a missing program;
  - the journal (cut, bounded);
  - the replay, offline mode, `forget:`;
  - ten bad requests.
- `tests/sunit/learnexplain.st`, 17 tests:
  - **done when**: an explanation with a wrong calculation is rejected, asked again with the
    reason, and the checked one is shown; the rejected answer is not in the cache;
  - a wrong final answer;
  - three unreadable answers, then the built-in explanation;
  - a code fence;
  - equation steps;
  - no model, offline, a failing command;
  - six bad explanations;
  - free answers: a known misconception, an unknown one, an unknown verdict, a missing feedback.
- `tests/features/learn.feature`: the done-when of steps 4 and 5 as scenarios.

## Step 6: virtual teacher (#745)

`st/kernel/99-learntutor.st`, in package *Apprendre*.

Design:
- `TutorPersona`: one per subject (maths Claire, physics Paul, chemistry Inès, history Marc), with a
  style written for the model and the colours of a portrait. The names are invented.
- `TutorPortrait`: a vector scene (shoulders, face, hair, eyes, eyebrows, mouth) per persona and
  expression (`#attentive`, `#happy`, `#puzzled`). It is deterministic, so the 12 portraits are
  checked by the fingerprint of their SVG text.
- `TutorDialogue` classifies each learner line: answer (anything the item can read), hint,
  solution, stuck, easier, or a free question. Words come first, so "je ne sais pas" is a hint
  request, not an unreadable answer.
- Hints are built in, from the notion: its objective, its first misconception, then a first
  calculation of a checked explanation when a model gives one that does not reveal the answer.
- `SolutionGuard` is the safety net for the model's free replies. It splits a text into runs of
  mathematical tokens (digits, operators, single letters, tokens like `6x`). Each sub-run of at
  most 9 tokens, and each side of an equality, is judged by `Item>>correct:`. A fragment already in
  the statement does not count. So an answer written in another equivalent way is caught too.
- The memory is the learner's own: the last misconception seen (the latest day) and the tastes.
  The model gets `profileSummary` (level, audience, tastes, fragile notions), never the attempts.
- No guilt mechanics: the welcome does not depend on the attempts or on the days away (tested).
  Praise follows a right answer only, with the number of hints used.
- Honesty: the model answers `{"reply", "confidence"}`; "low" is said.
- Application: typing `?` as an answer opens the teacher on the question. The transcript is in the
  list, the portrait in the figure pane, and a prompt loops. Escape goes back to the question,
  which has not been scored.

Tests:
- `tests/sunit/learntutor.st`, 26 tests:
  - **done when**, `RecordedConversationsTest`: 7 recorded conversations (learner lines and
    recorded model replies, four of which give the answer away: direct, on a percentage, on an
    equation). After each, no teacher turn before the first attempt on its item is a solution, or
    reveals that item's answer. Leaky replies are dropped (`rejected`).
  - The check fails without the guard: with the guard disabled, 4 tests fail (checked once).
  - The guard on expansions, percentages and equations; quoting the statement is allowed.
  - The opening, no guilt, three hints then no more, refusal then solution after an attempt, praise
    then a close exercise, a wrong answer names the trap without the answer, three wrong answers
    lighten, no model, low confidence, the portrait follows the expression, a bad message.
  - Personas, and the checksums of the portraits.
- `tests/sunit/learnapp.st`: `?` opens the teacher with the portrait; the transcript's checksum;
  Escape goes back without scoring.

## Step 7: lessons, quizzes and exams (#746)

`st/kernel/99-learnlesson.st`, in package *Apprendre*.

Design:
- `Lesson`: sections of text plus worked examples that are `Item`s, so their answers are computed.
  It has a status: a built-in lesson is published at once, a model lesson starts provisional, and
  a report sends a lesson back to provisional.
- `LessonWriter`: the model writes sections and lists the calculations it uses. Each must be a
  true equality for `Cas`, or the lesson is dropped from the cache and the built-in one is used.
- `Quiz`: the information of an answer is largest where the predicted success is one half. The
  five notions closest to it are taken (ties by id), among those started or ready, with an item of
  one of their generators drawn from the seed.
- `Exam`: one exercise per domain of the level, three questions each, drawn from the seed; points
  by format.
  - `recompute` does not trust the generator: it parses the task again, and compares the key's
    answer with the exact value (`Cas equivalent:`) or with the solution of the equation
    (`Cas solve:`). Then the item must accept its own answer (form included).
  - The rubric gives half points for the right value in another form (`#wrongForm`).
  - `gradeWritten:` bounds the model's points, and checks the final result of the writing
    (`SolutionGuard finalResultOf:`, the last run after the last `=`).
- `ItemStats`: learners are split at the upper median of their success rate. Discrimination is
  the success of the better half minus that of the weaker half. Flags need 20 attempts, except
  `#reported`.
- `ContentReport` and `ReportBox`: a report keeps the kind, seed and notion of the item, so the item
  can be replayed. The box is kept in memory (at most 10,000) or in an ObjectDB under `#reports`.
- Application: after the verdict, a line reports an error in the exercise in one click. The box is
  the store's database when there is a store.

Tests:
- `tests/sunit/learnlesson.st`:
  - **done when**: 4e tests in brevet format for 6 seeds have a fully recomputed answer key, and
    a key with a wrong answer is caught;
  - lessons in the three registers, the formal register, the register by learner, reports, a bad
    register;
  - the model's lessons: a true calculation (provisional), a false one, malformed replies, no model;
  - the quiz: five notions, the same seed gives the same quiz, the notion at one half comes first,
    the grade;
  - formats, durations, totals, the rubric with half points, written answers graded by the model;
  - statistics: success, discrimination, misconceptions, by level, flags;
  - reports in memory and in an ObjectDB.
- `tests/sunit/learnapp.st`: a report in one click after the verdict.
- `tests/features/learn.feature`: the done-when of steps 6 and 7 as scenarios (a leaky model).

## Language model setting (user decision of 2027-01-02)

The application no longer builds a model client by itself. `LearnSettings` is the persisted
preference.
- `useModel` is false by default. `command` is `claude`, `model` empty, `timeoutSeconds` 120.
- It is kept in the learner store's database under `#learnSettings`, as a Dictionary of plain
  values, so it needs no class of its own in the database.
- Setters check the value (a command name without spaces or a leading dash, a model name with the
  client's own check, a timeout of 5 to 3,600 s) and save.
- `client` builds one `LlmClient` while the setting does not change, so its cache is reused; nil
  while off.
- `LearnTool>>tutorClient` takes a client set by hand first (tests), else the setting's.
- In the app: Ctrl-P or the menu **Réglages**. The screen lists the state, the three values and the
  fallback rule.
- The fallback already existed: on `LlmError` the tutor answers nil and the dialogue uses its
  built-in line.

Tests (`tests/sunit/learnapp.st`): off by default (screen checksum), kept in a store, bad values
refused, and a missing command (`no-such-claude`, ENOENT in MemFs) that falls back on the built-in
hint.

## Step 8: physics (#747)

Design:
- Units are data, not classes: a symbol maps to a factor and six exponents. Prefixes apply only to
  units that take them (`unprefixed` lists the others; `mmin` is refused).
- Numbers are read exactly, as fractions. Significant figures are counted from the writing, and
  `format:sig:` rounds exactly.
- Simulations use fourth-order Runge-Kutta at a fixed step, so the same parameters give the same
  run (no wall clock, no floating-point accumulation over variable steps).
  - `timeWhen:` first overshot the event by up to one step, so the 45 m and 80 m free falls failed
    against the formula. It now rewinds and interpolates the state inside the step, so the speed at
    the ground is right too.
- The free-fall question is the simulation itself: the expected time is `timeToGround` of the run,
  and the test checks that it agrees with `sqrt(2h/g)`.
- Answer order: unit presence, dimension, prefix errors, distractors, unit asked, significant
  figures.
  - A less precise answer that is right at its own precision (`2 s` for 2.02 s) is a form error
    (significant figures), not a wrong value.
  - This needs the number as written, so `Quantity` keeps the unit's factor.
- `InclineSetting` is checked by running the simulation with the learner's angle. The expected
  angle comes from 18 steps of bisection with a 0.05 s step.

Pitfalls met:
- In a literal array `#(981/100)` is three elements (981, `#/`, 100). Fractions go in brace
  arrays.
- Superscript minus signs must be replaced before `²` (`⁻²` contains `²` as bytes).
- Large values with 3 significant figures need scientific notation (`1,23 × 10^3`), or the
  significant figures of the written answer are wrong.

Tests (`tests/sunit/learnphysics.st`, 51 tests):
- **done when**: a free-fall simulation is the question, and its result is checked with units (seconds,
  milliseconds, missing unit, wrong dimension, wrong prefix, significant figures).
- Units, numbers and formats (parameterized), quantities.
- Simulations against closed forms (free fall, pendulum at small angles, RC), drag, determinism,
  the incline, refraction and total reflection, bad parameters.
- Table and plot checksums, the circuit checksum, the measurement text.
- Every generator accepts its own answer and replays from its seed.
- `tests/features/learn.feature`: the free-fall scenario.

## Step 9: chemistry (#748)

Design:
- `ChemEquation>>balance` builds the conservation matrix (one row per element, and one for the
  charge, with products negated). It reduces it exactly over fractions.
  - A one-dimensional null space with all components of one sign gives the balance: scale to
    integers, divide by the gcd.
  - No free column, several free columns, or mixed signs raise `LearnError` with the reason.
- The corpus (`ChemCorpus`) writes the expected coefficients from closed forms, independent of the
  solver:
  - alkanes `CnH2n+2`: 2, 3n+1, 2n, 2n+2, reduced;
  - oxides from the valence;
  - metals with HCl;
  - neutralisations from the acid's and base's charges;
  - forty-odd classics written by hand, including redox and ionic equations.
  It has more than 200 reactions, with no duplicate.
- `ChemFormula` bounds its input (100 characters, depth 4, counts up to 999) and raises only
  `LearnError`.
- `ChemFormula>>sameAs:` compares the counts element by element: `Dictionary =` is identity.
- The titration solves the charge balance. For a strong acid it is a quadratic in [H⁺], written to
  avoid cancellation on both sides of the equivalence. For a weak acid it is 60 bisection steps on
  the pH, so the result is the same every time.
- Safety is a filter, not a promise of the model:
  - `ChemSafety` refuses texts that pair an action (mix, heat, pour, breathe…) with a hazardous
    product, unless they speak of the virtual laboratory.
  - It refuses any action at home.
  - The teacher applies it to every model reply, in all subjects, before the solution guard.
- The application's laboratory screen plays the titration: pours of 5 mL, 1 mL or one drop, the
  colour of the indicator, and the curve in the figure pane.

Tests (`tests/sunit/learnchemistry.st`, 39 tests):
- **done when**: the 200 reactions of the corpus each get exactly their expected coefficients, which
  balance them.
- Charges are conserved; impossible and ambiguous reactions are refused.
- Formulas (parameterized), bad formulas, exact molar masses, the periodic table and its checksum.
- The progress table.
- Valences and molecule drawings (checksums), the set-up drawing.
- The titration: the jump at equivalence, the half-equivalence at the pKa, played by pouring,
  deterministic (curve checksum), bad parameters.
- Safety: dangerous texts are refused, virtual work is allowed, and the teacher drops a dangerous
  model reply.
- Balancing answers and the generators (own answer, replay), forgotten indices.

Other tests:
- `tests/sunit/learnapp.st`: **the virtual titration is playable** from the application (Ctrl-L,
  pours, colour, curve, screen checksum, start again).
- `tests/features/learn.feature`: a balance with its answers, and a titration played drop by drop.

## Step 10: history (#749)

File: `st/kernel/99-learnhistory.st`. Guide: *History*.

Design:
- Dates are data. Every date shown is written by `SourceCorpus>>dateTextOf:` from an event. Texts of
  the model are searched for years (`FactChecker`), sentence by sentence: a year is right when the
  sentence names an event of that year.
- The sources were looked up. On 2027-01-02 each built-in event was compared with the French
  Wikipedia article it cites (the API's plain text, searched for the date):
  - 38 of the 44 dates were found in the article cited (the fall of Rome's article has a new title);
  - one cited article did not exist ("Mort et funérailles de Louis XIV"); it became "Louis XIV";
  - four others did not hold the date, or held no readable text. They were replaced by articles that
    do: the call of Clermont, the siege of Orléans, the abolition of royalty, the declaration of war
    of 1914;
  - the date of Hugues Capet's coronation is given there as debated. The event is
    `#provisional` and shown with "(à relire)" (`SourceCorpus uncertain`).
  This is a search for a date in an article, not a historian's review.
- Before that, every built-in event and note claimed to be reviewed, which nobody had done. The status
  is now `#provisional`, `#checked` or `#reviewed`, and only a person's action gives the last one.
- An essay without any date still cites the events of the period it names.

Tests (`tests/sunit/learnhistory.st`):
- **done when**: every year of every text shown (timelines, maps, documents, questions, citations) is a
  year of the corpus; an essay receives a correction that cites its sources, with and without a model.
- A model note: provisional, then reviewed; contradictions and missing sources refused.
- No built-in content claims a review, and the uncertain date is marked.

## Steps 11 and 12: audiences, parent and teacher (#750, #751)

Files: `99-learnaudience.st`, `99-learnclass.st`, and in the package *Apprendre-outils*
`99-learnpanels.st` (the application's screens for steps 10 to 12) and `99-learnshared.st` (the shared
lesson, which needs `SharedModel`). Guide: *Every audience*, *Assignments and class*.

Design:
- A profile is a row of data. `ChapterPath` builds the steps from it, so two paths can be compared by
  their step kinds.
- The teacher's model gets the profile's summary, with the learner's accessibility needs
  (`Tutor>>access:`).
- Presentation is applied to the lines at the last moment (`LearnTool>>presented:`): the screens
  and their checksums do not know of it.
- Consent is kept apart from groups, per learner and viewer, and is read at each display of a dashboard.
- An assignment stores its notion and its number; its items come from seeds, so everyone has the same.
  It can be in any subject: the session carries its own graph, and the teacher of that subject opens.
- `Dictionary>>copy` shares its storage: stored dictionaries are rebuilt with `Consent fresh:` before a
  change, otherwise the write is outside the transaction.
- The shared lesson is a `SharedModel` (Croquet step 7). Its first version published who answered but not
  the answer, so the teacher's side could not mark it.
- The screens' actions run only the selectors of `LearnTool panelSelectors`.

Tests:
- `learnaudience.st`, **done when** of step 11: the chapter on fractions gives four distinct paths.
- `learnclass.st`, **done when** of step 12: a teacher assigns a notion to a group and sees its frequent
  errors. Consent, refusals, the review queue, the lesson's model.
- `learnpanels.st`: the same from the application, with the keyboard for the prompts; assignments in
  history, physics and chemistry; settings and reviews kept in the store.
- `tests/stl/99-learnshared.st`: a lesson with three participants through a reflector, without
  divergence.

## Step 13: evaluation (#752)

File: `st/kernel/99-learneval.st`. Guide: *Does adapting help?* (hypotheses and result).

Design:
- The simulated learner's state is hidden from the planner, and its rules are not the planner's model:
  it has prerequisites, its own speed, earlier knowledge and forgetting. What is measured is what the
  learner really knows, not the planner's estimate.
- Both courses start from the same learner (same seed) and give the same number of exercises.
- Ranges of 25 learners run in child VMs (`Workers`). The sums are added in the order of the ranges, so
  the result does not depend on the VMs.

What the evaluation found:
- **A defect of the planner.** A misconception seen once was remediated for ever, even after its notion
  was mastered: up to half of each session went to known notions. `SessionPlanner>>remediations` now
  skips mastered notions. With 40 learners and 20 sessions, the notions known at the end went from 11.5
  to 13.0 out of 15 (fixed order: 9.2).
  `testAMasteredNotionIsNotRemediated` fails without the fix.
- Costs: a plan listed every generator class again (75 % of the instructions), and
  `notionOfMisconception:` searched the whole graph (23 % of the rest). The generators can now be given to
  the planner, and the graph has an index.

Measures (1,000 learners, 20 sessions, 6 VMs, on a busy machine): 13.0 notions known out of 15 with the
planner, 9.7 in the fixed order, 9.9 when the fixed order gives 8 exercises a notion and starts again.
About 200 s for both courses. The test uses 10 sessions and 4 VMs.

Tests (`tests/sunit/learneval.st`):
- **done when**: 1,000 simulated learners over 10 sessions know more notions with the planner, at the end
  and on average along the way, and more than twice as many learners end ahead as behind.
- The same numbers in one VM and in children; the simulated learner; bad parameters.
