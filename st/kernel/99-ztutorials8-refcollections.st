"Reference pages of the Assistant (ReferencePage, 99-ztutorials6-reference.st): collections, dates
 and times, regular expressions. Each page complements the matching tutorial of the Collections
 topic (99-ztutorials2-collections.st) and links to it through its prerequisites. Every result
 shown here was checked in this image; the examples run in the tutorial tests."

"--- abstract collection protocols"
Eval [
  | example other page |
  example := TutorialExample id: #refCollectionReduce title: 'Reduce, count and search'
    source: '| prices |
prices := #(12 5 30 8).
{prices inject: 0 into: [:sum :p | sum + p].
 prices sum.
 prices count: [:p | p < 10].
 prices detect: [:p | p > 100] ifNone: [#none].
 prices anySatisfy: [:p | p > 20].
 prices max}'
    check: [:value :session | value = #(55 55 2 none true 30)].
  example browse: Collection selector: #inject:into:.
  other := TutorialExample id: #refCollectionResultClasses title: 'Which class do select: and collect: answer?'
    source: '| numbers set |
numbers := #(1 2 3 4).
set := Set withAll: numbers.
{(numbers collect: [:n | n * n]) class name.
 (numbers select: [:n | n even]) class name.
 (set collect: [:n | n \\ 2]) class name.
 (numbers select: [:n | n even]) asArray.
 (set sortedCopyBy: [:a :b | a > b]) asArray}'
    check: [:value :session | value = #(#Array #OrderedCollection #OrderedCollection #(2 4) #(4 3 2 1))].
  other browse: Collection selector: #select:.
  page := ReferencePage on: Collection
    summary: 'Collection is the abstract root of the collections: it defines the protocol that every
collection shares (iterate, transform, filter, reduce, convert) on top of do:, add: and size.
Do not instantiate it: create an Array, an OrderedCollection, a Set, a Dictionary or a persistent
collection. In this image select:, reject: and the generic collect: answer an OrderedCollection;
only some classes keep their own class (Array collect:, Interval collect: answer an Array; the
persistent collections answer a persistent collection). detect: without ifNone: signals an Error
when nothing matches; max and min signal one on an empty collection, while sum and average answer 0.'
    messages: #(
      #(#do: 'Evaluates the block with each element.')
      #(#collect: 'A collection of the block''s results; an OrderedCollection unless the class answers its own kind.')
      #(#select: 'The elements for which the block answers true.')
      #(#reject: 'The elements for which the block answers false.')
      #(#detect:ifNone: 'The first element accepted by the block, or the value of the second block.')
      #(#inject:into: 'Folds the elements into one value: the block receives the accumulator and an element.')
      #(#count: 'How many elements the block accepts.')
      #(#anySatisfy: 'True when the block accepts at least one element.')
      #(#allSatisfy: 'True when the block accepts every element (true for an empty collection).')
      #(#includes: 'True when an element is equal (=) to the argument.')
      #(#isEmpty 'True when the collection has no element; notEmpty is its opposite.')
      #(#ifEmpty: 'The value of the block when empty, the receiver otherwise.')
      #(#size 'The number of elements.')
      #(#sum 'The sum of the elements; 0 for an empty collection.')
      #(#max 'The largest element; an Error on an empty collection.')
      #(#do:separatedBy: 'Like do:, evaluating the second block between two elements.')
      #(#asArray 'The elements in a new Array.')
      #(#asOrderedCollection 'The elements in an OrderedCollection.')
      #(#asSet 'The distinct elements in a Set.')
      #(#asSortedArray 'The elements sorted by <= in a new Array.')
      #(#sortedCopyBy: 'The elements sorted by the two-argument block, the receiver unchanged.')
      #(#class #withAll: 'A new collection holding the elements of the argument.'))
    examples: {example. other}.
  page prerequisites: #(#collections). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refSequenceableSearch title: 'Find positions and extract parts'
    source: '| letters |
letters := #(#a #b #c #b #a).
{letters indexOf: #b.
 letters indexOf: #b startingAt: 3.
 letters indexOf: #z.
 letters findFirstIndex: [:x | x ~= #a].
 letters copyFrom: 4.
 (letters copyFrom: 1 to: 2) , #(#z)}'
    check: [:value :session | value = #(2 4 0 2 #(#b #a) #(#a #b #z))].
  example browse: SequenceableCollection selector: #indexOf:startingAt:.
  other := TutorialExample id: #refSequenceablePairs title: 'Walk with indexes and pairs'
    source: '| names ages lines total |
names := #(''Ada'' ''Alan'').
ages := #(36 41).
lines := OrderedCollection new.
names with: ages do: [:n :a | lines add: n , '' '' , a printString].
total := 0.
ages doWithIndex: [:a :i | total := total + (a * i)].
{lines asArray. total. ages reverse. ages readStream next}'
    check: [:value :session | value = #(#('Ada 36' 'Alan 41') 118 #(41 36) 36)].
  other browse: SequenceableCollection selector: #with:do:.
  page := ReferencePage on: SequenceableCollection
    summary: 'SequenceableCollection is the abstract protocol of the collections whose elements have
positions from 1 to size: Array, String, ByteArray, Interval. OrderedCollection is not one of its
subclasses in this image (it inherits from Collection directly) but answers the same messages.
indexOf: answers 0 when the element is absent; copyFrom:to: and , answer a new collection; sort
and sort: reorder the receiver in place. The parallel messages (parallelCollect:, parallelDo:…)
spread the work over worker VMs: their blocks must be closed (see the parallelism guide).'
    messages: #(
      #(#first 'The element at index 1.')
      #(#last 'The element at index size.')
      #(#at:ifAbsent: 'The element at the index, or the value of the block when the index is outside 1 to size.')
      #(#indexOf: 'The index of the first element equal to the argument, or 0.')
      #(#indexOf:startingAt: 'Like indexOf:, starting the search at the given index.')
      #(#findFirstIndex: 'The index of the first element accepted by the block, or 0.')
      #(#copyFrom:to: 'A new collection with the elements between both indexes, inclusive.')
      #(#copyFrom: 'A new collection from the index to the end.')
      #(#, 'A new collection: the receiver followed by the argument.')
      #(#reverse 'A new collection with the elements in reverse order.')
      #(#reverseDo: 'Evaluates the block with each element, from the last one.')
      #(#doWithIndex: 'Evaluates the block with each element and its index.')
      #(#keysAndValuesDo: 'Evaluates the block with each index and its element.')
      #(#with:do: 'Evaluates the block with the elements of the same index in both collections.')
      #(#allButLastDo: 'Evaluates the block with every element but the last.')
      #(#sort 'Sorts the receiver in place by <=.')
      #(#sort: 'Sorts the receiver in place by the two-argument block.')
      #(#readStream 'A ReadStream on the elements.')
      #(#parallelCollect: 'Like collect:, computed by worker VMs (Workers default); results stay in order.'))
    examples: {example. other}.
  page prerequisites: #(#collections #refCollection). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #refArrayedConstruct title: 'Build fixed-size collections'
    source: '| zeros squares text |
zeros := Array new: 3 withAll: 0.
squares := Array streamContents: [:s | 1 to: 4 do: [:i | s nextPut: i * i]].
text := String streamContents: [:s | s nextPutAll: ''n=''; print: squares size].
{zeros. squares. text. [zeros add: 1] on: Error do: [:e | #cannotGrow]}'
    check: [:value :session | value = #(#(0 0 0) #(1 4 9 16) 'n=4' cannotGrow)].
  example browse: ArrayedCollection class selector: #streamContents:.
  page := ReferencePage on: ArrayedCollection
    summary: 'ArrayedCollection is the abstract class of the fixed-size indexed collections whose
elements are stored in the object itself: Array, ByteArray, String, Symbol. Its size is set at
creation (new:) and never changes: add: signals an Error; use copyWith: or an OrderedCollection to
grow. Its class side builds instances: with: up to four elements, withAll: from any collection,
new:withAll: filled with one value, and streamContents: from a WriteStream.'
    messages: #(
      #(#class #new: 'A new instance with that many elements: nil for an Array, 0 for a ByteArray.')
      #(#class #new:withAll: 'A new instance of that size, every element set to the value.')
      #(#class #with:with: 'A new instance holding the arguments (with: takes one to four).')
      #(#class #withAll: 'A new instance holding the elements of the collection, in order.')
      #(#class #streamContents: 'A new instance holding what the block writes on the stream it receives.')
      #(#at: 'The element at the index; IndexOutOfRange outside 1 to size.')
      #(#at:put: 'Replaces the element at the index and answers the value.')
      #(#size 'The fixed number of elements.')
      #(#add: 'Signals an Error: an arrayed collection cannot grow.')
      #(#word64At: 'Reads a little-endian 64-bit unsigned integer from the 8 bytes starting at the index (byte collections).'))
    examples: {example}.
  page prerequisites: #(#collectionArray #refSequenceableCollection). TutorialLibrary register: page
]

"--- concrete indexed collections"
Eval [
  | example other page |
  example := TutorialExample id: #refArrayFill title: 'Fill ranges and read safely'
    source: '| slots |
slots := Array new: 5.
slots atAllPut: 0.
slots from: 2 to: 4 put: 1.
{slots. slots at: 9 ifAbsent: [#outside]. slots isArray. #(1 2) = #(1 2) copy}'
    check: [:value :session | value = #(#(0 1 1 1 0) outside true true)].
  example browse: Array selector: #from:to:put:.
  other := TutorialExample id: #refArrayTyped title: 'A typed array chooses its storage'
    source: '| bytes |
bytes := Array ofType: ''Integer'' new: 3.
bytes at: 1 put: 7.
{bytes storageKind. bytes asArray. (bytes at: 2 put: 300; storageKind). bytes asArray}'
    check: [:value :session | value = #(bytes #(7 0 0) general #(7 300 0))].
  other browse: Array class selector: #ofType:new:.
  page := ReferencePage on: Array
    summary: 'Array is the general fixed-size sequence: indexes 1 to size, any object in each slot,
nil in the slots of Array new: n. A brace expression {a. b} builds one from computed values, a
literal #(1 #a ''text'') from constants. = compares the elements in order (an Array is never equal
to an OrderedCollection with the same elements). collect: answers an Array, select: and reject: an
OrderedCollection. copy is shallow: the elements are shared. Array ofType: n new: answers a
TypedArray whose storage follows the element type (bytes for small integers, a String for
characters) and switches to general slots at the first value outside it.'
    messages: #(
      #(#class #new: 'An Array of that many nil slots.')
      #(#class #ofType:new: 'A TypedArray of that size whose storage is chosen by the type name.')
      #(#at: 'The element at the index; IndexOutOfRange outside 1 to size.')
      #(#at:put: 'Stores the value at the index and answers it.')
      #(#at:ifAbsent: 'The element at the index, or the block''s value outside 1 to size.')
      #(#atAllPut: 'Stores the value in every slot.')
      #(#from:to:put: 'Stores the value in the slots between both indexes, inclusive.')
      #(#= 'True for another Array (or sequence of the same class) with equal elements in the same order.')
      #(#collect: 'A new Array of the block''s results.')
      #(#select: 'An OrderedCollection of the accepted elements.')
      #(#isArray 'True: tells an Array from other objects without asking for its class.')
      #(#printOn: 'Writes the elements between parentheses, as (1 2 3 ).')
      #(#elementsExchangeIdentityWith: 'Swaps the identity of each element with the element at the same index of the argument (become:).'))
    examples: {example. other}.
  page prerequisites: #(#collectionArray #refArrayedCollection). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refByteArrayWords title: 'Read and write a little-endian word'
    source: '| bytes |
bytes := ByteArray new: 8.
bytes word64At: 1 put: 258.
{bytes asArray. bytes word64At: 1}'
    check: [:value :session | value = #(#(2 1 0 0 0 0 0 0) 258)].
  example browse: ArrayedCollection selector: #word64At:put:.
  other := TutorialExample id: #refByteArrayRange title: 'Values outside a byte are refused'
    source: '| bytes |
bytes := ByteArray with: 1 with: 200.
{[bytes at: 1 put: 256] on: IndexOutOfRange do: [:e | #rejected].
 (bytes collect: [:b | b * 2]) class name.
 (bytes copyFrom: 2 to: 2) class name.
 bytes printString}'
    check: [:value :session | value = #(rejected #Array #ByteArray 'ByteArray (1 200 )')].
  other browse: ArrayedCollection selector: #at:put:.
  page := ReferencePage on: ByteArray
    summary: 'ByteArray holds bytes: integers from 0 to 255, stored one per byte in the object
(new: n starts with zeros). It answers the messages of ArrayedCollection and defines none of its
own. Storing a value outside 0 to 255, a negative number or a Character fails with an
IndexOutOfRange error whose text speaks of the index: the slot rejects the value, not the index.
collect: answers an Array (the results need not be bytes); copyFrom:to: and , stay ByteArrays.
word64At: and word64At:put: read and write 64-bit little-endian words, as image files use.'
    messages: #(
      #(#class #new: 'A ByteArray of that many zero bytes.')
      #(#class #withAll: 'A ByteArray holding the integers of the collection.')
      #(#at: 'The byte at the index, an integer from 0 to 255.')
      #(#at:put: 'Stores a byte; any other value signals IndexOutOfRange.')
      #(#size 'The number of bytes.')
      #(#copyFrom:to: 'A new ByteArray with the bytes between both indexes.')
      #(#, 'A new ByteArray: the receiver''s bytes followed by the argument''s.')
      #(#collect: 'An Array of the block''s results (not a ByteArray).')
      #(#asArray 'The bytes as an Array of integers, handy to inspect or compare.')
      #(#= 'True for a ByteArray with the same bytes.')
      #(#word64At: 'The unsigned little-endian 64-bit word made of the 8 bytes from the index.')
      #(#word64At:put: 'Writes the 8 little-endian bytes of a value from 0 to 2^64 - 1 and answers it.'))
    examples: {example. other}.
  page prerequisites: #(#collectionByteArray #refArrayedCollection). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refOrderedStack title: 'Stack, queue and positional removal'
    source: '| items |
items := OrderedCollection withAll: #(#a #b #c #d).
{items removeLast. items removeFirst. items removeIndex: 1. items asArray.
 [OrderedCollection new removeFirst] on: Error do: [:e | #empty]}'
    check: [:value :session | value = #(d a b #(c) empty)].
  example browse: OrderedCollection selector: #removeIndex:.
  other := TutorialExample id: #refOrderedResults title: 'Results stay OrderedCollections'
    source: '| items |
items := OrderedCollection withAll: #(3 1 2).
items sort.
{items = (OrderedCollection withAll: #(1 2 3)).
 items = #(1 2 3).
 (items , #(4)) class name.
 (items copyFrom: 2 to: 3) asArray.
 items add: 5.
 items asArray}'
    check: [:value :session | value = #(true false #OrderedCollection #(2 3) 5 #(1 2 3 5))].
  other browse: OrderedCollection selector: #=.
  page := ReferencePage on: OrderedCollection
    summary: 'OrderedCollection is the growing sequence: add: appends, addFirst: prepends, both in amortized
constant time, and removeFirst and removeLast make it a queue or a stack. In this image it inherits
from Collection, not from SequenceableCollection, and implements the indexed protocol itself.
at:put: only replaces an existing element (IndexOutOfRange on an empty collection); removing from
an empty one signals an Error. add: answers its argument: end a cascade with yourself. = compares
the elements in order but only with another OrderedCollection. copy copies the storage.'
    messages: #(
      #(#class #new 'An empty OrderedCollection (new: n only reserves room: its size is still 0).')
      #(#add: 'Appends the element and answers it.')
      #(#addFirst: 'Inserts the element at the front and answers it.')
      #(#addAll: 'Appends every element of the argument and answers the argument.')
      #(#add:beforeIndex: 'Inserts the element before the index (size + 1 appends).')
      #(#removeFirst 'Removes and answers the first element.')
      #(#removeLast 'Removes and answers the last element.')
      #(#removeIndex: 'Removes and answers the element at the index.')
      #(#remove:ifAbsent: 'Removes the first element equal to the argument, or answers the block''s value.')
      #(#removeAll 'Empties the collection.')
      #(#at: 'The element at the index; IndexOutOfRange outside 1 to size.')
      #(#at:put: 'Replaces an existing element; never appends.')
      #(#indexOf: 'The index of the first equal element, or 0.')
      #(#copyFrom:to: 'A new OrderedCollection with the elements between both indexes.')
      #(#, 'A new OrderedCollection: the receiver followed by the argument.')
      #(#sort: 'Sorts the elements in place with the block.')
      #(#copy 'An independent OrderedCollection with the same elements.')
      #(#= 'True for an OrderedCollection with equal elements in the same order.'))
    examples: {example. other}.
  page prerequisites: #(#collectionOrdered #refCollection). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refSortedQueries title: 'Ends, median and insertion point'
    source: '| scores |
scores := #(40 10 30 20 50) asSortedCollection.
{scores first. scores last. scores median.
 scores indexForInserting: 35.
 scores removeFirst. scores asArray}'
    check: [:value :session | value = #(10 50 30 4 10 #(20 30 40 50))].
  example browse: SortedCollection selector: #median.
  other := TutorialExample id: #refSortedResort title: 'Change the order, keep the rules'
    source: '| words |
words := #(''pear'' ''fig'' ''apple'') asSortedCollection.
words sortBlock: [:a :b | a size <= b size].
{words asArray.
 [words addFirst: ''kiwi''] on: Error do: [:e | #refused].
 (words collect: [:w | w size]) class name.
 words copy class name}'
    check: [:value :session | value = #(#('fig' 'pear' 'apple') refused #OrderedCollection #SortedCollection)].
  other browse: SortedCollection selector: #sortBlock:.
  page := ReferencePage on: SortedCollection
    summary: 'SortedCollection keeps its elements ordered by its sort block (by default
[:a :b | a <= b]): add: inserts each element at its place, by binary search, after the equal ones
(ties keep their arrival order). Messages that would choose a position (addFirst:, addLast:,
add:beforeIndex:, at:put:) signal an Error. sortBlock: replaces the block and re-sorts. collect:
answers an OrderedCollection, since the results need not be comparable; copy stays sorted.'
    messages: #(
      #(#class #sortBlock: 'An empty SortedCollection ordered by the two-argument block.')
      #(#add: 'Inserts the element at its sorted place and answers it.')
      #(#addAll: 'Inserts every element of the argument, re-sorting once when there are many.')
      #(#first 'The smallest element for the sort block.')
      #(#last 'The largest element for the sort block.')
      #(#median 'The middle element (the lower middle for an even size).')
      #(#indexForInserting: 'The index where add: would put the argument.')
      #(#includes: 'True when an equal element is present, found by binary search.')
      #(#removeFirst 'Removes and answers the smallest element.')
      #(#sortBlock 'The block that orders the elements.')
      #(#sortBlock: 'Replaces the sort block and re-sorts the elements.')
      #(#addFirst: 'Signals an Error: the position comes from the sort block.')
      #(#at:put: 'Signals an Error: elements cannot be placed by index.')
      #(#collect: 'An OrderedCollection of the block''s results, in the sorted order.'))
    examples: {example. other}.
  page prerequisites: #(#collectionSorted #refOrderedCollection). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refIntervalSteps title: 'Steps, membership and exact fractions'
    source: '| odd quarters |
odd := 1 to: 10 by: 3.
quarters := 0 to: 1 by: 1/4.
{odd asArray. odd size. odd last. odd includes: 7. odd includes: 8.
 quarters size. (quarters at: 2) printString. (1 to: 100) sum}'
    check: [:value :session | value = #(#(1 4 7 10) 4 10 true false 5 '(1/4)' 5050)].
  example browse: Interval selector: #size.
  other := TutorialExample id: #refIntervalResults title: 'What an Interval answers'
    source: '| range |
range := 1 to: 5.
{(range collect: [:i | i * i]) class name.
 (range select: [:i | i odd]) class name.
 range reverse.
 (range copyFrom: 2 to: 3) class name.
 range at: 9.
 (5 to: 1) isEmpty}'
    check: [:value :session | value = #(#Array #OrderedCollection #(5 4 3 2 1) #Array 9 true)].
  other browse: Interval selector: #at:.
  page := ReferencePage on: Interval
    summary: 'Interval is an arithmetic progression computed on demand: from, to and a nonzero step
(1 by default), so (1 to: 1000000) costs no memory. Number>>to: and to:by: build one; the bounds and
step may be fractions or floats. It is read-only: at:put: signals an Error. collect:, reverse and
copyFrom:to: answer an Array, select: an OrderedCollection. Careful: at: does not check its index,
(1 to: 5) at: 9 answers 9; stay within 1 to size. Its printString shows the elements, (1 3 5 ),
like an Array, so ask for its class when in doubt.'
    messages: #(
      #(#class #from:to:by: 'The interval from the first number to the second by the step; to:by: sent to a number is the same.')
      #(#size 'The number of elements; 0 when the step points away from the end.')
      #(#at: 'The element at the index, computed as from + (index - 1) * step, without bounds check.')
      #(#first 'The first element (the start).')
      #(#last 'The last element reached by the step, which may be before the end bound.')
      #(#do: 'Evaluates the block with each element, in order.')
      #(#reverseDo: 'Evaluates the block with each element, from the last one.')
      #(#includes: 'True when the argument is one of the elements.')
      #(#collect: 'An Array of the block''s results.')
      #(#reverse 'An Array of the elements in reverse order.')
      #(#asArray 'The elements in an Array, to edit or sort them.')
      #(#at:put: 'Signals an Error: an Interval cannot be changed.')
      #(#printOn: 'Writes the elements between parentheses, like an Array.'))
    examples: {example. other}.
  page prerequisites: #(#collectionInterval #refSequenceableCollection). TutorialLibrary register: page
]

"--- hashed collections"
Eval [
  | example other page |
  example := TutorialExample id: #refDictionaryAtIfAbsent title: 'Missing keys, nil values, removal'
    source: '| stock |
stock := Dictionary new.
stock at: #apple put: 3; at: #pear put: nil.
{stock at: #kiwi ifAbsent: [0].
 stock at: #fig ifAbsentPut: [7].
 stock includesKey: #pear.
 stock at: #pear ifAbsent: [#absent].
 stock removeKey: #apple.
 stock keys asSortedArray.
 [stock at: #apple] on: Error do: [:e | e messageText]}'
    check: [:value :session | value = #(0 7 true nil 3 #(#fig #pear) 'key not found')].
  example browse: Dictionary selector: #at:ifAbsentPut:.
  other := TutorialExample id: #refDictionaryIdentity title: 'Equality is identity, copy shares storage'
    source: '| a b shared |
a := Dictionary new. a at: #x put: 1.
b := Dictionary new. b at: #x put: 1.
shared := a copy.
shared at: #y put: 2.
{a = b. a includesKey: #y. (a values inject: 0 into: [:s :v | s + v]). (a collect: [:v | v * 10]) class name}'
    check: [:value :session | value = #(false true 3 #OrderedCollection)].
  other browse: Dictionary selector: #keys.
  page := ReferencePage on: Dictionary
    summary: 'Dictionary maps keys to values, comparing keys by = and hash (open addressing, grown
as needed). A key may map to nil: test with includesKey: or at:ifAbsent:, not by reading nil.
Iteration follows the hash order, not the insertion order: sort keys before showing them. do:,
select: and collect: work on the values and answer an OrderedCollection. Two pitfalls specific to
this image: = is identity (two dictionaries with the same contents are not equal), and copy shares
the key and value storage of the original but not its count, so a pair added to the copy appears
in the original while its size stays unchanged: never modify a copy, build a new Dictionary and
at:put: each pair to get an independent one. A key must not change while it is in the table.'
    messages: #(
      #(#class #new: 'An empty Dictionary with room for about that many keys.')
      #(#at:put: 'Associates the value with the key and answers the value.')
      #(#at: 'The value of the key; an Error (key not found) when it is absent.')
      #(#at:ifAbsent: 'The value of the key, or the value of the block.')
      #(#at:ifAbsentPut: 'The value of the key, storing the block''s value first when the key is absent.')
      #(#includesKey: 'True when the key is present, even with a nil value.')
      #(#includes: 'True when a value (not a key) is equal to the argument.')
      #(#removeKey: 'Removes the key and answers its value; an Error when absent.')
      #(#removeKey:ifAbsent: 'Removes the key and answers its value, or the block''s value.')
      #(#keys 'The keys in an OrderedCollection, in hash order.')
      #(#values 'The values in an OrderedCollection, in hash order.')
      #(#keysAndValuesDo: 'Evaluates the block with each key and its value.')
      #(#associationsDo: 'Evaluates the block with each key -> value Association.')
      #(#do: 'Evaluates the block with each value.')
      #(#add: 'Stores an Association (key -> value) and answers it.')
      #(#size 'The number of keys.')
      #(#asPMap 'An immutable PMap with the same pairs.'))
    examples: {example. other}.
  page prerequisites: #(#collectionDictionary #refCollection). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #refIdentityDictionaryKeys title: 'Equal is not identical'
    source: '| first second table |
first := ''key'' copy.
second := ''key'' copy.
table := IdentityDictionary new.
table at: first put: 1; at: #name put: 2.
{table at: second ifAbsent: [#none].
 table at: first.
 table at: ''name'' asSymbol.
 (IdentityDictionary new at: (2 raisedTo: 100) put: 1; yourself) at: (2 raisedTo: 100) ifAbsent: [#none]}'
    check: [:value :session | value = #(none 1 2 none)].
  example browse: IdentityDictionary selector: #key:matches:.
  page := ReferencePage on: IdentityDictionary
    summary: 'IdentityDictionary is a Dictionary whose keys are compared by == and identityHash:
two equal strings are two different keys, and a key may change without being lost. It suits
tables keyed by objects themselves (an object to its properties, a node already visited). Symbols
and small integers are unique, so they behave as in a Dictionary; large integers, fractions and
strings built at run time are not: two equal values are usually different objects. It inherits
the whole Dictionary protocol, including = being identity and copy sharing the storage.'
    messages: #(
      #(#at:put: 'Associates the value with the very object given as key.')
      #(#at:ifAbsent: 'The value stored under this very object, or the block''s value.')
      #(#includesKey: 'True when this very object is a key.')
      #(#removeKey:ifAbsent: 'Removes this very object as key, or answers the block''s value.')
      #(#keysAndValuesDo: 'Evaluates the block with each key and its value.')
      #(#key:matches: 'The key comparison: ==, where Dictionary uses =.')
      #(#hashOf: 'The hash of a key: identityHash, where Dictionary uses hash.'))
    examples: {example}.
  page prerequisites: #(#collectionIdentityDictionary #refDictionary). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refSetMembership title: 'Add, test and remove members'
    source: '| tags |
tags := Set new.
tags add: ''smalltalk'' copy; add: ''vm''; add: ''smalltalk'' copy.
{tags size. tags includes: ''vm''. tags add: ''jit''.
 tags remove: ''missing'' ifAbsent: [#absent].
 tags asSortedArray.
 (tags collect: [:t | t size]) class name}'
    check: [:value :session | value = #(2 true 'jit' absent #('jit' 'smalltalk' 'vm') #OrderedCollection)].
  example browse: Set selector: #add:.
  other := TutorialExample id: #refSetCopy title: 'copy shares, withAll: copies'
    source: '| base shared independent |
base := Set withAll: #(1 2).
shared := base copy.
independent := Set withAll: base.
shared add: 3.
independent add: 4.
{base size. independent size. base = (Set withAll: base)}'
    check: [:value :session | value = #(3 3 false)].
  other browse: Collection class selector: #withAll:.
  page := ReferencePage on: Set
    summary: 'Set holds distinct elements, compared by = and hash (it is built on a Dictionary), with
no order: iterate over asSortedArray for a stable display. add: answers its argument, adding an
equal element again changes nothing, and remove: signals an Error for an absent element. As in
this image Dictionary does, = is identity and copy shares the storage: Set withAll: aSet makes an
independent copy. collect: and select: answer an OrderedCollection (collect: may produce
duplicates); asSet removes them. Set has no union: or intersection:; PSet has both.'
    messages: #(
      #(#add: 'Adds the element unless an equal one is present, and answers it.')
      #(#addAll: 'Adds every element of the argument and answers the argument.')
      #(#includes: 'True when an equal element is present (a hashed lookup).')
      #(#remove: 'Removes the equal element; an Error when there is none.')
      #(#remove:ifAbsent: 'Removes the equal element, or answers the block''s value.')
      #(#size 'The number of distinct elements.')
      #(#do: 'Evaluates the block with each element, in no particular order.')
      #(#collect: 'An OrderedCollection of the block''s results.')
      #(#asSortedArray 'The elements sorted in an Array, for display or comparison.')
      #(#copy 'A Set sharing the storage of the receiver: use Set withAll: for an independent one.')
      #(#class #withAll: 'A new Set holding the distinct elements of the collection.'))
    examples: {example. other}.
  page prerequisites: #(#collectionSet #refCollection). TutorialLibrary register: page
]

"--- persistent collections"
Eval [
  | example page |
  example := TutorialExample id: #refPListSharing title: 'Prepend, split and share tails'
    source: '| list more |
list := PList withAll: #(1 2 3 4).
more := list copyWith: 0.
{more asArray. list asArray.
 (list take: 2) asArray. (list drop: 2) asArray.
 (list drop: 2) == list rest rest.
 (list , (PList withAll: #(5))) asArray.
 [list add: 9] on: Error do: [:e | #immutable]}'
    check: [:value :session | value = #(#(0 1 2 3 4) #(1 2 3 4) #(1 2) #(3 4) true #(1 2 3 4 5) immutable)].
  example browse: PList selector: #drop:.
  page := ReferencePage on: PList
    summary: 'PList is an immutable singly linked list: copyWith: (or copyWithFirst:) answers a new
list with the element in front, in constant time, and shares the whole old list as its tail; rest
and drop: also share. The size is stored, so size is immediate, but at: and last walk the list.
Messages that would modify it (add:, remove:, at:put:) signal an Error. copy answers the list
itself, = compares elements in order, and collect: and select: answer PLists.'
    messages: #(
      #(#class #withAll: 'A PList with the elements of the collection, in the same order.')
      #(#class #empty 'The empty list.')
      #(#copyWith: 'A new list with the element in front (prepends, unlike Array copyWith:).')
      #(#copyWithFirst: 'A new list with the element in front, sharing the receiver as its tail.')
      #(#first 'The first element; an Error for an empty list.')
      #(#rest 'The list without its first element, shared, in constant time.')
      #(#take: 'A new list with the first n elements (copied).')
      #(#drop: 'The list without its first n elements (shared).')
      #(#, 'A new list: a copy of the receiver followed by the argument, shared.')
      #(#reverse 'A new list in reverse order.')
      #(#copyWithout: 'A new list without the elements equal to the argument.')
      #(#at: 'The element at the index, reached by walking from the front.')
      #(#size 'The number of elements, stored.')
      #(#= 'True for a PList with equal elements in the same order.'))
    examples: {example}.
  page prerequisites: #(#collectionPList #refCollection). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #refPVectorVersions title: 'Versions of an indexed sequence'
    source: '| v w big |
v := PVector withAll: #(#a #b #c).
w := v copyAt: 2 put: #x.
big := PVector empty.
1 to: 2000 do: [:i | big := big copyWith: i].
{v asArray. w asArray. (v copyWith: #d) asArray. v copyWithoutLast asArray.
 [v copyAt: 4 put: #d] on: IndexOutOfRange do: [:e | #outside].
 big size. big at: 1500. big depth}'
    check: [:value :session | value = #(#(#a #b #c) #(#a #x #c) #(#a #b #c #d) #(#a #b) outside 2000 1500 2)].
  example browse: PVector selector: #copyAt:put:.
  page := ReferencePage on: PVector
    summary: 'PVector is an immutable indexed sequence: a trie of width 32 with a tail, so reading,
replacing (copyAt:put:), appending (copyWith:) and dropping the last element (copyWithoutLast)
copy only one path, a few small nodes even for millions of elements. Every version stays valid and
shares what did not change. copyAt:put: only replaces, it never appends past size. collect:,
select: and copyFrom:to: answer PVectors; = compares elements in order with another PVector.'
    messages: #(
      #(#class #withAll: 'A PVector holding the elements of the collection.')
      #(#class #new:withAll: 'A PVector of that size, each element the value.')
      #(#at: 'The element at the index; IndexOutOfRange outside 1 to size.')
      #(#at:ifAbsent: 'The element at the index, or the block''s value.')
      #(#copyAt:put: 'A new version with the element at the index replaced.')
      #(#copyWith: 'A new version with the element appended.')
      #(#copyWithoutLast 'A new version without its last element.')
      #(#copyFrom:to: 'A new PVector with the elements between both indexes.')
      #(#indexOf: 'The index of the first equal element, or 0.')
      #(#first 'The first element.')
      #(#last 'The last element.')
      #(#size 'The number of elements.')
      #(#depth 'The number of levels of the trie (structure inspection).')
      #(#= 'True for a PVector with equal elements in the same order.'))
    examples: {example}.
  page prerequisites: #(#collectionPVector #refCollection). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #refPMapEquality title: 'Values compared by contents'
    source: '| m n |
m := PMap keys: #(#a #b) values: #(1 2).
n := (PMap empty copyAt: #b put: 2) copyAt: #a put: 1.
{m = n. (m copyAt: #a put: 1) == m.
 (m copyAt: #a put: 9) = m.
 m at: #b ifPresent: [:v | v * 10].
 m at: #z ifPresent: [:v | v * 10].
 m keys asSortedArray.
 ((m collect: [:v | v + 1]) at: #a)}'
    check: [:value :session | value = #(true true false 20 nil #(#a #b) 2)].
  example browse: PMap selector: #at:ifPresent:.
  page := ReferencePage on: PMap
    summary: 'PMap is an immutable hash map (a CHAMP trie): copyAt:put: and copyWithoutKey: answer a
new version that shares the unchanged nodes with the old one. Keys are compared by = and hash.
Unlike Dictionary, = compares the contents (two maps built in a different order are equal) and a
PMap may itself be a key. Storing a value equal to the one present answers the same map.
collect: keeps the keys and transforms the values; select: and keysAndValuesSelect: filter pairs.
In an object database, use keys with a value hash (numbers, strings, symbols, persistent collections).'
    messages: #(
      #(#class #keys:values: 'A PMap pairing the keys with the values of the same index.')
      #(#class #withAll: 'A PMap from Associations or from a Dictionary.')
      #(#at: 'The value of the key; an Error (key not found) when it is absent.')
      #(#at:ifAbsent: 'The value of the key, or the block''s value.')
      #(#at:ifPresent: 'The block''s value on the value of the key, or nil when absent.')
      #(#includesKey: 'True when the key is present.')
      #(#copyAt:put: 'A new version with the key set to the value (the receiver if nothing changes).')
      #(#copyWithoutKey: 'A new version without the key (the receiver if the key is absent).')
      #(#copyWith: 'A new version with the Association added.')
      #(#keys 'The keys in an Array, in hash order.')
      #(#values 'The values, in the order of keys.')
      #(#keysAndValuesDo: 'Evaluates the block with each key and its value.')
      #(#collect: 'A PMap with the same keys and the block''s results as values.')
      #(#keysAndValuesSelect: 'A PMap with the pairs accepted by the two-argument block.')
      #(#asDictionary 'A new mutable Dictionary with the same pairs.')
      #(#= 'True for a PMap with equal keys mapped to equal values.'))
    examples: {example}.
  page prerequisites: #(#collectionPMap #refDictionary). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #refPSetAlgebra title: 'Set algebra and sets as keys'
    source: '| a b table |
a := PSet withAll: #(1 2 3).
b := PSet withAll: #(2 3 4).
table := Dictionary new.
table at: (PSet withAll: #(1 2)) put: #pair.
{(a union: b) asSortedArray. (a intersection: b) asSortedArray. (a difference: b) asSortedArray.
 (a union: #(9)) class name. (a copyWith: 1) == a.
 a = (PSet withAll: #(3 2 1)).
 table at: (PSet withAll: #(2 1))}'
    check: [:value :session | value = #(#(1 2 3 4) #(2 3) #(1) #PSet true true pair)].
  example browse: PSet selector: #union:.
  page := ReferencePage on: PSet
    summary: 'PSet is an immutable set of distinct elements (a PMap whose values are true):
copyWith: and copyWithout: answer new versions sharing structure, or the receiver itself when
nothing changes. It offers the set algebra that Set lacks: union:, intersection: and difference:
accept any collection and answer a PSet. = compares the members and hash follows, so a PSet can
be a Dictionary key. collect: and select: answer PSets (collect: merges equal results).'
    messages: #(
      #(#class #withAll: 'A PSet of the distinct elements of the collection.')
      #(#class #empty 'The empty PSet.')
      #(#includes: 'True when an equal element is a member.')
      #(#copyWith: 'A new version with the element (the receiver when already present).')
      #(#copyWithout: 'A new version without the element.')
      #(#union: 'A PSet of the members of both.')
      #(#intersection: 'A PSet of the members common to both.')
      #(#difference: 'A PSet of the receiver''s members absent from the argument.')
      #(#collect: 'A PSet of the block''s results.')
      #(#select: 'A PSet of the accepted members.')
      #(#size 'The number of members.')
      #(#= 'True for a PSet with the same members, whatever the order of construction.'))
    examples: {example}.
  page prerequisites: #(#collectionPSet #refSet). TutorialLibrary register: page
]

"--- dates and times (86-date.st, 86-datetime.st)"
Eval [
  | example other page |
  example := TutorialExample id: #refDateArithmetic title: 'Calendar arithmetic'
    source: '| d |
d := Date year: 2024 month: 1 day: 31.
{(d addMonths: 1) isoString.
 (d addDays: 1) isoString.
 (Date year: 2027 month: 1 day: 1) - (Date year: 2026 month: 12 day: 25).
 ((Date year: 2027 month: 1 day: 1) - 1) isoString.
 d dayOfWeek. d dayOfYear. d isLeapYear.
 (Date year: 2026 month: 12 day: 29) startOfWeek isoString}'
    check: [:value :session | value = #('2024-02-29' '2024-02-01' 7 '2026-12-31' 3 31 true '2026-12-28')].
  example browse: Date selector: #addMonths:.
  other := TutorialExample id: #refDateParsing title: 'Read and compare dates'
    source: '| a b |
a := Date fromString: ''2026-12-29''.
b := Date year: 2026 month: 12 day: 29.
{a = b. a printString. Date fromString: ''2026-02-30''.
 a < (b addDays: 1). a lastOfMonth day.
 [Date year: 2023 month: 2 day: 29] on: Error do: [:e | #invalid]}'
    check: [:value :session | value = #(true '2026-12-29' nil true 31 invalid)].
  other browse: Date class selector: #fromString:.
  page := ReferencePage on: Date
    summary: 'Date is a day of the proleptic Gregorian calendar, counted in days since 1970-01-01:
immutable, a Magnitude (compared by <, max:, between:and:), printed in ISO form 2026-12-29.
year:month:day: rejects an invalid date with an Error; fromString: answers nil instead. A date
plus or minus an integer is another date, a date minus a date is a number of days; addMonths:
and addYears: clamp the day to the end of the month. dayOfWeek counts from 1 (Monday) to 7.
dayName, monthName and longString use French names by default (Date dayNames: changes them).
Date today reads the wall clock: under the test harness it is a fixed day.'
    messages: #(
      #(#class #year:month:day: 'The date; an Error when the month or the day is out of range.')
      #(#class #fromString: 'The date written YYYY-MM-DD, or nil when the text is not a valid date.')
      #(#class #today 'Today in local time (a fixed day under the deterministic harness).')
      #(#class #daysInMonth:year: 'The number of days of that month in that year.')
      #(#class #isLeapYear: 'True for a Gregorian leap year.')
      #(#year 'The year.')
      #(#month 'The month, from 1 to 12.')
      #(#day 'The day of the month.')
      #(#dayOfWeek 'The day of the week, 1 for Monday to 7 for Sunday.')
      #(#dayOfYear 'The day of the year, from 1.')
      #(#addDays: 'The date that many days later (negative: earlier).')
      #(#addMonths: 'The date that many months later, the day clamped to the end of the month.')
      #(#- 'With a Date, the number of days between them; with an integer, an earlier date.')
      #(#daysUntil: 'The number of days from the receiver to the argument.')
      #(#firstOfMonth 'The first day of the month.')
      #(#lastOfMonth 'The last day of the month.')
      #(#startOfWeek 'The Monday of the week.')
      #(#isoString 'The text YYYY-MM-DD.')
      #(#longString 'The day written out, with the names of Date dayNames and monthNames.')
      #(#atTime: 'A DateTime at that Time of the day, with the local offset.'))
    examples: {example. other}.
  page prerequisites: #(#outlines). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #refTimeArithmetic title: 'Times of day wrap at midnight'
    source: '| start |
start := Time hour: 9 minute: 30.
{start printString. (start + 45 minutes) printString.
 (start + 15 hours) printString.
 ((Time hour: 17 minute: 0) - start) printString.
 start minutesOfDay.
 (Time fromString: ''10:30:15'') second.
 Time fromString: ''24:00''}'
    check: [:value :session | value = #('09:30' '10:15' '00:30' '450 minutes' 570 15 nil)].
  example browse: Time selector: #+.
  page := ReferencePage on: Time
    summary: 'Time is a time of day without a date: a number of seconds from midnight (0 to 86399),
immutable and comparable. Adding or subtracting a Duration wraps around midnight; subtracting
another Time answers the Duration between them on the same day. hour:minute: rejects an invalid
time with an Error, fromString: answers nil. It prints as HH:MM, with :SS only when the seconds
are not zero. Time now depends on the wall clock: tests build their times with hour:minute:.'
    messages: #(
      #(#class #hour:minute: 'The time; an Error outside 0-23 and 0-59.')
      #(#class #hour:minute:second: 'The time with seconds.')
      #(#class #fromString: 'The time written HH:MM or HH:MM:SS, or nil.')
      #(#class #fromSeconds: 'The time that many seconds after midnight, modulo a day.')
      #(#class #noon 'Twelve o''clock.')
      #(#class #now 'The local time of the wall clock.')
      #(#hour 'The hour, 0 to 23.')
      #(#minute 'The minute, 0 to 59.')
      #(#second 'The second, 0 to 59.')
      #(#asSeconds 'The seconds since midnight.')
      #(#minutesOfDay 'The minutes since midnight.')
      #(#+ 'The time a Duration later, modulo a day.')
      #(#- 'With a Time, the Duration between them; with a Duration, an earlier time.')
      #(#isoString 'The text HH:MM or HH:MM:SS.'))
    examples: {example}.
  page prerequisites: #(#refDate). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #refDateTimeOffsets title: 'One instant, several offsets'
    source: '| utc paris |
utc := DateTime fromString: ''2026-12-17T10:00Z''.
paris := utc offset: 3600.
{utc printString. paris printString. paris isoString.
 utc = paris. utc hash = paris hash.
 (DateTime fromString: ''2026-12-17T10:00+02:00'') asUTC isoString}'
    check: [:value :session | value = #('2026-12-17 10:00' '2026-12-17 11:00' '2026-12-17T11:00:00+01:00' true true '2026-12-17T08:00:00+00:00')].
  example browse: DateTime selector: #offset:.
  other := TutorialExample id: #refDateTimeDifference title: 'Durations between instants'
    source: '| late early |
late := DateTime fromString: ''2026-12-31T23:30Z''.
early := DateTime fromString: ''2026-12-31T23:30+01:00''.
{(late - early) printString. early < late.
 (late + 45 minutes) printString. (late - 1 day) date isoString.
 (late atTime: Time noon) printString.
 DateTime fromString: ''2026-12-01T25:00Z''}'
    check: [:value :session | value = #('1 hour' true '2027-01-01 00:15' '2026-12-30' '2026-12-31 12:00' nil)].
  other browse: DateTime selector: #-.
  page := ReferencePage on: DateTime
    summary: 'DateTime is an instant: local seconds since 1970 plus a fixed offset from UTC in
seconds. There are no named time zones and no daylight saving rules (a choice of the agenda).
= and < compare the instants, whatever their offsets; offset:, asUTC and asLocal show the same
instant at another offset. fromString: reads ISO text (T or a space, optional seconds, Z or
+HH:MM; without them the local offset of the wall clock) and answers nil when invalid. printString
shows the local date and time without the offset; isoString includes it. For reproducible results,
give the offset explicitly: date:time:offset: or a text ending in Z.'
    messages: #(
      #(#class #fromString: 'The instant written in ISO form, or nil when the text is invalid.')
      #(#class #date:time:offset: 'The instant at that Date and Time, with the offset in seconds.')
      #(#class #date:time: 'The instant at that Date and Time, with the local offset of the wall clock.')
      #(#class #unixSeconds:offset: 'The instant that many UTC seconds after 1970, shown at the offset.')
      #(#class #now 'The current instant, at the local offset.')
      #(#date 'The local Date of the instant.')
      #(#time 'The local Time of the instant.')
      #(#offset 'The offset from UTC in seconds.')
      #(#offset: 'The same instant at another offset.')
      #(#asUTC 'The same instant at offset 0.')
      #(#asUnixSeconds 'The UTC seconds since 1970.')
      #(#+ 'The instant a Duration later, at the same offset.')
      #(#- 'With a DateTime, the Duration between the instants; with a Duration, an earlier instant.')
      #(#atTime: 'The same local day at another Time, same offset.')
      #(#= 'True for the same instant, whatever the offsets.')
      #(#isoString 'The text YYYY-MM-DDTHH:MM:SS+HH:MM.')
      #(#displayString 'The local date and time, without the offset.'))
    examples: {example. other}.
  page prerequisites: #(#refDate #refTime). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #refDurationUnits title: 'Build, split and print durations'
    source: '| d |
d := Duration seconds: 93784.
{90 minutes printString. 90 minutes displayString.
 (1 hour + 30 minutes) = 90 minutes.
 {d days. d hours. d minutes. d seconds}.
 3 hours // 20 minutes. (3 hours // 4) printString.
 (30 minutes - 2 hours) printString.
 (Duration fromString: ''1h30'') printString.
 Duration fromString: ''soon''}'
    check: [:value :session | value = #('90 minutes' '1 h 30' true #(1 2 3 4) 9 '45 minutes' '-90 minutes' '90 minutes' nil)].
  example browse: Duration selector: #dslString.
  page := ReferencePage on: Duration
    summary: 'Duration is a signed whole number of seconds, immutable and comparable. Number builds
them: 90 minutes, 2 hours, 1 day, 3 weeks (and seconds, the singular forms too). + and - combine
durations, * scales, // divides by a number (a Duration) or by a Duration (an integer). printString
(dslString) writes the largest unit that divides it exactly, 90 minutes, 1 hour, 93784 seconds,
which the agenda reads back; displayString is the short French form of the agenda, 1 h 30, 2 j.
days, hours, minutes and seconds split the absolute value; asMinutes and the like convert it.'
    messages: #(
      #(#class #seconds: 'The duration of that many seconds (an integer).')
      #(#class #minutes: 'The duration of that many minutes.')
      #(#class #fromString: 'The duration written 90, 1h30, 45 min, 2 days…; nil when not a duration.')
      #(#class #zero 'The empty duration.')
      #(#asSeconds 'The whole duration in seconds.')
      #(#asMinutes 'The whole duration in minutes, rounded down.')
      #(#days 'The number of whole days of the absolute value.')
      #(#hours 'The hours left after the days, 0 to 23.')
      #(#minutes 'The minutes left after the hours, 0 to 59.')
      #(#+ 'The sum with another Duration; with a Time or a DateTime, that moment shifted.')
      #(#- 'The difference of two durations.')
      #(#* 'The duration multiplied, truncated to whole seconds.')
      #(#// 'By a Duration, how many whole times it fits; by a number, a shorter Duration.')
      #(#negative 'True below zero.')
      #(#abs 'The duration without its sign.')
      #(#dslString 'The text written with the largest exact unit: 90 minutes, 1 hour.')
      #(#displayString 'The short agenda form: 1 h 30, 45 min, 2 j.'))
    examples: {example}.
  page prerequisites: #(#numbers #refTime). TutorialLibrary register: page
]

"--- regular expressions (84-regex.st)"
Eval [
  | example other page |
  example := TutorialExample id: #refRegexSearch title: 'Find and extract matches'
    source: '| text digits found |
text := ''x=1, y=22, z=333''.
digits := Regex on: ''\d+''.
found := digits search: text.
{found. text copyFrom: found first to: found last - 1.
 ((digits allMatches: text) collect: [:m | text copyFrom: m first to: m last - 1]) asArray.
 digits matches: ''none''.
 (Regex on: ''z=\d+'') fullMatches: ''z=333''}'
    check: [:value :session | value = #(#(3 4) '1' #('1' '22' '333') false true)].
  example browse: Regex selector: #search:from:.
  other := TutorialExample id: #refRegexSyntax title: 'What the pattern language accepts'
    source: '{(Regex on: ''colou?r'') fullMatches: ''color''.
 (Regex on: ''cat|dog'') matches: ''hotdog''.
 (Regex on: ''HELLO'' ignoreCase: true) matches: ''say hello''.
 (Regex on: ''(ab)'') matches: ''ab''.
 (Regex on: ''(ab)'') matches: ''x(ab)''.
 (Regex on: ''<.*>'') search: ''<a><b>''.
 [Regex on: ''*a''] on: RegexError do: [:e | e messageText]}'
    check: [:value :session | value = #(true true true false true #(1 7) 'nothing to repeat at 1 in *a')].
  other browse: Regex class selector: #on:ignoreCase:.
  page := ReferencePage on: Regex
    summary: 'Regex is a small backtracking regular-expression engine written in Smalltalk (its
pattern is read by the RegexGrammar grammar); grep in the shell and the text tools use it. It
understands `.` `*` `+` `?` `[abc]` `[^a-z]` `^` `$` `|` and the classes `\d` `\w` `\s` `\D` `\W` `\S`,
`\n`, `\t`, with a backslash to escape any other character. There are no groups, counts or lazy quantifiers: parentheses and
braces are ordinary characters, `*` and `+` are greedy. `^` and `$` anchor at the start and end
of the whole string, and `.` does not match a newline. Positions are byte indexes of the String, but every
element consumes a whole UTF-8 character. A malformed pattern signals RegexError at creation.'
    messages: #(
      #(#class #on: 'A Regex for the pattern; RegexError when it is malformed.')
      #(#class #on:ignoreCase: 'A Regex that ignores case when the argument is true.')
      #(#search: 'The first match as {start. end + 1}, or nil: copyFrom: start to: end extracts it.')
      #(#search:from: 'The first match starting at or after the byte index, or nil.')
      #(#matches: 'True when the pattern occurs somewhere in the string.')
      #(#fullMatches: 'True when the pattern covers the whole string.')
      #(#allMatches: 'An OrderedCollection of every non-overlapping match, as pairs like search: answers.')
      #(#source 'The pattern text.')
      #(#ignoreCase 'True when the regex ignores case.'))
    examples: {example. other}.
  page prerequisites: #(#collectionString #shell). TutorialLibrary register: page
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ArrayedCollection ByteArray Collection Date DateTime Dictionary Duration IdentityDictionary Interval OrderedCollection PList PMap PSet PVector ReferencePage Regex SequenceableCollection Set SortedCollection Time TutorialExample TutorialLibrary"
