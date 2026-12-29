"Reference pages of the Assistant for the classes of the language: booleans and nil, numbers,
 characters and text, blocks, exceptions, streams, associations and classes (ReferencePage,
 99-ztutorials6-reference.st). Every sentence describes this system, checked against it; every
 example runs in the tutorial tests."

Eval [
  | example other page |
  example := TutorialExample id: #refBooleanLogic title: 'Logic with Booleans'
    source: '{true & false. true | false. (3 > 2) and: [2 > 1]. false or: [1 = 1].
 true xor: false. true not. false ifTrue: [#yes]}'
    check: [:value :session | value = {false. true. true. true. true. false. nil}].
  example browse: True selector: #and:.
  other := TutorialExample id: #refBooleanNonBoolean title: 'A condition that is not a Boolean'
    source: '{[3 ifTrue: [#yes] ifFalse: [#no]]
   on: NonBooleanReceiver do: [:e | e resume: false].
 [3 ifTrue: [#yes]] on: NonBooleanReceiver do: [:e | e messageText]}'
    check: [:value :session | value = #(#no 'non-boolean receiver: SmallInteger')].
  other browse: Object selector: #mustBeBoolean.
  page := ReferencePage on: Boolean
    summary: 'Boolean is the abstract class of true and false, the only instances of True and False.
The logic itself lives in those two subclasses: each answers ifTrue:, and:, not and the others in
its own way, without any test. The compiler inlines ifTrue:ifFalse:, and:, or:, whileTrue: and their
variants when the arguments are literal blocks. A conditional on a value that is not a Boolean sends
mustBeBoolean to it, which signals NonBooleanReceiver: an ordinary, resumable error, so resume: true
or resume: false lets the computation go on. Only Booleans understand isBoolean, and true copy is
not identical to true: use Booleans directly. Never instantiate True or False: True new is a second
object, not true, and an inlined conditional on it does not end.'
    messages: #(
      #(#| 'Or of the receiver and a Boolean argument, both already evaluated; any other argument fails.')
      #(#isBoolean 'True: only Booleans understand this message.')
      #(#printString '''true'' or ''false''.')
      #(#displayString 'The same text as printString.')
      #(#printOn: 'Writes true or false on a stream (defined in True and False).')
      #(#mustBeBoolean 'Sent by an inlined conditional to a non-Boolean receiver: signals NonBooleanReceiver.')
      #(#= 'Identity: true = true, and true ~= false.')
      #(#== 'Identity: true == (3 > 2) is true.'))
    examples: {example. other}.
  page prerequisites: #(#basics). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #refTrueShortCircuit title: 'and: and or: evaluate their block only when needed'
    source: '| log |
log := OrderedCollection new.
true or: [log add: #orBlock. false].
true and: [log add: #andBlock. true].
{log asArray. true & false. true xor: true. true ifTrue: [1] ifFalse: [2]}'
    check: [:value :session | value = #(#(#andBlock) false false 1)].
  example browse: True selector: #or:.
  page := ReferencePage on: True
    summary: 'True has a single instance, true. Its methods answer the true branch: ifTrue: evaluates
its block, ifFalse: answers nil without evaluating anything, or: answers true at once and and:
answers the value of its block. & and xor: take an already evaluated Boolean, while and: and or:
take a block, evaluated only when the result depends on it.'
    messages: #(
      #(#ifTrue: 'Evaluates the block and answers its value.')
      #(#ifFalse: 'Answers nil; the block is not evaluated.')
      #(#ifTrue:ifFalse: 'Evaluates the first block.')
      #(#ifFalse:ifTrue: 'Evaluates the second block, the one for true.')
      #(#and: 'Evaluates the block and answers its value.')
      #(#or: 'Answers true without evaluating the block.')
      #(#& 'Answers the argument.')
      #(#xor: 'The negation of the argument.')
      #(#not 'Answers false.')
      #(#printOn: 'Writes true.'))
    examples: {example}.
  page prerequisites: #(#basics). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #refFalseShortCircuit title: 'false skips the blocks it does not need'
    source: '| log |
log := OrderedCollection new.
false and: [log add: #andBlock. true].
false or: [log add: #orBlock. true].
{log asArray. false | true. false xor: true. false ifTrue: [1]. false not}'
    check: [:value :session | value = {#(#orBlock). true. true. nil. true}].
  example browse: False selector: #and:.
  page := ReferencePage on: False
    summary: 'False has a single instance, false. Its methods answer the false branch: ifFalse:
evaluates its block, ifTrue: answers nil without evaluating anything, and: answers false at once and
or: answers the value of its block. & and xor: take an already evaluated Boolean.'
    messages: #(
      #(#ifTrue: 'Answers nil; the block is not evaluated.')
      #(#ifFalse: 'Evaluates the block and answers its value.')
      #(#ifTrue:ifFalse: 'Evaluates the second block.')
      #(#ifFalse:ifTrue: 'Evaluates the first block, the one for false.')
      #(#and: 'Answers false without evaluating the block.')
      #(#or: 'Evaluates the block and answers its value.')
      #(#& 'Answers false.')
      #(#xor: 'Answers the argument.')
      #(#not 'Answers true.')
      #(#printOn: 'Writes false.'))
    examples: {example}.
  page prerequisites: #(#basics). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refUndefinedObjectDefaults title: 'Defaults with ifNil: and ifNotNil:'
    source: '{nil ifNil: [0]. 5 ifNil: [0].
 nil ifNotNil: [:x | x + 1]. 5 ifNotNil: [:x | x + 1].
 nil ifNil: [#none] ifNotNil: [:x | x].
 nil isNil. 0 isNil. nil printString}'
    check: [:value :session | value = {0. 5. nil. 6. #none. true. false. 'nil'}].
  example browse: UndefinedObject selector: #ifNil:.
  other := TutorialExample id: #refUndefinedObjectDnu title: 'Messages sent to nil'
    source: '[nil foo] on: MessageNotUnderstood do: [:e |
  {e receiver. e message selector. e messageText}]'
    check: [:value :session | value = {nil. #foo. 'doesNotUnderstand: foo'}].
  other browse: Object selector: #doesNotUnderstand:.
  page := ReferencePage on: UndefinedObject
    summary: 'nil is the only instance of UndefinedObject: the value of every variable that was never
assigned, of a method without an explicit return value and of ifTrue: when the condition is false.
ifNil:, ifNotNil: and their combinations are defined both here and in Object, so they work on any
value; the block of ifNotNil: may take the value as argument. nil understands very little else: a
message it does not know signals MessageNotUnderstood, whose receiver is nil. With nil strict
typing, the type checker tracks where nil can appear (see the types page). UndefinedObject new is
another object that prints as nil but is not nil: never instantiate this class.'
    messages: #(
      #(#isNil 'True: nil is the only object that answers true.')
      #(#notNil 'False.')
      #(#ifNil: 'Evaluates the block and answers its value; any other object answers itself.')
      #(#ifNotNil: 'Answers nil without evaluating the block.')
      #(#ifNil:ifNotNil: 'Evaluates the first block.')
      #(#ifNotNil:ifNil: 'Evaluates the second block, the one for nil.')
      #(#printOn: 'Writes nil.')
      #(#printString '''nil''.')
      #(#displayString '''nil'', like printString.')
      #(#= 'True only for nil itself.')
      #(#-> 'nil -> x is an Association with key nil, like for any object.'))
    examples: {example. other}.
  page prerequisites: #(#basics). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refNumberProtocol title: 'Messages shared by every number'
    source: '{-7 abs. (3/4) negated. 0.0 isZero. -2.5 sign. 4 sqrt.
 (2/3) squared. 3 reciprocal. 5 between: 1 and: 10. (1/2) max: 0.4}'
    check: [:value :session | value = {7. -3/4. true. -1. 2.0. 4/9. 1/3. true. 1/2}].
  example browse: Number selector: #reciprocal.
  other := TutorialExample id: #refNumberMixing title: 'Mixing kinds of numbers'
    source: '{3 + (1/2). (1/2) + 0.5. 0.5 = (1/2). (1/3) + (2/3).
 (3 + (1/2)) class. ((1/2) + 0.5) class. 3 max: 4.5}'
    check: [:value :session | value = {7/2. 1.0. true. 1. Fraction. SmallFloat64. 4.5}].
  other browse: Number selector: #retry:coercing:.
  page := ReferencePage on: Number
    summary: 'Number is the abstract superclass of Integer, Fraction and Float; it inherits comparisons
from Magnitude. It defines what every number understands whatever its kind: sign tests, abs,
negated, reciprocal, roots and logarithms, loops with to:do:, and durations (3 hours, 2 days).
An operation between two kinds converts the operand of lower generality (integer, then fraction,
then float: retry:coercing:), so 3 + (1/2) is the Fraction 7/2 and (1/2) + 0.5 the Float 1.0.
Results return to the simplest kind: (1/3) + (2/3) is the integer 1. Arithmetic is exact except
for floats, and remember that binary messages go left to right: 3 + 4 * 2 is 14.'
    messages: #(
      #(#abs 'The absolute value, of the same kind.')
      #(#negated 'The opposite number.')
      #(#sign '-1, 0 or 1.')
      #(#isZero 'True for 0, 0.0 or a null fraction.')
      #(#negative 'True when the receiver is below zero.')
      #(#positive 'True when the receiver is zero or more.')
      #(#strictlyPositive 'True when the receiver is above zero.')
      #(#reciprocal '1 divided by the receiver: 3 reciprocal is the Fraction 1/3.')
      #(#squared 'The receiver multiplied by itself, exact for integers and fractions.')
      #(#sqrt 'The square root as a Float; NaN for a negative receiver.')
      #(#exp 'e raised to the receiver, a Float.')
      #(#ln 'The natural logarithm as a Float; -inf for 0, NaN below.')
      #(#asFloat 'The nearest Float.')
      #(#to:do: 'Evaluates the block for each integer step from the receiver to the limit (inlined by the compiler).')
      #(#to:by:do: 'The same with a step, which may be negative.')
      #(#to: 'An Interval from the receiver to the argument.')
      #(#between:and: 'True when the receiver lies within both bounds, inclusive (from Magnitude).')
      #(#max: 'The larger of the receiver and the argument; also min: (from Magnitude).')
      #(#hours 'A Duration of that many hours; also seconds, minutes, days and weeks.')
      #(#isNumber 'True for every number; Object answers false.'))
    examples: {example. other}.
  page prerequisites: #(#numbers). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refIntegerDivision title: 'Division, remainders and number theory'
    source: '{17 // 5. 17 \\ 5. -17 // 5. -17 \\ 5. -17 quo: 5. -17 rem: 5.
 17 / 5. 12 gcd: 18. 4 lcm: 6. 17 isPrime. 10 factorial}'
    check: [:value :session | value = {3. 2. -4. 3. -3. -2. 17/5. 6. 12. true. 3628800}].
  example browse: Integer selector: #//.
  other := TutorialExample id: #refIntegerPrinting title: 'Bases, padding and bits'
    source: '{255 printString: 16. 255 radix: 16. 5 printPaddedWith: $0 to: 3.
 12 bitAnd: 10. 12 bitOr: 3. 1 bitShift: 10. 1024 bitShift: -3. 65 asCharacter. 16rFF + 2r101}'
    check: [:value :session | value = {'FF'. '16rFF'. '005'. 8. 15. 1024. 128. $A. 260}].
  other browse: Integer selector: #printString:.
  page := ReferencePage on: Integer
    summary: 'Integer is the abstract class of whole numbers: SmallInteger for values that fit in a
word, LargePositiveInteger and LargeNegativeInteger beyond. The kind changes by itself after each
operation, so you never choose it. Integers are exact: / answers a Fraction when the division is not
exact, // and \\ round towards negative infinity, quo: and rem: towards zero. Literals can be
written in any base (16rFF, 2r1010) and with an exponent (1e10 is an Integer). Large integers are
limited to 32 KB, about 79,000 decimal digits: beyond, the operation fails with integer too large.'
    messages: #(
      #(#/ 'Exact division: an Integer when it divides evenly, a Fraction otherwise; ZeroDivide for 0.')
      #(#// 'Quotient rounded towards negative infinity: -7 // 2 is -4.')
      #(#\\ 'Remainder of //, with the sign of the divisor: -7 \\ 2 is 1.')
      #(#quo: 'Quotient rounded towards zero: -7 quo: 2 is -3.')
      #(#rem: 'Remainder of quo:, with the sign of the receiver.')
      #(#gcd: 'The greatest common divisor.')
      #(#lcm: 'The least common multiple.')
      #(#factorial 'The product 1 * 2 * … * n, exact; an error for a negative receiver.')
      #(#isPrime 'True for a prime number.')
      #(#even 'True for a multiple of 2.')
      #(#odd 'True when not even.')
      #(#raisedTo: 'Exact power for an integer exponent (a Fraction when negative), a Float otherwise.')
      #(#timesRepeat: 'Evaluates the block that many times.')
      #(#bitAnd: 'Bitwise and; also bitOr: and bitXor:.')
      #(#bitShift: 'Shifts left for a positive count, right for a negative one.')
      #(#printString: 'Digits in a base, without prefix: 255 printString: 16 is FF.')
      #(#radix: 'Digits in a base with the prefix: 255 radix: 16 is 16rFF.')
      #(#printPaddedWith:to: 'Decimal digits padded on the left to a width.')
      #(#asCharacter 'The Character of that code point.')
      #(#humanSize 'A byte count for people: 1000000 humanSize is 976.5K.'))
    examples: {example. other}.
  page prerequisites: #(#numbers). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #refSmallIntegerLimits title: 'From SmallInteger to large integers and back'
    source: '{SmallInteger maxVal class. (SmallInteger maxVal + 1) class.
 (SmallInteger maxVal + 1 - 1) class.
 SmallInteger maxVal = ((2 raisedTo: 62) - 1).
 SmallInteger minVal = (SmallInteger maxVal negated - 1)}'
    check: [:value :session | value = {SmallInteger. LargePositiveInteger. SmallInteger. true. true}].
  example browse: SmallInteger class selector: #maxVal.
  page := ReferencePage on: SmallInteger
    summary: 'A SmallInteger is an integer held directly in the word (63 bits, tagged), with no object
allocated: from SmallInteger minVal to SmallInteger maxVal (2 raised to 62, minus 1). Arithmetic on
SmallIntegers runs on a fast path of the interpreter and of the JIT; a result that does not fit
becomes a LargePositiveInteger or LargeNegativeInteger without any error, and comes back when it
fits again. The arithmetic and comparison methods of SmallInteger are sealed: the system refuses to
replace them by methods without their primitive.'
    messages: #(
      #(#class #maxVal 'The largest SmallInteger, 4611686018427387903.')
      #(#class #minVal 'The smallest SmallInteger, -4611686018427387904.')
      #(#+ 'Sum; a large integer when it does not fit.')
      #(#- 'Difference.')
      #(#* 'Product.')
      #(#// 'Quotient rounded towards negative infinity.')
      #(#\\ 'Remainder of //.')
      #(#quo: 'Quotient rounded towards zero.')
      #(#< 'Comparison; also <=, > and >=, with any number.')
      #(#= 'Equal value, with any number: 3 = 3.0 is true.')
      #(#bitAnd: 'Bitwise and, without allocation.')
      #(#bitShift: 'Shift; a left shift may give a large integer.'))
    examples: {example}.
  page prerequisites: #(#numbers). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #refLargeIntegerExact title: 'Large integers stay exact'
    source: '{(2 raisedTo: 100) printString size.
 ((2 raisedTo: 100) + 1 - (2 raisedTo: 100)) class.
 (2 raisedTo: 100) negated class.
 ((2 raisedTo: 100) negated isKindOf: LargePositiveInteger).
 30 factorial / 28 factorial.
 [10 raisedTo: 100000] on: Error do: [:e | e messageText]}'
    check: [:value :session | value = {31. SmallInteger. LargeNegativeInteger. true. 870. 'integer too large'}].
  example browse: LargePositiveInteger selector: #digitLength.
  page := ReferencePage on: LargePositiveInteger
    summary: 'LargePositiveInteger holds an integer too large for a SmallInteger as a sequence of
bytes, least significant first; LargeNegativeInteger is its subclass for negative values. You never
create one yourself: arithmetic answers one when needed and goes back to a SmallInteger when the
result fits. Every operation is exact (factorials, powers, gcd:) up to 32 KB of magnitude, about
79,000 decimal digits; beyond, it fails with integer too large. Long operations are done by bounded
steps, so they never block the other processes.'
    messages: #(
      #(#digitLength 'The number of bytes of the magnitude.')
      #(#digitAt: 'The byte at an index of the magnitude, 1 being the least significant.')
      #(#byteSize 'The size in bytes of the magnitude.')
      #(#sign '1, or -1 for a LargeNegativeInteger.')
      #(#negative 'False here, true for a LargeNegativeInteger.')
      #(#isLarge 'True; a SmallInteger answers false.')
      #(#highBytes: 'The magnitude without its n least significant bytes: a right shift by 8n bits.')
      #(#lowBytes: 'The integer made of the n least significant bytes of the magnitude.')
      #(#hash 'The value modulo a large prime: equal integers have equal hashes.')
      #(#printString: 'Digits in a base, like for every integer.'))
    examples: {example}.
  page prerequisites: #(#numbers). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refFloatSpecial title: 'Rounding errors, infinity and NaN'
    source: '{0.1 + 0.2 = 0.3. ((0.1 + 0.2) - 0.3) abs < 1.0e-9.
 1.0 / 0 = Float infinity. (0.0 / 0) isNaN. Float nan = Float nan.
 2.5 rounded. -2.5 rounded. 3.7 truncated. -3.7 floor. 3.2 ceiling}'
    check: [:value :session | value = {false. true. true. true. false. 3. -3. 3. -4. 4}].
  example browse: Float selector: #isNaN.
  other := TutorialExample id: #refFloatParse title: 'Reading and printing floats'
    source: '{Float fromString: ''2.5e3''. Float readFrom: ''abc''. ''2.5'' asNumber.
 0.1 printString. (2 / 3) asFloat printString. 1.0e300 class. 0.5 class}'
    check: [:value :session | value = {2500.0. nil. nil. '0.1'. '0.6666666666666666'. BoxedFloat64. SmallFloat64}].
  other browse: Float class selector: #fromString:.
  page := ReferencePage on: Float
    summary: 'Float is the class of IEEE 754 double precision numbers. Most floats are immediate, like
small integers (class SmallFloat64); those of very large or very small exponent are objects of class
BoxedFloat64, with the same behaviour. Mathematical functions (sqrt, sin, exp…) give the same bits
on every platform, which replicated VMs rely on, at the price of the last bit in a few cases: 1 exp
differs from Float e by one bit. Dividing a float by zero gives inf or NaN instead of
an error, and NaN is equal to nothing, not even itself. 0.1 + 0.2 = 0.3 is false: compare floats with
a tolerance. printString writes the shortest text that reads back as the same float. String>>asNumber
reads only integers: use Float fromString: for a float.'
    messages: #(
      #(#class #pi 'The float closest to pi.')
      #(#class #e 'The float closest to e.')
      #(#class #infinity 'Positive infinity, printed inf; also negativeInfinity.')
      #(#class #nan 'Not a number, printed NaN.')
      #(#class #fromString: 'The float written in the string (2.5, 1e3, -2.5e-3), or nil.')
      #(#class #readFrom: 'The same as fromString:.')
      #(#rounded 'The nearest integer, halves away from zero: 2.5 rounded is 3.')
      #(#truncated 'The integer part, towards zero; an error for inf or NaN.')
      #(#floor 'The largest integer not above the receiver.')
      #(#ceiling 'The smallest integer not below the receiver.')
      #(#fractionPart 'The receiver minus its integer part, as a Float.')
      #(#isNaN 'True for NaN, the only way to recognize it.')
      #(#isInfinite 'True for inf and -inf.')
      #(#isFinite 'True for an ordinary float.')
      #(#sqrt 'The square root; NaN for a negative receiver.')
      #(#sin 'Sine of an angle in radians; also cos, tan, arcSin, arcCos and arcTan.')
      #(#log: 'The logarithm in a base; log is the base 10 one.')
      #(#raisedTo: 'The receiver to any power, as a Float.')
      #(#printString 'The shortest decimal text that reads back as the same float.'))
    examples: {example. other}.
  page prerequisites: #(#numbers). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refFractionExact title: 'Exact fractions'
    source: '{(1/3) + (1/6). (2/4) printString. (6/3) class. (3/4) numerator. (3/4) denominator.
 (7/2) truncated. (7/2) rounded. (-7/2) floor. (1/3) asFloat}'
    check: [:value :session | value = {1/2. '(1/2)'. SmallInteger. 3. 4. 3. 4. -4. 0.3333333333333333}].
  example browse: Fraction selector: #+.
  other := TutorialExample id: #refFractionCreate title: 'Creating a fraction explicitly'
    source: '{Fraction numerator: 2 denominator: 4. Fraction numerator: 1 denominator: -2.
 (Fraction numerator: 6 denominator: 3) class. (2/3) raisedTo: 3. (3/4) reciprocal}'
    check: [:value :session | value = {1/2. -1/2. SmallInteger. 8/27. 4/3}].
  other browse: Fraction class selector: #numerator:denominator:.
  page := ReferencePage on: Fraction
    summary: 'A Fraction is an exact rational number, the result of dividing two integers that do not
divide evenly: 7 / 2. It is always reduced, with a positive denominator, and becomes an Integer when
the denominator would be 1: 6 / 3 is 2. Arithmetic between fractions and integers stays exact;
mixed with a float, the result is a Float. A fraction prints between parentheses, (3/4), so that
the printed text reads back as the same value. Equal to the float of the same value ((1/2) = 0.5),
but its hash differs: do not mix fractions and floats as keys of one Set or Dictionary.'
    messages: #(
      #(#class #numerator:denominator: 'The reduced value, an Integer when it divides evenly; ZeroDivide for a zero denominator.')
      #(#numerator 'The numerator, which carries the sign.')
      #(#denominator 'The denominator, always positive.')
      #(#+ 'Exact sum; also -, * and /.')
      #(#< 'Comparison with any number.')
      #(#= 'Equal value, with any number.')
      #(#reciprocal 'The inverse fraction (or integer).')
      #(#negated 'The opposite fraction.')
      #(#raisedTo: 'Exact power for an integer exponent.')
      #(#asFloat 'The nearest Float.')
      #(#truncated 'The integer part, towards zero.')
      #(#rounded 'The nearest integer, halves away from zero.')
      #(#floor 'The largest integer not above the receiver.')
      #(#ceiling 'The smallest integer not below the receiver.')
      #(#printOn: 'Writes (numerator/denominator).'))
    examples: {example. other}.
  page prerequisites: #(#numbers). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refCharacterTests title: 'Codes, case and classification'
    source: '{$a value. 97 asCharacter. $a asUppercase. $e isVowel. $7 digitValue. $7 isDigit.
 $  isSeparator. $a < $b. $a printString. $a displayString}'
    check: [:value :session | value = #(97 $a $A true 7 true true true '$a' 'a')].
  example browse: Character selector: #isVowel.
  other := TutorialExample id: #refCharacterUnicode title: 'Characters beyond ASCII'
    source: '| e |
e := Character value: 233.
{e isLetter. e isUnicodeLetter. e asUnicodeUppercase value. e asUtf8String size.
 (Character value: 20013) displayWidth. $a displayWidth.
 (Character value: 300) = (Character value: 300)}'
    check: [:value :session | value = #(false true 201 2 2 1 true)].
  other browse: Character selector: #isUnicodeLetter.
  page := ReferencePage on: Character
    summary: 'A Character is a Unicode code point, written $a in source code. Character value: n creates
one (0 to 1114111); value answers the code. The classic tests (isLetter, isDigit, isVowel,
asUppercase…) know only ASCII; the isUnicode… and asUnicode… variants know all of Unicode.
Characters below 256 are unique, others are not: compare characters with =, not ==. A String stores
UTF-8 bytes, so a character above 127 takes several bytes in a string (asUtf8String), and
WriteStream>>nextPut: writes a single byte: use nextPutCharacter: for any character.'
    messages: #(
      #(#class #value: 'The character of that code point; an error outside 0 to 1114111.')
      #(#class #space 'The space character; also tab, nl (line feed, like lf), cr and null.')
      #(#value 'The code point, an integer.')
      #(#asInteger 'The same as value.')
      #(#asUppercase 'The ASCII uppercase letter; other characters are unchanged.')
      #(#asLowercase 'The ASCII lowercase letter.')
      #(#asUnicodeUppercase 'The uppercase character for any alphabet.')
      #(#isLetter 'True for an ASCII letter.')
      #(#isUnicodeLetter 'True for a letter of any alphabet.')
      #(#isDigit 'True for 0 to 9.')
      #(#isVowel 'True for a, e, i, o, u in either case.')
      #(#isSeparator 'True for space, tab, line feed and carriage return.')
      #(#digitValue 'The value of a digit or letter in a base up to 36 (A is 10); no check on other characters.')
      #(#isUppercase 'True for an ASCII uppercase letter; also isLowercase.')
      #(#asUtf8String 'A String holding the UTF-8 bytes of the character.')
      #(#displayWidth 'Columns on screen: 2 for a wide character, 1 usually.')
      #(#< 'Comparison of the code points.')
      #(#printString 'The literal: $a.')
      #(#displayString 'The character alone, as a string.'))
    examples: {example. other}.
  page prerequisites: #(#basics). TutorialLibrary register: page
]

Eval [
  | example other third page |
  example := TutorialExample id: #refStringEveryday title: 'Everyday text operations'
    source: '{''hello'' , '' world''. ''hello'' size. ''hello'' reversed. ''hello'' asUppercase.
 ''hello'' indexOf: $l. ''hello world'' substrings asArray. (''a,b,,c'' splitOn: $,) asArray.
 ''  pad  '' trimSeparators. ''hello'' includesSubstring: ''ell''. ''hello'' copyFrom: 2 to: 4}'
    check: [:value :session | value = #('hello world' 5 'olleh' 'HELLO' 3 #('hello' 'world') #('a' 'b' '' 'c') 'pad' true 'ell')].
  example browse: String selector: #substrings.
  other := TutorialExample id: #refStringUtf8 title: 'Bytes and code points'
    source: '| s |
s := ''h'' , (String fromCodePoints: #(233)) , ''t''.
{s size. s utf8Size. s codePoints. s reverse codePoints. s asUppercase codePoints. s isValidUtf8}'
    check: [:value :session | value = #(4 3 #(104 233 116) #(116 233 104) #(72 201 84) true)].
  other browse: String selector: #utf8Size.
  third := TutorialExample id: #refStringPitfalls title: 'Conversions and comparisons'
    source: '{''42'' asNumber. ''16rFF'' asNumber. ''2.5'' asNumber. ''abc'' < ''abd''. ''B'' < ''a''.
 ''abc'' = #abc. ''it''''s'' printString. ''it''''s'' displayString. ''x'' , 3 printString}'
    check: [:value :session | value = #(42 255 nil true true false '''it''s''' 'it''s' 'x3')].
  third browse: String selector: #asNumber.
  page := ReferencePage on: String
    summary: 'A String is a mutable sequence of bytes holding UTF-8 text. at:, size and do: work on
bytes, while utf8Size, codePoints, characters, utf8At: and reverse work on code points; asUppercase
and asLowercase follow Unicode simple case mapping. Comparisons (<, =) compare bytes, so uppercase
letters sort before lowercase ones. A String is never equal to a Symbol, even with the same
characters. Concatenation with , expects a string: convert other objects with printString or
displayString. asNumber reads integers only, in base 10 or with a radix prefix, and answers nil
otherwise. lines answers the words like substrings: use splitLines for lines. Literal strings
in a method are shared by every execution: copy one before changing it.'
    messages: #(
      #(#class #new 'An empty string; new: n has n zero bytes.')
      #(#class #new:withAll: 'A string of n copies of a character.')
      #(#class #fromCodePoints: 'The UTF-8 string of a collection of code points.')
      #(#class #newline 'A string of one line feed; also tab, space, cr and crlf.')
      #(#, 'A new string, the receiver followed by the argument string.')
      #(#size 'The number of bytes, not of characters.')
      #(#utf8Size 'The number of code points.')
      #(#at: 'The Character of the byte at an index: correct only for ASCII text.')
      #(#codePoints 'An Array of the code points.')
      #(#copyFrom:to: 'The bytes between two indices, inclusive.')
      #(#indexOf: 'The index of the first occurrence of a character, 0 if absent.')
      #(#indexOfSubstring: 'The index where a string first occurs, 0 if absent.')
      #(#includesSubstring: 'True when the argument occurs in the receiver.')
      #(#startsWith: 'True when the receiver begins with the argument; also endsWith:.')
      #(#substrings 'An OrderedCollection of the words separated by blanks.')
      #(#splitOn: 'The pieces between occurrences of a character, empty ones included.')
      #(#splitLines 'The lines, without a final empty line.')
      #(#trimSeparators 'A copy without the blanks at both ends.')
      #(#asUppercase 'An uppercase copy (Unicode).')
      #(#asSymbol 'The unique Symbol with these characters.')
      #(#asNumber 'The integer written in the string (255, -12, 16rFF), or nil.')
      #(#printString 'The literal, between quotes, with inner quotes doubled.')
      #(#displayString 'The string itself.')
      #(#quotedLiteral 'The text as a string literal, inner quotes doubled.')
      #(#padLeft: 'Padded with spaces on the left to a width; also padRight:.'))
    examples: {example. other. third}.
  page prerequisites: #(#collectionString). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refSymbolIdentity title: 'One symbol per name'
    source: '{''abc'' asSymbol == #abc. (''ab'' , ''c'') asSymbol == #abc. #abc = ''abc''.
 #abc asString = ''abc''. #at:put: numArgs. #+ numArgs. #abc printString. #abc displayString.
 (#abc , ''d'') class}'
    check: [:value :session | value = {true. true. false. true. 2. 1. '#abc'. 'abc'. String}].
  example browse: Symbol selector: #numArgs.
  other := TutorialExample id: #refSymbolMessages title: 'Symbols name messages'
    source: '{3 perform: #between:and: with: 1 with: 5. #negated applyTo: 5.
 (Symbol globalNamed: ''abc'') == #abc.
 [#abc copy at: 1 put: $x] on: ModificationForbidden do: [:e | e class name]}'
    check: [:value :session | value = #(true -5 true #ModificationForbidden)].
  other browse: Symbol selector: #applyTo:.
  page := ReferencePage on: Symbol
    summary: 'A Symbol is a unique, read-only string: two symbols with the same characters are the
same object, so they compare with == and serve as names of messages, classes and keys. Write one
#name, #at:put: or #+; asSymbol finds or creates it. A Symbol is a String but never equal to one:
#abc = ''abc'' is false. Writing into a symbol signals ModificationForbidden, and copy answers the
symbol itself. Operations that build text (, and copyFrom:to:) answer Strings. In a lightweight
vat with its own symbol table, asSymbol answers the symbol of the vat; Symbol globalNamed: answers
the global one.'
    messages: #(
      #(#class #globalNamed: 'The global symbol of a string, even inside a vat with its own table.')
      #(#= 'Identity: true only for the same symbol.')
      #(#hash 'The hash of its characters.')
      #(#numArgs 'The number of arguments of the message it names: 2 for #at:put:, 1 for #+.')
      #(#asString 'A new String with the same characters.')
      #(#asSymbol 'The receiver.')
      #(#applyTo: 'Sends the message to the argument: #negated applyTo: 5 is -5.')
      #(#printOn: 'Writes the literal, #abc.')
      #(#displayString 'The characters without the #.')
      #(#symbolLiteral 'Source text of the literal, quoted when needed.')
      #(#isSymbol 'True; a String answers false.')
      #(#copy 'The symbol itself: symbols are never copied.'))
    examples: {example. other}.
  page prerequisites: #(#collectionSymbol). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refBlockValues title: 'Evaluating blocks with arguments'
    source: '| add |
add := [:a :b | a + b].
{add value: 1 value: 2. add numArgs. add valueWithArguments: #(3 4).
 [:x | x] value: 5. [] value. [[:x | x] value] on: Error do: [:e | e messageText]}'
    check: [:value :session | value = #(3 2 7 5 nil 'wrong argument count')].
  example browse: BlockClosure selector: #valueWithArguments:.
  other := TutorialExample id: #refBlockControl title: 'Loops, unwinding and blocks that answer a message'
    source: '| n log triple |
n := 0.
[n < 5] whileTrue: [n := n + 1].
log := OrderedCollection new.
[[1 / 0] ifCurtailed: [log add: #curtailed]]
  on: ZeroDivide do: [:e | log add: #handled].
triple := [:x | x * 3] withSelector: #triple:.
{n. log asArray. triple triple: 4. [#body] ensure: [log add: #ensured]. log size}'
    check: [:value :session | value = #(5 #(#handled #curtailed) 12 #body 3)].
  other browse: BlockClosure selector: #withSelector:.
  page := ReferencePage on: BlockClosure
    summary: 'A BlockClosure is a block of code with its context: [:x | x * 2]. It runs when it
receives value, value: … with exactly as many arguments as it declares; another count signals an
Error, wrong argument count. A block can be called with up to four arguments. ^ inside a block
returns from the method that created it. Blocks are the basis of control structures (whileTrue:,
ifTrue:, to:do:, mostly inlined by the compiler), of exception handling (on:do:, ensure:) and of
processes (fork). withSelector: gives a copy that also answers one message, so a block can stand
for a one-method object.'
    messages: #(
      #(#value 'Evaluates a block without argument and answers its last expression.')
      #(#value: 'Evaluates a block of one argument; also value:value: up to four.')
      #(#valueWithArguments: 'Evaluates with the arguments of an Array (four at most).')
      #(#numArgs 'The number of arguments the block declares.')
      #(#whileTrue: 'Evaluates the argument while the receiver evaluates to true; also whileFalse:.')
      #(#whileTrue 'Evaluates the receiver until it answers false; also whileFalse.')
      #(#repeat 'Evaluates the receiver forever: leave it by ^ or an exception.')
      #(#on:do: 'Evaluates the receiver; an exception of the class (or ExceptionSet) runs the handler block.')
      #(#ensure: 'Evaluates the receiver, then the argument in every case, even on unwinding.')
      #(#ifCurtailed: 'Evaluates the argument only when the receiver does not finish normally.')
      #(#fork 'Runs the block in a new Process, answered.')
      #(#forkAt: 'The same at a given priority.')
      #(#newProcess 'A suspended Process for the block, started by resume.')
      #(#withSelector: 'A copy that also understands the named message, with the same number of arguments.')
      #(#selector 'The message set by withSelector:, or nil.')
      #(#sourceText 'The source code of the block.'))
    examples: {example. other}.
  page prerequisites: #(#basics). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refExceptionHandling title: 'Handling, resuming and passing'
    source: '{[Error signal: ''boom''] on: Error do: [:e | e messageText].
 [(Warning signal: ''w'') + 1] on: Warning do: [:e | e resume: 41].
 [[Warning signal: ''w''] on: Warning do: [:e | e outer + 1]]
   on: Warning do: [:e | e resume: 1].
 [[1 / 0] on: ZeroDivide do: [:e | e pass]] on: ArithmeticError do: [:e | #outer]}'
    check: [:value :session | value = #('boom' 42 2 #outer)].
  example browse: Exception selector: #outer.
  other := TutorialExample id: #refExceptionSets title: 'Choosing what a handler catches'
    source: '{[1 / 0] on: ZeroDivide, MessageNotUnderstood do: [:e | e class name].
 [nil foo] on: ZeroDivide, MessageNotUnderstood do: [:e | e class name].
 ZeroDivide handles: ZeroDivide new. ZeroDivide handles: Error new.
 [Error signal: ''q''] on: Error do: [:e | e return: 5].
 [Error new signal] on: Error do: [:e | e messageText]}'
    check: [:value :session | value = #(#ZeroDivide #MessageNotUnderstood true false 5 'An exception has occurred')].
  other browse: Exception class selector: #handles:.
  page := ReferencePage on: Exception
    summary: 'Exception is the root of everything that can be signaled and handled. signal looks for
the nearest on:do: of the senders whose class handles the exception, then runs its handler before
the stack unwinds; the handler decides how it ends (return:, retry, resume:, pass, outer). Without
a handler, defaultAction runs: for an Error in the main process of a script the program stops; in another
process, the Debugger opens when the desktop runs, otherwise the error is written to the Transcript
and only that process ends. An Exception that is not an Error is resumable. Warning prints its text
and resumes with nil. Your own exceptions are subclasses of Error (or of Exception), signaled with
signal:.'
    messages: #(
      #(#class #signal 'Creates and signals an instance.')
      #(#class #signal: 'The same with a message text.')
      #(#class #handles: 'True when a handler for this class catches the exception: its class or a subclass.')
      #(#class #, 'An ExceptionSet: on: ZeroDivide, MessageNotUnderstood do: catches both.')
      #(#signal 'Signals the exception; answers the value given by resume: if it is resumed.')
      #(#signal: 'Sets the message text, then signals.')
      #(#messageText 'The text given to signal:, otherwise the description.')
      #(#messageText: 'Sets the text.')
      #(#description 'The default text of the class.')
      #(#isResumable 'True for an Exception, false for an Error.')
      #(#return: 'Ends the handler: the argument becomes the value of on:do:.')
      #(#return 'The same with nil.')
      #(#retry 'Evaluates the protected block again: change something first.')
      #(#resume: 'Continues after signal, which answers the argument; IllegalResumeAttempt if not resumable.')
      #(#pass 'Hands the exception to the next outer handler.')
      #(#outer 'Like pass, but a resumption by the outer handler comes back here.')
      #(#signalerContext 'The context where the exception was signaled.')
      #(#defaultAction 'What happens without a handler; redefined by subclasses such as Warning.'))
    examples: {example. other}.
  page prerequisites: #(#exceptions). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refErrorKinds title: 'Errors of the system'
    source: '{[#(1 2) at: 5] on: Error do: [:e | e class name].
 [1 / 0] on: ArithmeticError do: [:e | e messageText].
 [nil foo] on: Error do: [:e | e class name].
 [self error: ''oops''] on: Error do: [:e | e messageText]}'
    check: [:value :session | value = #(#IndexOutOfRange 'division by zero' #MessageNotUnderstood 'oops')].
  example browse: Object selector: #error:.
  other := TutorialExample id: #refErrorNotResumable title: 'Retry instead of resume'
    source: '| tries |
tries := 0.
{[[Error signal: ''z''] on: Error do: [:e | e resume: 3]]
   on: IllegalResumeAttempt do: [:e | e class name].
 [tries := tries + 1. tries < 3 ifTrue: [Error signal: ''again'']. tries]
   on: Error do: [:e | e retry]}'
    check: [:value :session | value = #(#IllegalResumeAttempt 3)].
  other browse: Exception selector: #retry.
  page := ReferencePage on: Error
    summary: 'Error is the superclass of the exceptions that report a failure: ZeroDivide (an
ArithmeticError), IndexOutOfRange, MessageNotUnderstood, NotFound, ModificationForbidden,
NonBooleanReceiver and many more of the system. An Error is not resumable: resume: on it signals
IllegalResumeAttempt, so a handler answers a value (return:), tries again (retry) or passes it on.
NonBooleanReceiver and BlockCannotReturn are the exceptions: they redefine isResumable. self error:
''text'' signals a plain Error. Define your own error with Error subclass: MyError [ ] in a class
definition, and signal it with MyError signal: ''text''. Without a handler, an Error in the main
process stops the program; in another process it opens the Debugger or ends that process only.'
    messages: #(
      #(#isResumable 'False: an Error cannot be resumed.')
      #(#class #signal: 'Creates and signals an error with that text.')
      #(#class #new 'A new error, to configure before signal.')
      #(#class #, 'An ExceptionSet catching this class or another.')
      #(#signal: 'Signals with a text.')
      #(#messageText 'The text, or the description of the class.')
      #(#description 'The default text: An exception has occurred, division by zero…')
      #(#return: 'Ends the handler with a value for on:do:.')
      #(#retry 'Evaluates the protected block again.')
      #(#pass 'Hands the error to an outer handler.')
      #(#signalerContext 'The context that signaled it, as the Debugger shows.')
      #(#resume: 'Refused: signals IllegalResumeAttempt.'))
    examples: {example. other}.
  page prerequisites: #(#exceptions). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refReadStreamFields title: 'Split a text into fields'
    source: '| in fields |
in := ''name=Ada;lang=Smalltalk'' readStream.
fields := OrderedCollection new.
[in atEnd] whileFalse: [fields add: (in upTo: $=) -> (in upTo: $;)].
fields asArray'
    check: [:value :session | value = {'name' -> 'Ada'. 'lang' -> 'Smalltalk'}].
  example browse: ReadStream selector: #upTo:.
  other := TutorialExample id: #refReadStreamPosition title: 'Moving in a stream'
    source: '| in |
in := #(10 20 30 40) readStream.
{in next. in peek. in skip: 1; next. in position. in upToEnd. in atEnd. in next}'
    check: [:value :session | value = #(10 20 30 3 #(40) true nil)].
  other browse: ReadStream selector: #skip:.
  page := ReferencePage on: ReadStream
    summary: 'A ReadStream reads a sequenceable collection from the start: readStream on a String,
an Array or an Interval creates one. Its position counts the elements already read (0 at the start).
next answers nil at the end instead of failing, so test atEnd in loops. On a String the elements are
bytes: a character beyond ASCII comes as several Characters; split the text with substrings,
splitOn: or codePoints when it is not ASCII. Pieces read with upTo:, next: and upToEnd are Strings
when reading a String, Arrays when reading an Array or an Interval.'
    messages: #(
      #(#class #on: 'A stream on the collection; readStream does the same.')
      #(#next 'The next element, or nil at the end.')
      #(#next: 'The next n elements, fewer at the end.')
      #(#peek 'The next element without moving, nil at the end.')
      #(#peekFor: 'Moves past the next element only if it equals the argument; answers whether it did.')
      #(#upTo: 'The elements before the next occurrence of the argument, which is passed; the rest if absent.')
      #(#skipTo: 'Moves past the next occurrence of the argument; false if there is none.')
      #(#upToEnd 'Everything not read yet.')
      #(#atEnd 'True when nothing remains.')
      #(#skip: 'Moves by n elements, without any bound check.')
      #(#position 'The number of elements read.')
      #(#position: 'Moves to a position, kept between 0 and the size.')
      #(#reset 'Goes back to the start.')
      #(#do: 'Evaluates the block for each remaining element.')
      #(#collection 'The collection being read.'))
    examples: {example. other}.
  page prerequisites: #(#streams). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refWriteStreamBuild title: 'Build a text piece by piece'
    source: '| out |
out := WriteStream on: String new.
out nextPutAll: ''total''; nextPut: $:; space; print: 3 / 4; space; << #done.
out contents'
    check: [:value :session | value = 'total: (3/4) done'].
  example browse: Stream selector: #<<.
  other := TutorialExample id: #refWriteStreamKinds title: 'Strings, arrays and characters beyond ASCII'
    source: '{(WriteStream on: ''abc'') contents.
 (WriteStream with: ''abc'') nextPutAll: ''de''; contents.
 (WriteStream on: Array new) nextPut: 1; nextPut: #two; contents.
 String streamContents: [:s | s print: 42].
 ((WriteStream on: String new) nextPutCharacter: (Character value: 233); contents) size}'
    check: [:value :session | value = {''. 'abcde'. #(1 #two). '42'. 2}].
  other browse: WriteStream class selector: #with:.
  page := ReferencePage on: WriteStream
    summary: 'A WriteStream accumulates elements in a buffer that grows by doubling; contents answers
a copy of what was written. On a String it builds a String, on any other collection an Array.
WriteStream on: does not keep the contents of its argument, which only gives the kind of buffer:
use WriteStream with: to append to an existing string. The writing messages come from Stream:
print: writes the printString of an object, display: and << its displayString. nextPut: writes one
byte into a string: use nextPutCharacter: for a character beyond ASCII. String streamContents: [:s
| …] creates the stream and answers its contents in one expression.'
    messages: #(
      #(#class #on: 'An empty stream writing into a new buffer of the kind of the argument.')
      #(#class #with: 'A stream that starts with the argument and writes after it.')
      #(#nextPut: 'Writes one element (one byte in a string); answers it.')
      #(#nextPutAll: 'Writes all the elements of a collection; answers it.')
      #(#nextPutCharacter: 'Writes a character in UTF-8, whatever its code point.')
      #(#print: 'Writes the printString of an object.')
      #(#display: 'Writes the displayString of an object.')
      #(#<< 'The same as display:, and cascades well: s << ''a'' ; << 3.')
      #(#space 'Writes a space; also tab and nl, and space: n.')
      #(#contents 'A copy of what was written.')
      #(#size 'The number of elements written.')
      #(#isEmpty 'True when nothing has been written.')
      #(#reset 'Forgets what was written, keeping the buffer.'))
    examples: {example. other}.
  page prerequisites: #(#streams). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refAssociationBasics title: 'Keys and values'
    source: '| a |
a := #x -> 1.
a value: 2.
{a key. a value. a printString. (#x -> 2) = a. (Association key: #y value: 3) value. (1 -> 2 -> 3) key}'
    check: [:value :session | value = {#x. 2. '#x->2'. true. 3. 1 -> 2}].
  example browse: Object selector: #->.
  other := TutorialExample id: #refAssociationDictionary title: 'Associations in a Dictionary'
    source: '| d pairs |
d := Dictionary new.
d add: #a -> 1; add: #b -> 2.
pairs := OrderedCollection new.
d associationsDo: [:assoc | pairs add: assoc key -> (assoc value * 10)].
(pairs asSortedCollection: [:x :y | x key <= y key]) asArray'
    check: [:value :session | value = {#a -> 10. #b -> 20}].
  other browse: Association selector: #key.
  page := ReferencePage on: Association
    summary: 'An Association pairs a key with a value; key -> value, sent to any object, creates one.
Dictionaries add them (add:) and hand them to associationsDo:, and an Array of associations is a
convenient way to write small tables. Two associations are equal when both keys and values are
equal, but the hash depends on the key only. value: changes the value; there is no key: message. Binary
messages go left to right: 1 -> 2 -> 3 is (1 -> 2) -> 3.'
    messages: #(
      #(#class #key:value: 'A new association.')
      #(#key 'The key.')
      #(#value 'The value.')
      #(#value: 'Replaces the value.')
      #(#= 'True when the argument is an Association with equal key and equal value.')
      #(#hash 'The hash of the key.')
      #(#printOn: 'Writes key->value, each with its printString.')
      #(#setKey:value: 'Sets both parts; used by key:value:.'))
    examples: {example. other}.
  page prerequisites: #(#collectionDictionary). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refBehaviorMethods title: 'Asking a class about its methods'
    source: '{Association includesSelector: #key. Association includesSelector: #printString.
 Association whichClassIncludesSelector: #printString. (Association >> #key) selector.
 Association sourceCodeAt: #key. Association instVarNames. (Association selectors includes: #value:)}'
    check: [:value :session | value = {true. false. Object. #key. 'key [ ^key ]'. #('key' 'value'). true}].
  example browse: Behavior selector: #whichClassIncludesSelector:.
  other := TutorialExample id: #refBehaviorMeta title: 'Classes and metaclasses'
    source: '{Association class. Association class isMeta. Association isMeta.
 Association class instanceClass. Association class class. Association classSide == Association class}'
    check: [:value :session | value = {Association class. true. false. Association. Metaclass. true}].
  other browse: Behavior selector: #isMeta.
  page := ReferencePage on: Behavior
    summary: 'Behavior is the common superclass of Class and Metaclass: what any class knows about its
methods and instance variables. selectors, includesSelector: and >> look only at the methods the
class defines itself; whichClassIncludesSelector: walks up the superclasses. Every class has a
metaclass (Association class) that holds its class-side methods; isMeta, instanceClass and
classSide go from one to the other. compile: and removeSelector: change the code: they are recorded
in the class history and the change log. A method is checked when it is installed, and some kernel
methods (arithmetic of SmallInteger) are sealed.'
    messages: #(
      #(#selectors 'The selectors the class defines itself, sorted, in an Array.')
      #(#includesSelector: 'True when the class itself defines the selector.')
      #(#>> 'The CompiledMethod of a selector defined by the class; an error if absent.')
      #(#compiledMethodAt:ifAbsent: 'The same, with a block for an absent selector.')
      #(#sourceCodeAt: 'The source of a method of the class.')
      #(#whichClassIncludesSelector: 'The class (this one or a superclass) that defines the selector, or nil.')
      #(#instVarNames 'The names of the instance variables added by this class, as Strings.')
      #(#allInstVarNames 'All the instance variable names, inherited ones first.')
      #(#subclasses 'The direct subclasses, sorted by name.')
      #(#allSubclasses 'All the subclasses, depth first.')
      #(#allInstances 'An Array of the live instances, found by a bounded walk of the heap.')
      #(#compile: 'Compiles and installs a method from its source; CompileError on a syntax error.')
      #(#removeSelector: 'Removes a method of the class; an error if it has none.')
      #(#isMeta 'True for a metaclass.')
      #(#instanceClass 'The class itself, or for a metaclass its sole instance.')
      #(#classSide 'The metaclass.')
      #(#definitionString 'The class definition, in the syntax of the kernel files.')
      #(#category 'The name of its category, as shown by the Browser.'))
    examples: {example. other}.
  page prerequisites: #(#reflection). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refClassQuestions title: 'Names, superclasses and understanding'
    source: '{Fraction name. Fraction superclass. Fraction allSuperclasses asArray.
 Fraction inheritsFrom: Number. Fraction canUnderstand: #floor. Fraction isClass. 3 isClass.
 Fraction article}'
    check: [:value :session | value = {#Fraction. Number. {Number. Magnitude. Object}. true. true. true. false. 'a'}].
  example browse: Class selector: #inheritsFrom:.
  other := TutorialExample id: #refClassInstances title: 'Creating instances'
    source: '{Array new: 3. (String new: 2) size. ((String new: 2) at: 1) value.
 Object new class. Association new key}'
    check: [:value :session | value = {{nil. nil. nil}. 2. 0. Object. nil}].
  other browse: Class selector: #new:.
  page := ReferencePage on: Class
    summary: 'A Class describes its instances: their instance variables, their methods (through
Behavior) and its place in the hierarchy. new creates an instance whose variables are nil; new:
creates an indexed one (Array, String) of that size, filled with nil or zero bytes. A class does
not run an initialize method by itself: write a class-side constructor that calls one. Classes are
usually defined in a file or the Browser with the syntax Object subclass: Counter [ | count | … ];
subclass: and instanceVariableNames: do the same by messages, recorded in the class history. A class
is also an object: its class is its metaclass.'
    messages: #(
      #(#name 'The name, a Symbol.')
      #(#superclass 'The direct superclass, nil for Object.')
      #(#allSuperclasses 'An OrderedCollection of the superclasses, nearest first.')
      #(#inheritsFrom: 'True when the argument is a superclass, at any depth.')
      #(#canUnderstand: 'True when the instances understand the selector, inherited methods included.')
      #(#new 'A new instance, its variables at nil.')
      #(#new: 'A new indexed instance of that size.')
      #(#basicNew 'Allocation without any redefinition: what new does by default.')
      #(#subclass: 'Creates or redefines a subclass with that name.')
      #(#instanceVariableNames: 'Adds instance variables to the class.')
      #(#isClass 'True; Object answers false.')
      #(#article '''a'' or ''an'', for messages such as an Error.')
      #(#printOn: 'Writes the name.'))
    examples: {example. other}.
  page prerequisites: #(#objects #reflection). TutorialLibrary register: page
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Behavior BlockClosure Boolean BoxedFloat64 Character Class Error Exception False
  Float Fraction Integer LargeNegativeInteger LargePositiveInteger Magnitude Metaclass Number Object ReadStream
  ReferencePage SmallFloat64 SmallInteger Stream String Symbol True TutorialExample TutorialLibrary
  UndefinedObject WriteStream"
