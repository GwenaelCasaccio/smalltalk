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
