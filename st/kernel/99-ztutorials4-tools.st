"Outils : tests, types, fichiers, shell et plans ; parcours anglais, sources uniques exécutées par les tests des tutoriels."
"classe d'exemple du tutoriel des tests : ses tests passent toujours ; abstraite pour la découverte
 (absente de TestSuite all, de test all et de la Recette, qui restent les tests de l'utilisateur),
 mais TutorialStackTest run lance ses trois tests"
TestCase subclass: TutorialStackTest [
  | stack |
  TutorialStackTest class >> isAbstract [ ^true ]
  TutorialStackTest class >> buildTests [ ^(self testSelectors collect: [:s | self selector: s]) asOrderedCollection ]
  setUp [ stack := OrderedCollection new ]
  testPush [ stack addLast: 3. (self expect: stack) to haveSize: 1; include: 3 ]
  testPopOrder [ stack addLast: 1; addLast: 2. (self expect: stack removeLast) to equal: 2 ]
  testEmptyPop [ (self expect: [stack removeLast]) to raise: Error ]
]

Eval [
  | example other page |
  example := TutorialExample id: #testsRun title: 'Run a test class and read the result'
    source: '| result |
result := TutorialStackTest run.
{result isSuccess. result passed size. result failures size. result errors size}'
    check: [:value :session | value = #(true 3 0 0)].
  example browse: TutorialStackTest selector: #testPush.
  other := TutorialExample id: #testsFailure title: 'Read what a failed expectation reports'
    source: '| report |
report := [(TestCase new expect: #(1 2 3)) to equal: #(1 3). nil]
  on: TestFailure do: [:failure | failure messageText].
{report notNil. (report indexOfSubstring: ''+ 2'') > 0.
 ((Is greaterThan: 3) & (Is lessThan: 10)) matches: 7}'
    check: [:value :session | value = #(true true true)].
  other browse: TestCase selector: #expect:.
  page := TutorialPage id: #tests title: 'Testing: TestCase, expectations and the test runner' topic: 'Tools'
    text: 'A test is a method whose name starts with test in a subclass of TestCase. Browse
TutorialStackTest: setUp prepares a fresh stack before every test, and each test runs in its own
instance and process, with a time limit of 5 seconds (change it with the pragma timeout: on a
method). tearDown, if defined, always runs afterwards. run answers a TestResult: isSuccess,
passed, failures, errors and a printable report. (TutorialStackTest declares itself abstract so
that it stays out of the image-wide runs; your own test classes do not need that.)

Write checks fluently: (self expect: value) to equal: 42, to beNil, to include: 3, to haveSize: 4,
to startWith: ''abc''; for a block, to raise: ZeroDivide or to change: [stack size] by: 1. not
inverts a check. A cascade continues the same check: (self expect: x) to beAtLeast: 1; beAtMost: 5.
Is builds composable matchers combined with & and |. A failure says what was expected, what was
obtained and, for collections and texts, a line by line difference. Reports are in French.

In the desktop, the Recette (tests) application shows every test class in a tree, runs a selection
in the background, jumps to the code and reruns a test under the Debugger. In a shell, use
test class: TutorialStackTest, test failed or test matching: ''Stack*''. A test method with
data: #selector runs once per element; give each datum a distinctive printOn:.'
    examples: {example. other}.
  page prerequisites: #(#exceptions). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #typesCheck title: 'Check a declared result type'
    source: '(TypeChecker checkSource: ''Object subclass: TutorialTyped [
  label [ <returns: ''''Integer''''> ^''''text'''' ]
  count [ <returns: ''''Integer''''> ^3 ] ]'')
    collect: [:problem | problem message]'
    check: [:value :session | value size = 1].
  example browse: TypeChecker class selector: #checkSource:.
  other := TutorialExample id: #typesNil title: 'Narrow a value that may be nil'
    source: '| before after |
before := TypeChecker checkSource: ''Object subclass: TutorialName [
  sizeOf: s [ <arg: #s type: ''''String | nil''''> ^s size ] ]''.
after := TypeChecker checkSource: ''Object subclass: TutorialName [
  sizeOf: s [ <arg: #s type: ''''String | nil''''> s isNil ifTrue: [^0]. ^s size ] ]''.
{before size. after size. (TyType ofValue: 3) printString}'
    check: [:value :session | value = #(1 0 'Integer')].
  other browse: TyType class selector: #ofValue:.
  page := TutorialPage id: #types title: 'Gradual types: annotations and the checker' topic: 'Tools'
    text: 'Types are optional and structural, in the spirit of TypeScript. They are written as strings
in pragmas: args: #(''String'') returns: ''Account'', arg: #n type: ''Integer'', var: #t type:
''OrderedCollection<String>'', and ivar: #owner type: ''String | nil'' in a class method named
classTypes. Unannotated code is implicitly any. Types never change execution: an ill-typed method
still compiles and runs; the checker only reports problems.

The first example checks class source text without loading it: label promises an Integer but
answers a String, so there is exactly one problem; count is fine. nil is strict: String does not
accept nil, you must write String | nil, and then only messages understood by nil may be sent
until the value is narrowed. After s isNil ifTrue: [^0] the checker knows s is a String.

The tools use the same checker: each Ctrl-S in the Browser checks the method and shows the first
problem in the status line (compilation is never refused), Alt-Y shows the Types pane, Alt-T or
hovering a name shows its type, the Inspector and the Debugger mark values that break a declared
type, and Tab completion proposes messages of the inferred type. In a shell: typecheck class: Foo
or typecheck file: ''foo.st''. Problems are reported in French.'
    examples: {example. other}.
  page prerequisites: #(#objects). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #filesReadWrite title: 'Write, append and read a file'
    source: '| dir path |
dir := self at: #directory.
path := Fs join: dir with: ''notes.txt''.
Fs write: path with: ''first line'' , String lf.
Fs append: path with: ''second line'' , String lf.
{(Fs read: path) splitLines asArray. Fs exists: path. Fs basename: path.
 ((ls of: dir) collect: [:entry | entry name]) asArray}'
    check: [:value :session | value = {#('first line' 'second line'). true. 'notes.txt'. #('notes.txt')}].
  example prepare: [:session | session prepareDirectory].
  example browse: Fs class selector: #write:with:.
  other := TutorialExample id: #filesErrors title: 'Create directories, find files and handle errors'
    source: '| dir |
dir := self at: #directory.
mkdir parents: (Fs join: dir with: ''src/lib'').
touch file: (Fs join: dir with: ''src/main.st'').
{((find from: dir name: ''*.st'') collect: [:entry | entry name]) asArray.
 Fs isDirectory: (Fs join: dir with: ''src/lib'').
 [Fs read: (Fs join: dir with: ''missing.txt'')]
   on: FileError do: [:error | error code]}'
    check: [:value :session | value = {#('main.st'). true. 2}].
  other prepare: [:session | session prepareDirectory].
  other browse: FileError selector: #code.
  page := TutorialPage id: #files title: 'Files and directories' topic: 'Tools'
    text: 'Fs is the file system interface. Fs read: answers the whole file as a String, write:with:
replaces it, append:with: adds to the end; exists:, isDirectory:, mkdir:, unlink:, basename:,
dirname: and join:with: complete the set. Relative paths are resolved against the current
directory of your process, not of the VM: every process has its own, inherited when it forks.
A failing call signals FileError, whose code is the errno (2: no such file, 13: permission
denied, 17: already exists).

The shell commands are ordinary objects available everywhere: ls of: answers FileEntry objects
(name, size, isDirectory, contents), mkdir parents:, touch file:, rm tree:, cp from:to:,
find from:name: and cat file:. Each answers help: evaluate ls help.

These examples work in a fresh directory created for the tutorial session below
$HOME/.st/tutorial-data and removed by Reset; self at: #directory gives its path. Real files are
real: outside a tutorial, check paths before rm tree:. The tests of this image run against an
in-memory file system, never the real one.'
    examples: {example. other}.
  page prerequisites: #(#streams). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #shellPipes title: 'Filter values with pipes'
    source: '| log errors sizes |
log := ''ok start'' , String lf , ''error disk full'' , String lf ,
  ''ok retry'' , String lf , ''error timeout''.
errors := log ==> grep: ''error'' ==> count.
sizes := #(3 10 2 7) ==> where: [:each | each > 2] ==> sortBy: [:each | each].
{errors. sizes asArray}'
    check: [:value :session | value = #(2 #(3 7 10))].
  example browse: Object selector: #grep:.
  other := TutorialExample id: #shellCommands title: 'Commands are objects'
    source: '| dir path |
dir := self at: #directory.
path := Fs join: dir with: ''app.log''.
Fs write: path with: ''ok'' , String lf , ''error disk'' , String lf , ''error net'' , String lf.
{cat file: path ==> grep: ''error'' ==> count.
 (head file: path lines: 1) splitLines asArray.
 ls class. cat class}'
    check: [:value :session | value = {2. #('ok'). Ls. Cat}].
  other prepare: [:session | session prepareDirectory].
  other browse: Cat selector: #file:.
  page := TutorialPage id: #shell title: 'The shell: Smalltalk as a command language' topic: 'Tools'
    text: 'The shell (S in the desktop menu, or st -i in a terminal) evaluates Smalltalk. Its commands
are objects bound to global names: ls, cd to:, cat file:, find, mkdir, rm, cp, mv, wc, head, tail,
sort, run line: for an external program, env, test, typecheck, outline and agenda. Every command
answers help, and Tab completes messages, global names and paths inside strings.

==> is a pipe: the lowest priority operator, sending each message to the value of everything on its
left. Steps are ordinary messages understood by any value: grep:, grepFixed:, where:, each:,
sortBy:, first:, last:, count, text, writeTo: and exec: for an external filter. A String is seen
as a list of lines. Pipes also work in a Workspace, as in these examples.

In the desktop shell every command runs in the background in its own numbered block (pending,
running, done or failed) and the input line stays free; _3 or _ reuses a result object, and Ctrl-C
interrupts. File names, grep matches and jobs are clickable: Enter or a click opens a menu of
actions. A failing command shows its error in its block, with Show stack and Debug in the menu.'
    examples: {example. other}.
  page prerequisites: #(#files). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #outlineBuild title: 'Build an outline and query its tasks'
    source: '| plan |
plan := Outline title: ''Trip'' do: [:outline |
  outline section: ''Plan'' do: [:section |
    section task: ''Book train'' do: [:task | task state: #done].
    section task: ''Pack''.
    section checklist: ''Bag'' do: [:list |
      list item: ''map'' checked: true.
      list item: ''hat'' checked: false]]].
{plan tasks size. (plan openTasks collect: [:task | task title]) asArray.
 plan progressString. plan tasks first state}'
    check: [:value :session | value = {2. #('Pack'). '[2/4]'. #done}].
  example browse: Outline class selector: #title:do:.
  other := TutorialExample id: #outlineDsl title: 'Advance a task and reload the written outline'
    source: '| plan task copy |
plan := Outline title: ''Trip'' do: [:outline | outline task: ''Pack''].
task := plan tasks first.
task advance.
copy := Outline fromString: plan dslString.
{task state. task isComplete. copy tasks first state. TaskWorkflow default states}'
    check: [:value :session | value = #(#doing false #doing #(#todo #doing #done))].
  other browse: Outline selector: #dslString.
  page := TutorialPage id: #outlines title: 'Outlines: plans, tasks and the agenda' topic: 'Applications'
    text: 'An outline is a tree of objects in the spirit of org mode: sections, tasks, notes, checklists,
tables, code blocks and links. It is written with ordinary messages: title:do:, section:do:,
task:do:, note:, checklist:do: and item:checked:, table:, code:language:. Each builder adds a node,
evaluates its block with it, and answers it. tasks, openTasks, doneTasks and sections query the
tree; progressString counts finished tasks and checked items.

A task moves through its workflow, by default #todo, #doing and #done: advance and retreat change
its state, isComplete tests it. dslString writes the canonical Smalltalk text of an outline and
Outline fromString: evaluates it again, which is how outline files are stored and exchanged.

The Plans application (P in the desktop menu) edits outlines kept in named outline bases, each an
object database: t, s, n add a task, section or note, Space advances a task, e sets a due date.
The Agenda (A) gathers tasks from every base and updates live. An outline imported from a file
is not trusted: its code runs in a sealed container until you choose to trust it.'
    examples: {example. other}.
  page prerequisites: #(#basics). TutorialLibrary register: page
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Cat Error FileError Fs Ls Object OrderedCollection Outline TestCase TutorialExample
  TutorialLibrary TutorialPage TyType TypeChecker"
