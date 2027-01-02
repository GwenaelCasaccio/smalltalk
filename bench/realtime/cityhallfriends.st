"City Hall, step 14: the run of tests/stl/99-cityhall-friends.st to its end, in real time: three
 participants of a replicated session (Croquet, local sockets, a VM per replica)
 play a whole six-year term as one council, among friends. Every replica plays every week: the marks
 of the weeks are the same on the three hosts, and each seat reads its own pages.
   ./target/release/st bench/realtime/cityhallfriends.st
 Prints the last week, whether every weekly mark is the same on the three hosts, and the time."
Eval [
  | waitFor r links settings weeks n t0 same a k |
  Processor timeSlice: 0.
  waitFor := [:blk | | i | i := 0. [blk value or: [i >= 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. i := i + 1]. blk value].
  VmWorld makeTemplate.
  r := Reflector new.
  r listenOn: 47720.
  settings := #(#council #dyingVillage 8 3 0 #fr).
  links := OrderedCollection new.
  #('Ana' 'Bob' 'Chloé') do: [:name | | l |
    l := CityFriendsLink join: 'mairie' at: 'localhost:47720' name: name settings: settings onChange: nil.
    links add: l.
    (waitFor value: [l number notNil]) printNl].
  (links collect: [:l | l number]) asArray printNl.
  (waitFor value: [links allSatisfy: [:l | l view notNil and: [l view state == #running]]]) printNl.
  a := links first.
  "the group leads its members, the mayor answers an amendment"
  (links at: 3) command: #line args: #(#taxes #no).
  (links at: 2) command: #propose args: #(#spending #maintenance 62000).
  (waitFor value: [a view lines anySatisfy: [:l | l action = #(#answer 1)]]) printNl.
  a command: #answer args: #(1 #yes).
  a command: #submitBudget.
  (links at: 3) look: #group.
  (waitFor value: [(links at: 3) view screen == #group]) printNl.
  (waitFor value: [a lastResult == #ok]) printNl.
  "the term: whoever has nothing validated validates a quarter; a new dossier stops the mayor"
  n := 0. t0 := Delay millisecondClock.
  [n < 2000 and: [a view state == #running]] whileTrue: [
    links do: [:l | | me |
      me := l view players at: l number.
      (me at: 5) ifFalse: [l command: #validate args: #(13)]].
    k := a weeks size.
    waitFor value: [a weeks size > k or: [a view state ~~ #running]].
    (Delay forMilliseconds: 50) wait.
    n := n + 1].
  (waitFor value: [links allSatisfy: [:l | l view state == #over]]) printNl.
  weeks := links collect: [:l | l weeks asArray].
  {weeks first size. weeks first last first} printNl.
  same := (1 to: weeks first size) allSatisfy: [:i | ((weeks at: 1) at: i) = ((weeks at: 2) at: i) and: [((weeks at: 1) at: i) = ((weeks at: 3) at: i)]].
  same printNl.
  ((weeks first collect: [:w | w at: 2]) asSet size) printNl.
  "once it is over, everyone reads what really happened"
  ((links at: 2) view screens includes: #replay) printNl.
  (links collect: [:l | l lastError]) asArray printNl.
  Transcript showCr: 'seconds ' , (Delay millisecondClock - t0 // 1000) printString.
  links do: [:l | l close].
  r close.
  VmWorld template kill.
  'fin' displayNl
]
