"Langage : nombres, exceptions, streams et processus ; parcours anglais, sources uniques exécutées par les tests des tutoriels."
Eval [
  | example other page |
  example := TutorialExample id: #numbersExact title: 'Exact integers and fractions'
    source: '{7 / 2. (1 / 3) + (1 / 6). 6 / 3. 30 factorial.
 (SmallInteger maxVal + 1) class. (SmallInteger maxVal + 1 - 1) class}'
    check: [:value :session | value = {7 / 2. 1 / 2. 2. 30 factorial. LargePositiveInteger. SmallInteger}].
  example browse: Integer selector: #/.
  other := TutorialExample id: #numbersFloat title: 'Floats, mixed arithmetic and rounding'
    source: '{0.1 + 0.2 = 0.3. ((0.1 + 0.2) - 0.3) abs < 1.0e-9. 0.5 = (1 / 2).
 2.7 floor. 2.5 rounded. -7 // 2. -7 \\ 2. -7 rem: 2. (2 / 3) asFloat}'
    check: [:value :session | value = {false. true. true. 2. 3. -4. 1. -1. 0.6666666666666666}].
  other browse: Float selector: #rounded.
  page := TutorialPage id: #numbers title: 'Numbers: integers, fractions and floats' topic: 'Language'
    text: 'Numbers are objects and arithmetic is message sending, but you rarely choose a class yourself:
results move between kinds when needed. SmallInteger holds values up to SmallInteger maxVal
directly in the word. A result beyond that becomes a LargePositiveInteger or LargeNegativeInteger,
and comes back to SmallInteger when it fits again. 30 factorial is exact.

Dividing integers that do not divide evenly gives an exact Fraction: 7 / 2 prints (7/2), and
(1 / 3) + (1 / 6) is (1/2). A fraction is always reduced; 6 / 3 is the integer 2. Dividing by zero
signals ZeroDivide. Use // and \\ for integer division and remainder rounded towards negative
infinity, quo: and rem: to round towards zero: -7 // 2 is -4 but -7 quo: 2 is -3.

Floats are IEEE doubles, most of them immediate like small integers. 0.1 + 0.2 = 0.3 is false
because neither value is exact in binary: compare floats with a tolerance. Mixing kinds converts to
the more general one (integer, then fraction, then float), and equality follows the same rule, so
0.5 = (1 / 2) is true. rounded rounds halves away from zero; floor, ceiling and truncated give
integers. printString: 16 writes another base. Large integers are limited to about 79,000 digits.'
    examples: {example. other}.
  page prerequisites: #(#basics). TutorialLibrary register: page
]

