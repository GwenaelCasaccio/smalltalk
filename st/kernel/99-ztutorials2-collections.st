"Collections générales : parcours anglais, sources uniques exécutées par les tests des tutoriels."
Eval [
  | example other page |
  example := TutorialExample id: #arraySlots title: 'Create and fill a fixed-size array'
    source: '| colors |
colors := Array new: 3.
colors at: 1 put: #red; at: 2 put: #green.
{colors size. colors first. colors at: 2. colors last}'
    check: [:value :session | value = #(3 red green nil)].
  example browse: Array selector: #at:put:.
  other := TutorialExample id: #arrayCopy title: 'Copy slots and handle a missing index'
    source: '| original changed |
original := Array with: 10 with: 20 with: 30.
changed := original copy.
changed at: 2 put: 99.
{original. changed copyFrom: 2 to: 3. original at: 4 ifAbsent: [#outside]}'
    check: [:value :session | value = #(#(10 20 30) #(99 30) outside)].
  other browse: Array selector: #at:ifAbsent:.
  page := TutorialPage id: #collectionArray title: 'Array: fixed-size indexed objects' topic: 'Collections'
    text: 'Choose Array when the number of slots is known. Each slot can hold any object.
Array new: 3 creates three nil slots. Indexes run from 1 to size, never from 0.
The first example fills two slots and returns #(3 red green nil).

Use at: to read, at:put: to replace, and copyFrom:to: to extract an inclusive range.
Arrays cannot grow with add:. Use OrderedCollection when the number of elements changes.
at:ifAbsent: handles an invalid index explicitly; plain at: signals IndexOutOfRange.

The second example copies the slot storage before replacing a value. This is a shallow copy:
objects stored in the slots are still shared. Try changing the second slot of changed and
inspect original: its second slot stays 20. collect: on an Array returns another Array.'
    examples: {example. other}.
  page prerequisites: #(#collections). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #byteArrayValues title: 'Store bytes, not characters'
    source: '| bytes |
bytes := ByteArray with: 0 with: 127 with: 255.
{bytes asArray. bytes inject: 0 into: [:sum :byte | sum + byte]}'
    check: [:value :session | value = #(#(0 127 255) 382)].
  example browse: ByteArray selector: #at:put:.
  other := TutorialExample id: #byteArrayCopy title: 'Copy a binary slice before editing it'
    source: '| packet payload |
packet := ByteArray with: 1 with: 2 with: 3 with: 4.
payload := packet copyFrom: 2 to: 3.
payload at: 1 put: 255.
{packet asArray. payload asArray. (ByteArray new: 0) isEmpty}'
    check: [:value :session | value = #(#(1 2 3 4) #(255 3) true)].
  other browse: ByteArray selector: #copyFrom:to:.
  page := TutorialPage id: #collectionByteArray title: 'ByteArray: binary data' topic: 'Collections'
    text: 'Choose ByteArray for binary payloads rather than arbitrary objects or text.
It has a fixed number of indexed slots containing integers from 0 to 255. Indexing starts at 1.
The first example stores both endpoints of the byte range and computes the checksum 382.

Use new:, at:, at:put: and copyFrom:to: as with Array. asArray exposes the byte values as
ordinary integers, which is useful when inspecting a payload. A byte is not a Character:
write 65 to a ByteArray, but $A to a String.

The second example copies bytes 2 through 3 and edits the copy without changing the packet.
Try selecting packet and payload separately and inspecting them. For text, use String and
its UTF-8 protocol rather than assuming that each byte is a complete Unicode character.'
    examples: {example. other}.
  page prerequisites: #(#collectionArray). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #stringEditing title: 'Edit your own string and split words'
    source: '| text |
text := ''small talk'' copy.
text at: 1 put: $S.
{text. text copyFrom: 1 to: 5. text substrings asArray}'
    check: [:value :session | value = #('Small talk' 'Small' #('Small' 'talk'))].
  example browse: String selector: #substrings.
  other := TutorialExample id: #stringUnicode title: 'Distinguish UTF-8 bytes from code points'
    source: '| text |
text := String fromCodePoints: #(99 97 102 233).
{text size. text utf8Size. (text utf8At: 4) value.
 (text utf8CopyFrom: 4 to: 4) codePoints}'
    check: [:value :session | value = #(5 4 233 #(233))].
  other browse: String selector: #utf8At:.
  page := TutorialPage id: #collectionString title: 'String: text and UTF-8' topic: 'Collections'
    text: 'Choose String for text. Single quotes delimit a string; $S is a Character.
Strings have fixed byte length. Work on a copy when editing a literal or text owned by another
object. The first example changes the initial letter, extracts Small and splits two words.

In this image size, at: and do: work on UTF-8 bytes; at: wraps each byte in a Character.
Use utf8Size, utf8At:, utf8CopyFrom:to:, characters or codePoints for Unicode code points.
The second example builds a four-letter word whose last letter has code point 233:
it occupies five bytes, but four code points. These are not display-column counts.

Use aString , anotherString to concatenate a few strings, or WriteStream to build large text.
substrings separates words. Despite its name, lines also separates words in this image:
use splitLines for actual lines. Try adding code point 8364 to the second example and compare
the byte count with the code-point count.'
    examples: {example. other}.
  page prerequisites: #(#collectionByteArray). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #symbolInterning title: 'Intern a name and use it as a key'
    source: '| name settings |
name := ''status'' asSymbol.
settings := Dictionary new.
settings at: name put: #ready.
{name == #status. settings at: #status. name size}'
    check: [:value :session | value = #(true ready 6)].
  example browse: String selector: #asSymbol.
  other := TutorialExample id: #symbolText title: 'Edit text without changing its symbol'
    source: '| text |
text := #status asString copy.
text at: 1 put: $S.
{#status asString. text. #at:put: numArgs}'
    check: [:value :session | value = #('status' 'Status' 2)].
  other browse: Symbol selector: #asString.
  page := TutorialPage id: #collectionSymbol title: 'Symbol: interned immutable names' topic: 'Collections'
    text: 'Symbol is a String subclass used for names, selectors and fixed dictionary keys.
#status is a symbol literal. asSymbol interns text: within the same symbol table the same name
denotes the same symbol object. The first example retrieves a value using that identity.

Symbols are frozen: do not send at:put: to edit them. Convert to a String and copy the text
when you need an editable spelling. The second example leaves #status unchanged and reports
that the keyword selector #at:put: takes two arguments.

Prefer String for external or continually changing data, Symbol for a bounded vocabulary of
names. A lightweight vat can have its own symbol table, so equal spellings from different
tables need not be identical. See the Vats and Modules tutorials for those boundaries.'
    examples: {example. other}.
  page prerequisites: #(#collectionString #collectionDictionary). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #intervalSteps title: 'Describe a descending range'
    source: '| range |
range := 10 to: 4 by: -2.
{range size. range at: 2. range asArray}'
    check: [:value :session | value = #(4 8 #(10 8 6 4))].
  example browse: Interval selector: #at:.
  other := TutorialExample id: #intervalMaterialize title: 'Handle an empty range and sort a materialized copy'
    source: '| empty numbers |
empty := 1 to: 0.
numbers := (5 to: 1 by: -1) asArray.
numbers sort.
{empty isEmpty. numbers}'
    check: [:value :session | value = #(true #(1 2 3 4 5))].
  other browse: Interval selector: #collect:.
  page := TutorialPage id: #collectionInterval title: 'Interval: computed numeric ranges' topic: 'Collections'
    text: 'Choose Interval to describe a numeric sequence without storing every element.
1 to: 5 includes both endpoints. Add by: for a step; a descending interval needs a negative
step. Always use a nonzero step. The first example describes 10, 8, 6, 4 and reads its second value.

do: iterates, collect: builds an Array, and inject:into: reduces the range to one result.
Only read indexes from 1 through size; do not rely on at: to validate an Interval index.
A range pointing away from its endpoint, such as 1 to: 0, is empty.

Intervals are immutable: at:put: and in-place sort are not supported. Materialize with asArray
or asOrderedCollection before editing or sorting, as in the second example. Try changing
the step of the first range to -3 and predict its size and final element before checking it.'
    examples: {example. other}.
  page prerequisites: #(#collectionArray). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #orderedQueue title: 'Use a growing collection as a queue'
    source: '| queue next |
queue := OrderedCollection new.
queue add: #build; addLast: #test; addFirst: #lint.
next := queue removeFirst.
{next. queue asArray}'
    check: [:value :session | value = #(lint #(build test))].
  example browse: OrderedCollection selector: #addFirst:.
  other := TutorialExample id: #orderedCopy title: 'Insert and remove without editing the original'
    source: '| tasks changed |
tasks := OrderedCollection with: #build with: #test.
changed := tasks copy.
changed add: #deploy beforeIndex: 2; remove: #test.
{tasks asArray. changed asArray. changed remove: #missing ifAbsent: [#notFound]}'
    check: [:value :session | value = #(#(build test) #(build deploy) notFound)].
  other browse: OrderedCollection selector: #add:beforeIndex:.
  page := TutorialPage id: #collectionOrdered title: 'OrderedCollection: growing sequences' topic: 'Collections'
    text: 'Choose OrderedCollection when insertion order matters and the size changes.
Unlike Array new: 10, OrderedCollection new: 10 reserves capacity but starts empty.
Use add: or addLast: to append and addFirst: to prepend. The first example processes lint first.

Indexes run from 1 to size. at:put: replaces an existing slot; it does not append.
add:beforeIndex: inserts and shifts later elements. removeFirst and removeLast support queues
and stacks; check isEmpty before removing from an empty collection.

copy duplicates the storage, not the elements. The second example edits a separate task list
and handles a missing removal explicitly. add: returns its argument, not the collection:
use a cascade ending in yourself when a construction expression should return the collection.
Try removing the last task instead of #test and inspect both lists.'
    examples: {example. other}.
  page prerequisites: #(#collectionArray). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #sortedNumbers title: 'Keep values sorted as they arrive'
    source: '| scores |
scores := SortedCollection new.
scores addAll: #(30 10 20 10).
{scores asArray. scores includes: 20. scores median}'
    check: [:value :session | value = #(#(10 10 20 30) true 10)].
  example browse: SortedCollection selector: #add:.
  other := TutorialExample id: #sortedCriterion title: 'Choose and replace the ordering criterion'
    source: '| words shortestFirst |
words := SortedCollection sortBlock: [:a :b | a size <= b size].
words addAll: #(''pear'' ''fig'' ''plum'' ''a'').
shortestFirst := words asArray.
words sortBlock: [:a :b | a size >= b size].
{shortestFirst. words asArray}'
    check: [:value :session | value = #(#('a' 'fig' 'pear' 'plum') #('pear' 'plum' 'fig' 'a'))].
  other browse: SortedCollection selector: #sortBlock:.
  page := TutorialPage id: #collectionSorted title: 'SortedCollection: maintained ordering' topic: 'Collections'
    text: 'Choose SortedCollection for a mutable sequence kept in sorted order.
The default criterion is <=. Duplicates are retained, unlike a Set. The first example inserts
unsorted scores and shows the lower middle value returned by median for an even-sized sequence.

A sort block takes two values and answers whether the first may come before the second.
Use <= or an equivalent non-strict comparison so equal values preserve insertion order.
The second example sorts by word length, then reverses that criterion with sortBlock:.
Changing the criterion re-sorts existing elements.

Insert through add: or addAll:. Positional writes, addFirst: and addLast: are refused because
they could break the order. Do not mutate an element in a way that changes its ordering key
without re-sorting. Try adding another four-letter word and observe its place among ties.'
    examples: {example. other}.
  page prerequisites: #(#collectionOrdered). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #dictionaryCounts title: 'Count values with explicit missing-key behavior'
    source: '| counts |
counts := Dictionary new.
#(''red'' ''blue'' ''red'') do: [:word |
  counts at: word put: (counts at: word ifAbsent: [0]) + 1].
{counts at: ''red''. counts at: ''blue''. counts at: ''green'' ifAbsent: [0]}'
    check: [:value :session | value = #(2 1 0)].
  example browse: Dictionary selector: #at:ifAbsent:.
  other := TutorialExample id: #dictionaryIndependent title: 'Build an independent table and distinguish nil from absence'
    source: '| original changed |
original := Dictionary new.
original at: #status put: #draft; at: #optional put: nil.
changed := Dictionary new.
original keysAndValuesDo: [:key :value | changed at: key put: value].
changed at: #status put: #published.
{original at: #status. changed at: #status. original includesKey: #optional.
 original at: #optional. changed removeKey: #missing ifAbsent: [#notFound]}'
    check: [:value :session | value = #(draft published true nil notFound)].
  other browse: Dictionary selector: #keysAndValuesDo:.
  page := TutorialPage id: #collectionDictionary title: 'Dictionary: mutable key-value lookup' topic: 'Collections'
    text: 'Choose Dictionary to look up values by keys rather than integer positions.
Keys use = and hash: equal keys must have equal hashes. Inserting an existing key replaces its
value. The first example counts red twice and blue once, with zero for an absent color.

at: signals an error for a missing key. Use at:ifAbsent: for a fallback or at:ifAbsentPut:
to compute and store a default. includesKey: distinguishes an absent key from a stored nil.
do: visits values; keysDo:, keysAndValuesDo: and associationsDo: expose keys and associations.
There is no promised iteration order. Do not change a key in a way that changes its hash.

Important in this image: Dictionary copy shares its backing storage; it is not an independent
table. Build a fresh dictionary with keysAndValuesDo:, as in the second example. The entries
themselves remain shared. Dictionary equality is identity, not comparison of entries.
Try adding a key only to changed, then compare both sizes.'
    examples: {example. other}.
  page prerequisites: #(#collections). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #identityDictionaryKeys title: 'Keep equal but distinct objects as separate keys'
    source: '| first second labels |
first := ''item'' copy.
second := ''item'' copy.
labels := IdentityDictionary new.
labels at: first put: #first; at: second put: #second.
{first = second. first == second. labels size. labels at: first. labels at: second}'
    check: [:value :session | value = #(true false 2 first second)].
  example browse: IdentityDictionary selector: #key:matches:.
  other := TutorialExample id: #identityDictionaryMutation title: 'Find the same key object after editing it'
    source: '| key labels |
key := ''tag'' copy.
labels := IdentityDictionary new.
labels at: key put: #kept.
key at: 1 put: $T.
{labels at: key. labels at: ''Tag'' copy ifAbsent: [#missing]. key}'
    check: [:value :session | value = #(kept missing 'Tag')].
  other browse: IdentityDictionary selector: #hashOf:.
  page := TutorialPage id: #collectionIdentityDictionary title: 'IdentityDictionary: keys compared by identity' topic: 'Collections'
    text: 'Choose IdentityDictionary to attach information to particular objects, not equal values.
It has the Dictionary protocol, but compares keys with == and hashes them with identityHash.
The first example copies the same spelling twice: = is true, == is false, and both keys survive.

A lookup must use the exact key object. Another string with the same spelling is not enough.
The second example edits a key and still retrieves its label through that same object:
its identity did not change. An ordinary Dictionary is inappropriate for such mutable keys.

Iteration order is unspecified. Like Dictionary, copy does not make an independent backing
table; populate a new IdentityDictionary when you need one. Choose Dictionary for names and
value-based lookup, IdentityDictionary for object annotations, graph traversal or object caches.
Try replacing labels with Dictionary in the first example and predict the resulting size.'
    examples: {example. other}.
  page prerequisites: #(#collectionDictionary #collectionString). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #setUniqueness title: 'Remove duplicates by value'
    source: '| names |
names := Set new.
names add: ''red'' copy; add: ''red'' copy; add: ''blue''.
{names size. names includes: ''red''. names asSortedArray}'
    check: [:value :session | value = #(2 true #('blue' 'red'))].
  example browse: Set selector: #add:.
  other := TutorialExample id: #setRemoval title: 'Remove, filter and present a deterministic result'
    source: '| numbers |
numbers := Set new.
numbers addAll: #(1 2 3).
numbers remove: 2.
{(numbers select: [:each | each odd]) asSortedArray.
 numbers remove: 4 ifAbsent: [#missing]. numbers size}'
    check: [:value :session | value = #(#(1 3) missing 2)].
  other browse: Set selector: #remove:ifAbsent:.
  page := TutorialPage id: #collectionSet title: 'Set: distinct values without ordering' topic: 'Collections'
    text: 'Choose Set when membership matters but positions and duplicate counts do not.
add: keeps at most one element for each = value. Equality and hashing must agree.
The first example adds two equal strings but keeps only two distinct color names.

Use includes: to test membership, remove: to delete, and remove:ifAbsent: when absence is normal.
do: visits every element, but the order is unspecified: there is no useful first inserted element
and no indexed at: protocol. Sort a materialized result for display or deterministic comparisons.

The second example removes 2, filters odd values and handles a missing value explicitly.
In this image Set inherits collect: and select: from Collection: their result is an
OrderedCollection, not a Set. Use asSet to restore uniqueness after a transformation.
Set copy shares its backing dictionary; populate a new Set for independent membership changes.
Keep elements hash-stable while stored; use IdentitySet when membership must follow identity.'
    examples: {example. other}.
  page prerequisites: #(#collectionDictionary #collectionSorted). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #identitySetMembers title: 'Deduplicate references rather than equal values'
    source: '| first second seen |
first := ''node'' copy.
second := ''node'' copy.
seen := IdentitySet new.
seen add: first; add: second; add: first.
{first = second. seen size. seen includes: first. seen includes: ''node'' copy}'
    check: [:value :session | value = #(true 2 true false)].
  example browse: IdentitySet selector: #dictionaryClass.
  other := TutorialExample id: #identitySetMutation title: 'Track and remove a mutable object'
    source: '| object seen |
object := ''node'' copy.
seen := IdentitySet new.
seen add: object.
object at: 1 put: $N.
seen remove: object.
{object. seen isEmpty. seen remove: object ifAbsent: [#alreadyRemoved]}'
    check: [:value :session | value = #('Node' true alreadyRemoved)].
  other browse: IdentitySet selector: #remove:ifAbsent:.
  page := TutorialPage id: #collectionIdentitySet title: 'IdentitySet: distinct object identities' topic: 'Collections'
    text: 'Choose IdentitySet for visited objects, graph nodes or other identity-based membership.
It uses IdentityDictionary internally, so membership compares ==, not =.
The first example stores two equal but distinct strings and ignores adding the same reference twice.

Use the Set protocol: add:, includes:, remove:, remove:ifAbsent: and do:.
There is no promised order and no indexed access. The second example edits an element and then
removes it using the same reference. A fresh string with identical contents would not match.

Inherited collect: and select: produce OrderedCollection. Converting with asSet would switch
back to value equality; populate a fresh IdentitySet explicitly if identity must be preserved.
copy shares its backing dictionary, so also start a fresh IdentitySet for independent changes.
Try adding second a second time in the first example: the size remains 2.'
    examples: {example. other}.
  page prerequisites: #(#collectionSet #collectionIdentityDictionary). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #pListVersions title: 'Prepend while keeping and sharing the old list'
    source: '| previous current |
previous := PList withAll: #(2 3).
current := previous copyWithFirst: 1.
{previous asArray. current asArray. current rest == previous}'
    check: [:value :session | value = #(#(2 3) #(1 2 3) true)].
  example browse: PList selector: #copyWithFirst:.
  other := TutorialExample id: #pListTraversal title: 'Take, drop and filter immutable lists'
    source: '| list |
list := PList withAll: #(1 2 3 4).
{(list take: 2) asArray. (list drop: 2) asArray.
 (list select: [:each | each odd]) asArray. PList empty isEmpty}'
    check: [:value :session | value = #(#(1 2) #(3 4) #(1 3) true)].
  other browse: PList selector: #drop:.
  page := TutorialPage id: #collectionPList title: 'PList: persistent linked lists' topic: 'Collections'
    text: 'Persistent means functional and immutable, not automatically saved to disk.
An update returns a new collection while old versions remain valid. Unchanged structure is shared;
the elements themselves are not deep-frozen. Reassign a variable to keep a returned version.

Choose PList for a stack, recursive processing or cheap prepend/rest operations.
PList empty creates an empty list; withAll: preserves input order. copyWithFirst: prepends in
constant time, and rest returns the shared tail. Unlike PVector, copyWith: also PREPENDS.
The first example proves that current rest is the exact previous list, not a rebuilt copy.

Sequential traversal is efficient; at: walks from the head, so prefer do: to repeated indexing.
take: copies a prefix, drop: shares a tail, and collect:/select: return PList.
Check isEmpty before first or rest. Mutation messages such as add: and at:put: signal errors.
Try keeping current and prepending another value: both earlier versions remain unchanged.'
    examples: {example. other}.
  page prerequisites: #(#collections #collectionOrdered). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #pVectorVersions title: 'Append and remove the last value functionally'
    source: '| previous current |
previous := PVector withAll: #(10 20).
current := previous copyWith: 30.
{previous asArray. current asArray. current copyWithoutLast = previous}'
    check: [:value :session | value = #(#(10 20) #(10 20 30) true)].
  example browse: PVector selector: #copyWith:.
  other := TutorialExample id: #pVectorUpdate title: 'Replace an indexed value in a new version'
    source: '| original changed |
original := PVector withAll: #(10 20 30).
changed := original copyAt: 2 put: 99.
{original at: 2. changed at: 2. changed at: 4 ifAbsent: [#outside].
 (changed collect: [:each | each + 1]) asArray}'
    check: [:value :session | value = #(20 99 outside #(11 100 31))].
  other browse: PVector selector: #copyAt:put:.
  page := TutorialPage id: #collectionPVector title: 'PVector: persistent indexed sequences' topic: 'Collections'
    text: 'Choose PVector for versioned sequences needing indexed access and append.
It uses a width-32 tree with a tail: updates share unaffected structure instead of copying the
entire sequence. Indexes start at 1. withAll: preserves input order.

copyWith: APPENDS, unlike PList copyWith:. copyWithoutLast removes the last element in a new
version and requires a nonempty vector. The first example keeps the old two-element vector
and derives both a longer and a shorter version without mutating either.

Use copyAt:put: instead of at:put:. at:ifAbsent: handles missing indexes explicitly;
plain at: signals IndexOutOfRange. collect: and select: return PVector.
The second example keeps 20 in the original while placing 99 in the new version.
Try replacing the first element and inspecting both roots. Persistence does not itself write a
database: storing either version still requires the normal ObjectDB transaction.'
    examples: {example. other}.
  page prerequisites: #(#collectionArray #collectionPList). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #pMapVersions title: 'Keep earlier key-value versions'
    source: '| draft published withoutStatus |
draft := PMap withAll: {#status -> #draft. #count -> 2}.
published := draft copyAt: #status put: #published.
withoutStatus := published copyWithoutKey: #status.
{draft at: #status. published at: #status.
 withoutStatus includesKey: #status. published size}'
    check: [:value :session | value = #(draft published false 2)].
  example browse: PMap selector: #copyAt:put:.
  other := TutorialExample id: #pMapTransform title: 'Transform values while preserving keys'
    source: '| counts doubled selected |
counts := PMap withAll: {#apples -> 2. #pears -> 3}.
doubled := counts collect: [:each | each * 2].
selected := doubled select: [:each | each > 4].
{doubled at: #apples. selected keys asSortedArray.
 counts at: #missing ifAbsent: [0]}'
    check: [:value :session | value = #(4 #(pears) 0)].
  other browse: PMap selector: #collect:.
  page := TutorialPage id: #collectionPMap title: 'PMap: persistent hashed key-value lookup' topic: 'Collections'
    text: 'Choose PMap for immutable, versioned dictionaries with value-based keys.
empty creates an empty map. withAll: accepts Associations (key -> value) or a Dictionary.
copyAt:put: replaces or adds a binding; copyWithoutKey: removes one. Keep the returned map.
The first example leaves the draft unchanged after publishing and removing a key.

Keys use = and hash, with no iteration-order guarantee. do: visits values;
keysAndValuesDo: visits pairs. Unlike Dictionary collect:, PMap collect: returns a PMap with
the SAME KEYS and transformed values. select: filters by value and also returns a PMap.
The second example doubles counts and keeps only pears.

at:ifAbsent: handles missing keys. includesKey: distinguishes absence from a stored nil.
Keys must remain hash-stable. For maps saved in ObjectDB, prefer value hashes such as numbers,
strings or symbols: identity hashes may differ between database sessions.
Try adding a key to doubled and verify that counts size is still 2.'
    examples: {example. other}.
  page prerequisites: #(#collectionDictionary #collectionPList). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #pSetVersions title: 'Add and remove without changing the original set'
    source: '| previous current |
previous := PSet withAll: #(1 2 2).
current := (previous copyWith: 3) copyWithout: 1.
{previous asSortedArray. current asSortedArray. previous includes: 1}'
    check: [:value :session | value = #(#(1 2) #(2 3) true)].
  example browse: PSet selector: #copyWith:.
  other := TutorialExample id: #pSetAlgebra title: 'Compute union, intersection and difference'
    source: '| left right |
left := PSet withAll: #(1 2 3).
right := PSet withAll: #(3 4).
{(left union: right) asSortedArray. (left intersection: right) asSortedArray.
 (left difference: right) asSortedArray}'
    check: [:value :session | value = #(#(1 2 3 4) #(3) #(1 2))].
  other browse: PSet selector: #intersection:.
  page := TutorialPage id: #collectionPSet title: 'PSet: persistent distinct values' topic: 'Collections'
    text: 'Choose PSet for versioned membership without ordering or duplicates.
It uses PMap internally, with = and hash for elements. withAll: removes duplicates.
copyWith: and copyWithout: return new sets; add: and remove: are not mutation shortcuts.
The first example retains #(1 2) while deriving the set containing 2 and 3.

union:, intersection: and difference: return persistent sets and leave their inputs intact.
The second example sorts only for display: the set itself has no promised iteration order.
Try exchanging the operands of difference:; unlike union, difference is not symmetric.

collect: and select: return PSet, so a transformation can merge equal output values.
Elements must stay hash-stable. Structural immutability does not freeze a mutable element.
As with PMap, use value-hashed elements when saving a PSet in ObjectDB.'
    examples: {example. other}.
  page prerequisites: #(#collectionSet #collectionPMap). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #pSortedMapRange title: 'Traverse an inclusive key range'
    source: '| prices selected |
prices := PSortedMap withAll: {30 -> ''pear''. 10 -> ''apple''. 20 -> ''plum''}.
selected := OrderedCollection new.
prices from: 15 to: 30 keysAndValuesDo: [:key :value | selected add: value].
{prices keys. prices firstKey. prices lastKey. selected asArray}'
    check: [:value :session | value = #(#(10 20 30) 10 30 #('plum' 'pear'))].
  example browse: PSortedMap selector: #from:to:keysAndValuesDo:.
  other := TutorialExample id: #pSortedMapVersions title: 'Remove a key and traverse in reverse order'
    source: '| original changed reverseKeys |
original := PSortedMap withAll: {1 -> #one. 2 -> #two. 3 -> #three}.
changed := original copyWithoutKey: 2.
reverseKeys := OrderedCollection new.
changed reverseKeysAndValuesDo: [:key :value | reverseKeys add: key].
{original keys. changed keys. reverseKeys asArray. PSortedMap empty firstKey}'
    check: [:value :session | value = #(#(1 2 3) #(1 3) #(3 1) nil)].
  other browse: PSortedMap selector: #copyWithoutKey:.
  page := TutorialPage id: #collectionPSortedMap title: 'PSortedMap: persistent ordered keys' topic: 'Collections'
    text: 'Choose PSortedMap for versioned key-value lookup plus ordered traversal or range queries.
It uses a balanced AVL tree, not a hash table. Use mutually comparable keys of a consistent kind,
such as all integers or all strings, with consistent < and = behavior.

Construct with empty or withAll: Associations. copyAt:put: and copyWithoutKey: return new maps.
keysAndValuesDo: visits ascending keys; reverseKeysAndValuesDo: visits descending keys.
from:to:keysAndValuesDo: includes both bounds when present. The first example selects keys
20 and 30 without visiting unrelated values in the result.

firstKey and lastKey return nil for an empty map. do: visits values in key order.
collect: keeps keys and transforms values; select: filters values, both returning PSortedMap.
The second example preserves the original and obtains reverse keys #(3 1) from a derived map.
Try changing the lower range bound from 15 to 20: key 20 remains included.'
    examples: {example. other}.
  page prerequisites: #(#collectionPMap #collectionSorted). TutorialLibrary register: page.

]

Eval [
  | example other page |
  example := TutorialExample id: #pSortedSetRange title: 'Keep unique values sorted and select a range'
    source: '| values selected |
values := PSortedSet withAll: #(5 1 3 3 2).
selected := OrderedCollection new.
values from: 2 to: 4 do: [:each | selected add: each].
{values asArray. values first. values last. selected asArray}'
    check: [:value :session | value = #(#(1 2 3 5) 1 5 #(2 3))].
  example browse: PSortedSet selector: #from:to:do:.
  other := TutorialExample id: #pSortedSetVersions title: 'Derive a new set and read it backwards'
    source: '| original changed descending |
original := PSortedSet withAll: #(1 2 3).
changed := (original copyWithout: 2) copyWith: 4.
descending := OrderedCollection new.
changed reverseDo: [:each | descending add: each].
{original asArray. changed asArray. descending asArray. PSortedSet empty isEmpty}'
    check: [:value :session | value = #(#(1 2 3) #(1 3 4) #(4 3 1) true)].
  other browse: PSortedSet selector: #copyWithout:.
  page := TutorialPage id: #collectionPSortedSet title: 'PSortedSet: persistent ordered distinct values' topic: 'Collections'
    text: 'Choose PSortedSet when you need immutable membership, uniqueness and sorted traversal.
It uses PSortedMap internally: elements must be mutually comparable with consistent < and =.
Unlike SortedCollection, it removes duplicates. Unlike PSet, its iteration order is sorted.

Construct with empty or withAll:. Use copyWith: to add and copyWithout: to remove in a new
version. asArray returns ascending values, reverseDo: traverses descending values, and
from:to:do: includes both bounds. The first example keeps 1, 2, 3, 5 and selects 2 and 3.

first and last return nil for an empty set; check isEmpty when nil could itself be significant.
collect: and select: return PSortedSet, retaining sorted uniqueness. A mapping must produce
comparable output values. The second example derives #(1 3 4) without changing #(1 2 3).
Try adding 3 again: the size does not grow.'
    examples: {example. other}.
  page prerequisites: #(#collectionPSet #collectionPSortedMap). TutorialLibrary register: page.
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ByteArray Dictionary IdentityDictionary IdentitySet Interval OrderedCollection PList PMap
  PSet PSortedMap PSortedSet PVector Set SortedCollection String Symbol TutorialExample TutorialLibrary
  TutorialPage"
