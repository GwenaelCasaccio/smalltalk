"Reference pages of the Assistant: one page per class, topic Reference.

 The authored part, in English, says what the class is for, describes its main messages one
 sentence each and gives runnable examples (TutorialExample, checked by the tutorial tests like
 every other page). The rest comes from reflection when the page is shown: the superclass chain
 and the messages the class defines that the page does not describe. A page therefore never lists
 a message that no longer exists, and a new message shows up by itself.

 A class without an authored page still has one: ReferencePage class>>forClass: builds it from
 reflection only (the Browser's Shift-F1 opens it for the selected class)."
TutorialPage subclass: ReferencePage [
  | subject summary messages |
  "aClass: the class described; aString: what it is for (Markdown, linked like other pages);
   anArray: documented messages, each {selector. text} for the instance side or
   {#class. selector. text} for the class side, in reading order"
  ReferencePage class >> on: aClass summary: aString messages: anArray examples: aCollection [
    ^(self id: (self idFor: aClass) title: aClass name asString , ' (reference)' topic: 'Reference' text: ''
        examples: aCollection)
      setSubject: aClass summary: aString messages: anArray
  ]
  ReferencePage class >> idFor: aClass [ ^('ref' , aClass name asString) asSymbol ]
  "the registered page of aClass, or one built from reflection alone (not registered)"
  ReferencePage class >> forClass: aClass [
    | id |
    id := self idFor: aClass.
    ^TutorialLibrary pages detect: [:p | p id = id] ifNone: [
      self on: aClass summary: '' messages: #() examples: #()]
  ]
  "registered reference pages"
  ReferencePage class >> all [ ^TutorialLibrary pages select: [:p | p class == ReferencePage] ]
  setSubject: aClass summary: aString messages: anArray [
    subject := aClass. summary := aString. messages := anArray asArray
  ]
  subject [ ^subject ]
  summary [ ^summary ]
  messages [ ^messages ]
  isAuthored [ ^summary notEmpty ]
  "documented messages of one side: {selector. text}"
  messagesOnClassSide: aBoolean [
    ^(messages select: [:m | (m size = 3) = aBoolean]) collect: [:m | aBoolean ifTrue: [{m at: 2. m at: 3}] ifFalse: [m]]
  ]
  "documented selectors that the class (or its instances) does not understand: must stay empty
   (TutorialTest>>testReferenceMessagesExist)"
  missingMessages [
    ^messages reject: [:m |
      m size = 3
        ifTrue: [subject class canUnderstand: (m at: 2)]
        ifFalse: [subject canUnderstand: m first]]
  ]
  prose [
    | out |
    out := WriteStream on: String new.
    out nextPutAll: (self isAuthored ifTrue: [summary] ifFalse: ['No description has been written for this class yet: below are its superclasses and the messages it defines.']); nl.
    self writeChainOn: out.
    self writeDocumented: (self messagesOnClassSide: true) meta: true title: 'Class messages' on: out.
    self writeDocumented: (self messagesOnClassSide: false) meta: false title: 'Messages' on: out.
    self writeOthersMeta: true title: 'Other class messages' on: out.
    self writeOthersMeta: false title: 'Other messages' on: out.
    ^out contents
  ]
  writeChainOn: out [
    | chain c |
    chain := OrderedCollection new.
    c := subject superclass.
    [c notNil] whileTrue: [chain add: c. c := c superclass].
    chain isEmpty ifTrue: [^self].
    out nl; nextPutAll: '**Inherits from:** '.
    chain do: [:each | self writeClassLink: each on: out] separatedBy: [out nextPutAll: ' → '].
    out nl
  ]
  writeClassLink: aClass on: out [
    out nextPut: $[; nextPutAll: aClass name asString; nextPutAll: '](cls:'; nextPutAll: aClass name asString; nextPut: $)
  ]
  "an explicit link: the linker leaves [text](target) as it is"
  writeSelector: sel meta: meta on: out [
    out nextPutAll: '[`'; nextPutAll: sel asString; nextPutAll: '`]('; nextPutAll: (meta ifTrue: ['meta:'] ifFalse: ['cls:']);
      nextPutAll: subject name asString; nextPutAll: '>>'; nextPutAll: sel asString; nextPut: $)
  ]
  writeDocumented: list meta: meta title: aString on: out [
    list isEmpty ifTrue: [^self].
    out nl; nextPutAll: '## '; nextPutAll: aString; nl.
    list do: [:m |
      out nextPutAll: '- '.
      self writeSelector: m first meta: meta on: out.
      out nextPutAll: ' — '; nextPutAll: (m at: 2); nl]
  ]
  "selectors the class itself defines (not inherited), not documented, without private ones
   (prefix prim or basic is kept: they are part of the protocol)"
  undocumentedSelectorsMeta: meta [
    | side known |
    side := meta ifTrue: [subject class] ifFalse: [subject].
    known := (self messagesOnClassSide: meta) collect: [:m | m first asString].
    ^(side selectors asArray collect: [:s | s asString])
      reject: [:s | (known includes: s) or: [s first = $_]]
  ]
  writeOthersMeta: meta title: aString on: out [
    | sels |
    sels := (self undocumentedSelectorsMeta: meta) asSortedCollection: [:a :b | a <= b].
    sels isEmpty ifTrue: [^self].
    out nl; nextPutAll: '## '; nextPutAll: aString; nl.
    sels do: [:s | self writeSelector: s meta: meta on: out] separatedBy: [out nextPutAll: ' · '].
    out nl
  ]
]

Eval [
  | example other page |
  example := TutorialExample id: #refObjectEquality title: 'Equality and identity'
    source: '| a b |
a := ''abc'' copy.
b := ''abc'' copy.
{a = b. a == b. a == a. a hash = b hash}'
    check: [:value :session | value = #(true false true true)].
  example browse: Object selector: #=.
  other := TutorialExample id: #refObjectPrinting title: 'Printing and asking about an object'
    source: '| p |
p := 3 / 4.
{p printString. p class name. (p isKindOf: Number). (p respondsTo: #numerator). p isNil}'
    check: [:value :session | value = #('(3/4)' #Fraction true true false)].
  other browse: Object selector: #printString.
  page := ReferencePage on: Object
    summary: 'Object is the root of almost every class: every object understands its messages.
They compare objects (= for equal values, == for the same object), describe them (printString for
a programmer, displayString for a user), ask about their class (class, isKindOf:, respondsTo:) and
report errors (error:, doesNotUnderstand:). A class that redefines = must also redefine hash, so
that equal objects have equal hashes in a Set or a Dictionary.'
    messages: #(
      #(#= 'True when the receiver and the argument are equal; by default, the same object.')
      #(#== 'True when the argument is the very same object; never redefined.')
      #(#hash 'An integer, equal for equal objects; redefine it together with =.')
      #(#printString 'Text describing the object for a programmer; redefine printOn: to change it.')
      #(#printOn: 'Writes the description on a stream: the method to redefine.')
      #(#displayString 'Text for a user: a string without its quotes, for example.')
      #(#class 'The class of the receiver.')
      #(#isKindOf: 'True when the receiver is an instance of the class or one of its subclasses.')
      #(#respondsTo: 'True when the receiver understands the selector.')
      #(#isNil 'True only for nil; ifNil: and ifNotNil: build on it.')
      #(#copy 'A copy of the receiver; shallowCopy then postCopy, which a class redefines to copy its parts.')
      #(#yourself 'The receiver: ends a cascade with the object itself.')
      #(#error: 'Signals an Error with the text.')
      #(#perform: 'Sends the message named by the symbol.'))
    examples: {example. other}.
  page prerequisites: #(#objects). TutorialLibrary register: page
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Object OrderedCollection String TutorialExample TutorialLibrary TutorialPage WriteStream"