Eval [
  | example other third page |
  example := TutorialExample id: #exceptionEnsure title: 'Handle an error and always clean up'
    source: '| log |
log := OrderedCollection new.
[[log add: #body. 1 / 0. log add: #notReached]
  ensure: [log add: #cleanup]]
    on: ZeroDivide do: [:error | log add: #handled].
log asArray'
    check: [:value :session | value = #(#body #handled #cleanup)].
  example browse: BlockClosure selector: #ensure:.
  other := TutorialExample id: #exceptionResumeRetry title: 'Resume a warning, retry after a failure'
    source: '| attempts resumed retried |
resumed := [(Warning signal: ''use the default?'') + 1]
  on: Warning do: [:warning | warning resume: 41].
attempts := 0.
retried := [attempts := attempts + 1.
    attempts < 3 ifTrue: [1 / 0].
    attempts]
  on: ZeroDivide do: [:error | error retry].
{resumed. retried}'
    check: [:value :session | value = #(42 3)].
  other browse: Exception selector: #retry.
  third := TutorialExample id: #exceptionSelect title: 'Choose which errors to handle'
    source: '[[nil foo] on: ZeroDivide do: [:error | #wrongHandler]]
  on: MessageNotUnderstood do: [:error |
    {error class name. error message selector. error messageText}]'
    check: [:value :session | value = {#MessageNotUnderstood. #foo. 'doesNotUnderstand: foo'}].
  third browse: Exception selector: #messageText.
  page := TutorialPage id: #exceptions title: 'Exceptions: ensure, resume, retry and pass' topic: 'Language'
    text: 'An exception is an object signaled up the chain of senders. on:do: handles the classes you
name, including their subclasses; a comma joins several classes (ZeroDivide, TutorialError).
The handler block receives the exception: messageText, class and, for MessageNotUnderstood, the
message that failed. Handle only what you expect; an unhandled error opens the Debugger.

The handler runs before the stack unwinds. ensure: always runs its block afterwards, whether the
protected block finished, returned or failed; ifCurtailed: runs only when it did not finish.
The first example records #body, #handled, then #cleanup: the handler comes first.

A handler ends in one of several ways. Its value becomes the value of on:do: (or use return:).
retry evaluates the protected block again, so change something first to avoid a loop. pass and
signal hand the exception to an outer handler. resume: continues where the exception was signaled,
with a value: only for resumable exceptions such as Warning. Resuming an Error signals
IllegalResumeAttempt from the handler: use return: or retry instead. Define your own class with
Error subclass: MyError [ ] and signal it with MyError signal: ''message''.

Inside a block, ^ returns from the method that created the block (in a Workspace, from the
evaluation), unwinding through ensure: blocks.'
    examples: {example. other. third}.
  page prerequisites: #(#tools). TutorialLibrary register: page
]

Eval [
  | example other third page |
  example := TutorialExample id: #streamWrite title: 'Build text with a WriteStream'
    source: '| out |
out := WriteStream on: String new.
#(3 4 5) do: [:each | out print: each * each]
  separatedBy: [out nextPutAll: '', ''].
out nextPutAll: '' = ''; print: 50; nextPut: $!.
out contents'
    check: [:value :session | value = '9, 16, 25 = 50!'].
  example browse: Stream selector: #print:.
  other := TutorialExample id: #streamRead title: 'Read fields with upTo:, peek and next:'
    source: '| in |
in := ''key=value;next'' readStream.
{in upTo: $=. in peek. in next: 5. in skipTo: $;. in upToEnd. in atEnd. in next}'
    check: [:value :session | value = {'key'. $v. 'value'. true. 'next'. true. nil}].
  other browse: ReadStream selector: #upTo:.
  third := TutorialExample id: #streamPrint title: 'printString for programmers, displayString for people'
    source: '{''abc'' printString. ''abc'' displayString.
 #sym printString. #sym displayString.
 (3 / 4) printString. 255 printString: 16}'
    check: [:value :session | value = #('''abc''' 'abc' '#sym' 'sym' '(3/4)' 'FF')].
  third browse: Object selector: #printOn:.
  page := TutorialPage id: #streams title: 'Streams: building and reading text' topic: 'Language'
    text: 'A WriteStream accumulates elements into a growing buffer; contents returns what was written.
Prefer it to repeated , concatenation in a loop, which copies the whole string every time.
nextPutAll: writes a string, nextPut: one character, print: the printString of any object and
display: its displayString; space, tab and nl add separators. do:separatedBy: on a collection
writes separators only between elements. String streamContents: [:s | ...] creates the stream
and answers its contents in one expression.

A ReadStream walks over a collection; readStream creates one. next answers the following element
(nil at the end), next: the following ones, peek looks without moving, upTo: answers everything
before a separator and passes it, skipTo: passes it, peekFor: passes an expected element,
atEnd tells whether anything remains, position and position: move, upToEnd answers the rest.

printString shows an object as a programmer would write it, quotes and # included; displayString
is meant for people. Both are built by printOn: aStream. To make your own objects readable in the
Inspector, the Debugger and test reports, override printOn: and write to the stream, for example
aStream nextPutAll: ''a Point(''; print: x; nextPut: $). The Transcript is a stream too.'
    examples: {example. other. third}.
  page prerequisites: #(#collections). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #processFork title: 'Fork a process and wait for it'
    source: '| results done |
results := OrderedCollection new.
done := Semaphore new.
[results add: #child. done signal]
  forkAt: Processor userBackgroundPriority.
results add: #parent.
done wait.
results asArray'
    check: [:value :session | value = #(#parent #child)].
  example browse: BlockClosure selector: #forkAt:.
  other := TutorialExample id: #processQueue title: 'Pass values through a SharedQueue'
    source: '| queue |
queue := SharedQueue new.
[1 to: 3 do: [:i | queue nextPut: i * i]] fork.
(1 to: 3) collect: [:i | queue next]'
    check: [:value :session | value = #(1 4 9)].
  other browse: SharedQueue selector: #next.
  page := TutorialPage id: #processes title: 'Processes, semaphores and queues' topic: 'Concurrency'
    text: 'A Process is a lightweight thread of the VM. fork starts a block in a new process at the
current priority; forkAt: chooses another one. Scheduling is by strict priority: a ready process
runs only when no process of higher priority can, and processes of equal priority share time
slices of 10 ms. The desktop uses priority 6 for its compositor, 5 for applications and 4 for
computations; Processor activePriority tells yours.

A Semaphore synchronizes: wait blocks until another process sends signal. In the first example
the child has a lower priority, so it runs only once the parent waits: the order is #parent,
#child. Wait for a process with a semaphore or a flag set at its end, never with a single
Processor yield, whose effect depends on timing. Semaphore forMutualExclusion with critical:
protects shared state; (Delay forMilliseconds: 10) wait sleeps without blocking other processes.

A SharedQueue passes values between processes: next waits until a value arrives. terminate stops a
process; name: labels it in the process tools. Processes share every object, so prefer vats for
isolated, message-based concurrency: a vat processes one message per turn and never needs locks.'
    examples: {example. other}.
  page prerequisites: #(#basics). TutorialLibrary register: page
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BlockClosure Exception Float Integer LargePositiveInteger Object ReadStream SharedQueue
  SmallInteger Stream TutorialExample TutorialLibrary TutorialPage"
