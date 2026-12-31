"Are We Fast Yet benchmark, ported from its SOM version, itself based on the minimal-json Java
 library (Copyright (c) 2013, 2014 EclipseSource, MIT licence). MIT licences: see
 bench/awfy/LICENSE. The input document is AWFY's RapBenchmarkMinified (25 820 characters).

 SOM characters are one-character strings; here they are Characters. As in SOM, a parse error
 answers the exception description from #parse, \u escapes are not supported and the table of
 names hashes a string by its length."

Object subclass: AwfyJsonValue [
  isObject [ ^false ]
  isArray [ ^false ]
  isNumber [ ^false ]
  isString [ ^false ]
  isBoolean [ ^false ]
  isTrue [ ^false ]
  isFalse [ ^false ]
  isNull [ ^false ]
  asObject [ ^self error: 'Unsupported operation, not an object' ]
  asArray [ ^self error: 'Unsupported operation, not an array' ]
]

AwfyJsonValue subclass: AwfyJsonArray [
  | values |
  AwfyJsonArray class >> new [ ^super new init ]
  init [ values := AwfyVector new ]
  add: value [ value isNil ifTrue: [self error: 'value is null']. values append: value ]
  size [ ^values size ]
  at: index [ ^values at: index ]
  isArray [ ^true ]
  asArray [ ^self ]
]

AwfyJsonValue subclass: AwfyJsonLiteral [
  | value isNull isTrue isFalse |
  Null := nil.
  True := nil.
  False := nil.
  AwfyJsonLiteral class >> sharedVariables [ ^#(#Null #True #False) ]
  AwfyJsonLiteral class >> NULL [ Null isNil ifTrue: [Null := self new initializeWith: 'null']. ^Null ]
  AwfyJsonLiteral class >> TRUE [ True isNil ifTrue: [True := self new initializeWith: 'true']. ^True ]
  AwfyJsonLiteral class >> FALSE [ False isNil ifTrue: [False := self new initializeWith: 'false']. ^False ]
  initializeWith: val [
    value := val.
    isNull := 'null' = val.
    isTrue := 'true' = val.
    isFalse := 'false' = val ]
  asString [ ^value ]
  isNull [ ^isNull ]
  isTrue [ ^isTrue ]
  isFalse [ ^isFalse ]
  isBoolean [ ^isTrue or: [isFalse] ]
]

AwfyJsonValue subclass: AwfyJsonNumber [
  | string |
  AwfyJsonNumber class >> new: aString [
    aString isNil ifTrue: [self error: 'string is null'].
    ^self new initializeWith: aString ]
  initializeWith: str [ string := str ]
  asString [ ^string ]
  isNumber [ ^true ]
]

AwfyJsonValue subclass: AwfyJsonString [
  | string |
  AwfyJsonString class >> new: str [ ^self new initializeWith: str ]
  initializeWith: str [ string := str ]
  isString [ ^true ]
]

Object subclass: AwfyHashIndexTable [
  | hashTable |
  AwfyHashIndexTable class >> new [ ^super new initialize ]
  initialize [ hashTable := Array new: 32 withAll: 0 ]
  at: name put: index [ | slot |
    slot := self hashSlotFor: name.
    index < 255
      ifTrue: [hashTable at: slot put: index + 1]
      ifFalse: [hashTable at: slot put: 0] ]
  at: name [ | slot |
    slot := self hashSlotFor: name.
    "subtract 1, 0 stands for empty"
    ^((hashTable at: slot) bitAnd: 255) - 1 ]
  stringHash: s [
    "this is not a proper hash, but sufficient for the benchmark, and very portable (SOM)"
    ^s size * 1402589 ]
  hashSlotFor: element [ ^((self stringHash: element) bitAnd: hashTable size - 1) + 1 ]
]

AwfyJsonValue subclass: AwfyJsonObject [
  | names values table |
  AwfyJsonObject class >> new [ ^super new initialize ]
  initialize [ names := AwfyVector new. values := AwfyVector new. table := AwfyHashIndexTable new ]
  add: name with: aJsonValue [
    name isNil ifTrue: [self error: 'name is null'].
    aJsonValue isNil ifTrue: [self error: 'aJsonValue is null'].
    table at: name put: names size + 1.
    names append: name.
    values append: aJsonValue ]
  at: name [ | idx |
    name isNil ifTrue: [self error: 'name is null'].
    idx := self indexOf: name.
    idx = 0 ifTrue: [^nil] ifFalse: [^values at: idx] ]
  size [ ^names size ]
  isEmpty [ ^names isEmpty ]
  isObject [ ^true ]
  asObject [ ^self ]
  indexOf: name [ | idx |
    idx := table at: name.
    (idx ~= 0 and: [name = (names at: idx)]) ifTrue: [^idx].
    ^self error: 'not implement' ]
]

Object subclass: AwfyJsonParser [
  | input index line column current captureBuffer captureStart exceptionBlock |
  AwfyJsonParser class >> with: aJsonString [ ^self new initializeWith: aJsonString ]
  initializeWith: string [
    input := string.
    index := 0.
    line := 1.
    column := 0.
    current := nil.
    captureBuffer := ''.
    captureStart := -1 ]
  parse [ | result |
    exceptionBlock := [:ex | ^ex].
    self read.
    self skipWhiteSpace.
    result := self readValue.
    self skipWhiteSpace.
    self isEndOfText ifFalse: [self error: 'Unexpected character'].
    ^result ]
  readValue [
    current = $n ifTrue: [^self readNull].
    current = $t ifTrue: [^self readTrue].
    current = $f ifTrue: [^self readFalse].
    current = $" ifTrue: [^self readString].
    current = $[ ifTrue: [^self readArray].
    current = ${ ifTrue: [^self readObject].
    current = $- ifTrue: [^self readNumber].
    current = $0 ifTrue: [^self readNumber].
    current = $1 ifTrue: [^self readNumber].
    current = $2 ifTrue: [^self readNumber].
    current = $3 ifTrue: [^self readNumber].
    current = $4 ifTrue: [^self readNumber].
    current = $5 ifTrue: [^self readNumber].
    current = $6 ifTrue: [^self readNumber].
    current = $7 ifTrue: [^self readNumber].
    current = $8 ifTrue: [^self readNumber].
    current = $9 ifTrue: [^self readNumber].
    self expected: 'value' ]
  readArrayElement: array [
    self skipWhiteSpace.
    array add: self readValue.
    self skipWhiteSpace ]
  readArray [ | array |
    self read.
    array := AwfyJsonArray new.
    self skipWhiteSpace.
    (self readChar: $]) ifTrue: [^array].
    self readArrayElement: array.
    [self readChar: $,] whileTrue: [self readArrayElement: array].
    (self readChar: $]) ifFalse: [self expected: '"," or "]"'].
    ^array ]
  readObjectKeyValuePair: object [ | name |
    self skipWhiteSpace.
    name := self readName.
    self skipWhiteSpace.
    (self readChar: $:) ifFalse: [self expected: ':'].
    self skipWhiteSpace.
    object add: name with: self readValue.
    self skipWhiteSpace ]
  readObject [ | object |
    self read.
    object := AwfyJsonObject new.
    self skipWhiteSpace.
    (self readChar: $}) ifTrue: [^object].
    self readObjectKeyValuePair: object.
    [self readChar: $,] whileTrue: [self readObjectKeyValuePair: object].
    (self readChar: $}) ifFalse: [self expected: '"," or "}"'].
    ^object ]
  readName [
    current = $" ifFalse: [self expected: 'name'].
    ^self readStringInternal ]
  readNull [
    self read.
    self readRequiredChar: $u.
    self readRequiredChar: $l.
    self readRequiredChar: $l.
    ^AwfyJsonLiteral NULL ]
  readTrue [
    self read.
    self readRequiredChar: $r.
    self readRequiredChar: $u.
    self readRequiredChar: $e.
    ^AwfyJsonLiteral TRUE ]
  readFalse [
    self read.
    self readRequiredChar: $a.
    self readRequiredChar: $l.
    self readRequiredChar: $s.
    self readRequiredChar: $e.
    ^AwfyJsonLiteral FALSE ]
  readRequiredChar: ch [ (self readChar: ch) ifFalse: [self expected: 'character: ', (String with: ch)] ]
  readString [ ^AwfyJsonString new: self readStringInternal ]
  readStringInternal [ | string |
    self read.
    self startCapture.
    [current = $"] whileFalse: [
      current = $\
        ifTrue: [self pauseCapture. self readEscape. self startCapture]
        ifFalse: [self read]].
    string := self endCapture.
    self read.
    ^string ]
  readEscapeChar [
    current = $" ifTrue: [^'"'].
    current = $/ ifTrue: [^'/'].
    current = $\ ifTrue: [^'\'].
    current = $b ifTrue: [^String with: (Character value: 8)].
    current = $f ifTrue: [^String with: (Character value: 12)].
    current = $n ifTrue: [^String with: (Character value: 10)].
    current = $r ifTrue: [^String with: (Character value: 13)].
    current = $t ifTrue: [^String with: (Character value: 9)].
    self expected: 'valid escape sequence. note, some are not supported' ]
  readEscape [
    self read.
    captureBuffer := captureBuffer, self readEscapeChar.
    self read ]
  readNumber [ | firstDigit |
    self startCapture.
    self readChar: $-.
    firstDigit := current.
    self readDigit ifFalse: [self expected: 'digit'].
    firstDigit ~= $0 ifTrue: [[self readDigit] whileTrue].
    self readFraction.
    self readExponent.
    ^AwfyJsonNumber new: self endCapture ]
  readFraction [
    (self readChar: $.) ifFalse: [^false].
    self readDigit ifFalse: [self expected: 'digit'].
    [self readDigit] whileTrue.
    ^true ]
  readExponent [
    ((self readChar: $e) not and: [(self readChar: $E) not]) ifTrue: [^false].
    (self readChar: $+) ifFalse: [self readChar: $-].
    self readDigit ifFalse: [self expected: 'digit'].
    [self readDigit] whileTrue.
    ^true ]
  readChar: ch [
    current = ch ifFalse: [^false].
    self read.
    ^true ]
  readDigit [
    self isDigit ifFalse: [^false].
    self read.
    ^true ]
  skipWhiteSpace [ [self isWhiteSpace] whileTrue: [self read] ]
  read [
    current = (Character value: 10) ifTrue: [line := line + 1. column := 0].
    index := index + 1.
    column := column + 1.
    input isNil ifTrue: [self error: 'input nil'].
    index <= input size
      ifTrue: [current := input at: index]
      ifFalse: [current := nil] ]
  startCapture [ captureStart := index ]
  pauseCapture [
    captureBuffer := captureBuffer, (input copyFrom: captureStart to: index - 1).
    captureStart := -1 ]
  endCapture [ | captured |
    '' = captureBuffer
      ifTrue: [captured := input copyFrom: captureStart to: index - 1]
      ifFalse: [self pauseCapture. captured := captureBuffer. captureBuffer := ''].
    captureStart := -1.
    ^captured ]
  expected: expected [
    self isEndOfText ifTrue: [self error: 'Unexpected end of input, expected ', expected].
    self error: 'Expected ', expected ]
  error: message [
    "SOM answers a ParseException from #parse; here its description."
    exceptionBlock value: 'parse error: ', message, ' at ', line printString, ':', column printString ]
  isWhiteSpace [
    current = $  ifTrue: [^true].
    current = (Character value: 9) ifTrue: [^true].
    current = (Character value: 10) ifTrue: [^true].
    current = (Character value: 13) ifTrue: [^true].
    ^false ]
  isDigit [
    current = $0 ifTrue: [^true].
    current = $1 ifTrue: [^true].
    current = $2 ifTrue: [^true].
    current = $3 ifTrue: [^true].
    current = $4 ifTrue: [^true].
    current = $5 ifTrue: [^true].
    current = $6 ifTrue: [^true].
    current = $7 ifTrue: [^true].
    current = $8 ifTrue: [^true].
    current = $9 ifTrue: [^true].
    ^false ]
  isEndOfText [ ^current isNil ]
]

AwfyBenchmark subclass: AwfyJson [
  RapBenchmarkMinified := nil.
  AwfyJson class >> sharedVariables [ ^#(#RapBenchmarkMinified) ]
  benchmark [ ^(AwfyJsonParser with: AwfyJson rapBenchmarkMinified) parse ]
  verifyResult: result [
    (result isKindOf: AwfyJsonValue) ifFalse: [Transcript showCr: result printString. ^false].
    result isObject ifFalse: [^false].
    (result asObject at: 'head') isObject ifFalse: [^false].
    (result asObject at: 'operations') isArray ifFalse: [^false].
    ^(result asObject at: 'operations') asArray size = 156 ]
  AwfyJson class >> rapBenchmarkMinified [ | ws |
    RapBenchmarkMinified isNil ifTrue: [
      ws := WriteStream on: String new.
      #(
        '{"head":{"requestCounter":4},"operations":[["destroy","w54"],["set","w2",{"activeControl":"w99"}'
        '],["set","w21",{"customVariant":"variant_navigation"}],["set","w28",{"customVariant":"variant_se'
        'lected"}],["set","w53",{"children":["w95"]}],["create","w95","rwt.widgets.Composite",{"parent":"'
        'w53","style":["NONE"],"bounds":[0,0,1008,586],"children":["w96","w97"],"tabIndex":-1,"clientArea'
        '":[0,0,1008,586]}],["create","w96","rwt.widgets.Label",{"parent":"w95","style":["NONE"],"bounds"'
        ':[10,30,112,26],"tabIndex":-1,"customVariant":"variant_pageHeadline","text":"TableViewer"}],["cr'
        'eate","w97","rwt.widgets.Composite",{"parent":"w95","style":["NONE"],"bounds":[0,61,1008,525],"c'
        'hildren":["w98","w99","w226","w228"],"tabIndex":-1,"clientArea":[0,0,1008,525]}],["create","w98"'
        ',"rwt.widgets.Text",{"parent":"w97","style":["LEFT","SINGLE","BORDER"],"bounds":[10,10,988,32],"'
        'tabIndex":22,"activeKeys":["#13","#27","#40"]}],["listen","w98",{"KeyDown":true,"Modify":true}],'
        '["create","w99","rwt.widgets.Grid",{"parent":"w97","style":["SINGLE","BORDER"],"appearance":"tab'
        'le","indentionWidth":0,"treeColumn":-1,"markupEnabled":false}],["create","w100","rwt.widgets.Scr'
        'ollBar",{"parent":"w99","style":["HORIZONTAL"]}],["create","w101","rwt.widgets.ScrollBar",{"pare'
        'nt":"w99","style":["VERTICAL"]}],["set","w99",{"bounds":[10,52,988,402],"children":[],"tabIndex"'
        ':23,"activeKeys":["CTRL+#70","CTRL+#78","CTRL+#82","CTRL+#89","CTRL+#83","CTRL+#71","CTRL+#69"],'
        '"cancelKeys":["CTRL+#70","CTRL+#78","CTRL+#82","CTRL+#89","CTRL+#83","CTRL+#71","CTRL+#69"]}],["'
        'listen","w99",{"MouseDown":true,"MouseUp":true,"MouseDoubleClick":true,"KeyDown":true}],["set","'
        'w99",{"itemCount":118,"itemHeight":28,"itemMetrics":[[0,0,50,3,0,3,44],[1,50,50,53,0,53,44],[2,1'
        '00,140,103,0,103,134],[3,240,180,243,0,243,174],[4,420,50,423,0,423,44],[5,470,50,473,0,473,44]]'
        ',"columnCount":6,"headerHeight":35,"headerVisible":true,"linesVisible":true,"focusItem":"w108","'
        'selection":["w108"]}],["listen","w99",{"Selection":true,"DefaultSelection":true}],["set","w99",{'
        '"enableCellToolTip":true}],["listen","w100",{"Selection":true}],["set","w101",{"visibility":true'
        '}],["listen","w101",{"Selection":true}],["create","w102","rwt.widgets.GridColumn",{"parent":"w99'
        '","text":"Nr.","width":50,"moveable":true}],["listen","w102",{"Selection":true}],["create","w103'
        '","rwt.widgets.GridColumn",{"parent":"w99","text":"Sym.","index":1,"left":50,"width":50,"moveabl'
        'e":true}],["listen","w103",{"Selection":true}],["create","w104","rwt.widgets.GridColumn",{"paren'
        't":"w99","text":"Name","index":2,"left":100,"width":140,"moveable":true}],["listen","w104",{"Sel'
        'ection":true}],["create","w105","rwt.widgets.GridColumn",{"parent":"w99","text":"Series","index"'
        ':3,"left":240,"width":180,"moveable":true}],["listen","w105",{"Selection":true}],["create","w106'
        '","rwt.widgets.GridColumn",{"parent":"w99","text":"Group","index":4,"left":420,"width":50,"movea'
        'ble":true}],["listen","w106",{"Selection":true}],["create","w107","rwt.widgets.GridColumn",{"par'
        'ent":"w99","text":"Period","index":5,"left":470,"width":50,"moveable":true}],["listen","w107",{"'
        'Selection":true}],["create","w108","rwt.widgets.GridItem",{"parent":"w99","index":0,"texts":["1"'
        ',"H","Hydrogen","Nonmetal","1","1"],"cellBackgrounds":[null,null,null,[138,226,52,255],null,null'
        ']}],["create","w109","rwt.widgets.GridItem",{"parent":"w99","index":1,"texts":["2","He","Helium"'
        ',"Noble gas","18","1"],"cellBackgrounds":[null,null,null,[114,159,207,255],null,null]}],["create'
        '","w110","rwt.widgets.GridItem",{"parent":"w99","index":2,"texts":["3","Li","Lithium","Alkali me'
        'tal","1","2"],"cellBackgrounds":[null,null,null,[239,41,41,255],null,null]}],["create","w111","r'
        'wt.widgets.GridItem",{"parent":"w99","index":3,"texts":["4","Be","Beryllium","Alkaline earth met'
        'al","2","2"],"cellBackgrounds":[null,null,null,[233,185,110,255],null,null]}],["create","w112","'
        'rwt.widgets.GridItem",{"parent":"w99","index":4,"texts":["5","B","Boron","Metalloid","13","2"],"'
        'cellBackgrounds":[null,null,null,[156,159,153,255],null,null]}],["create","w113","rwt.widgets.Gr'
        'idItem",{"parent":"w99","index":5,"texts":["6","C","Carbon","Nonmetal","14","2"],"cellBackground'
        's":[null,null,null,[138,226,52,255],null,null]}],["create","w114","rwt.widgets.GridItem",{"paren'
        't":"w99","index":6,"texts":["7","N","Nitrogen","Nonmetal","15","2"],"cellBackgrounds":[null,null'
        ',null,[138,226,52,255],null,null]}],["create","w115","rwt.widgets.GridItem",{"parent":"w99","ind'
        'ex":7,"texts":["8","O","Oxygen","Nonmetal","16","2"],"cellBackgrounds":[null,null,null,[138,226,'
        '52,255],null,null]}],["create","w116","rwt.widgets.GridItem",{"parent":"w99","index":8,"texts":['
        '"9","F","Fluorine","Halogen","17","2"],"cellBackgrounds":[null,null,null,[252,233,79,255],null,n'
        'ull]}],["create","w117","rwt.widgets.GridItem",{"parent":"w99","index":9,"texts":["10","Ne","Neo'
        'n","Noble gas","18","2"],"cellBackgrounds":[null,null,null,[114,159,207,255],null,null]}],["crea'
        'te","w118","rwt.widgets.GridItem",{"parent":"w99","index":10,"texts":["11","Na","Sodium","Alkali'
        ' metal","1","3"],"cellBackgrounds":[null,null,null,[239,41,41,255],null,null]}],["create","w119"'
        ',"rwt.widgets.GridItem",{"parent":"w99","index":11,"texts":["12","Mg","Magnesium","Alkaline eart'
        'h metal","2","3"],"cellBackgrounds":[null,null,null,[233,185,110,255],null,null]}],["create","w1'
        '20","rwt.widgets.GridItem",{"parent":"w99","index":12,"texts":["13","Al","Aluminium","Poor metal'
        '","13","3"],"cellBackgrounds":[null,null,null,[238,238,236,255],null,null]}],["create","w121","r'
        'wt.widgets.GridItem",{"parent":"w99","index":13,"texts":["14","Si","Silicon","Metalloid","14","3'
        '"],"cellBackgrounds":[null,null,null,[156,159,153,255],null,null]}],["create","w122","rwt.widget'
        's.GridItem",{"parent":"w99","index":14,"texts":["15","P","Phosphorus","Nonmetal","15","3"],"cell'
        'Backgrounds":[null,null,null,[138,226,52,255],null,null]}],["create","w123","rwt.widgets.GridIte'
        'm",{"parent":"w99","index":15,"texts":["16","S","Sulfur","Nonmetal","16","3"],"cellBackgrounds":'
        '[null,null,null,[138,226,52,255],null,null]}],["create","w124","rwt.widgets.GridItem",{"parent":'
        '"w99","index":16,"texts":["17","Cl","Chlorine","Halogen","17","3"],"cellBackgrounds":[null,null,'
        'null,[252,233,79,255],null,null]}],["create","w125","rwt.widgets.GridItem",{"parent":"w99","inde'
        'x":17,"texts":["18","Ar","Argon","Noble gas","18","3"],"cellBackgrounds":[null,null,null,[114,15'
        '9,207,255],null,null]}],["create","w126","rwt.widgets.GridItem",{"parent":"w99","index":18,"text'
        's":["19","K","Potassium","Alkali metal","1","4"],"cellBackgrounds":[null,null,null,[239,41,41,25'
        '5],null,null]}],["create","w127","rwt.widgets.GridItem",{"parent":"w99","index":19,"texts":["20"'
        ',"Ca","Calcium","Alkaline earth metal","2","4"],"cellBackgrounds":[null,null,null,[233,185,110,2'
        '55],null,null]}],["create","w128","rwt.widgets.GridItem",{"parent":"w99","index":20,"texts":["21'
        '","Sc","Scandium","Transition metal","3","4"],"cellBackgrounds":[null,null,null,[252,175,62,255]'
        ',null,null]}],["create","w129","rwt.widgets.GridItem",{"parent":"w99","index":21,"texts":["22","'
        'Ti","Titanium","Transition metal","4","4"],"cellBackgrounds":[null,null,null,[252,175,62,255],nu'
        'll,null]}],["create","w130","rwt.widgets.GridItem",{"parent":"w99","index":22,"texts":["23","V",'
        '"Vanadium","Transition metal","5","4"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,n'
        'ull]}],["create","w131","rwt.widgets.GridItem",{"parent":"w99","index":23,"texts":["24","Cr","Ch'
        'romium","Transition metal","6","4"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null'
        ']}],["create","w132","rwt.widgets.GridItem",{"parent":"w99","index":24,"texts":["25","Mn","Manga'
        'nese","Transition metal","7","4"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}'
        '],["create","w133","rwt.widgets.GridItem",{"parent":"w99","index":25,"texts":["26","Fe","Iron","'
        'Transition metal","8","4"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["cre'
        'ate","w134","rwt.widgets.GridItem",{"parent":"w99","index":26,"texts":["27","Co","Cobalt","Trans'
        'ition metal","9","4"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create",'
        '"w135","rwt.widgets.GridItem",{"parent":"w99","index":27,"texts":["28","Ni","Nickel","Transition'
        ' metal","10","4"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w13'
        '6","rwt.widgets.GridItem",{"parent":"w99","index":28,"texts":["29","Cu","Copper","Transition met'
        'al","11","4"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w137","'
        'rwt.widgets.GridItem",{"parent":"w99","index":29,"texts":["30","Zn","Zinc","Transition metal","1'
        '2","4"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w138","rwt.wi'
        'dgets.GridItem",{"parent":"w99","index":30,"texts":["31","Ga","Gallium","Poor metal","13","4"],"'
        'cellBackgrounds":[null,null,null,[238,238,236,255],null,null]}],["create","w139","rwt.widgets.Gr'
        'idItem",{"parent":"w99","index":31,"texts":["32","Ge","Germanium","Metalloid","14","4"],"cellBac'
        'kgrounds":[null,null,null,[156,159,153,255],null,null]}],["create","w140","rwt.widgets.GridItem"'
        ',{"parent":"w99","index":32,"texts":["33","As","Arsenic","Metalloid","15","4"],"cellBackgrounds"'
        ':[null,null,null,[156,159,153,255],null,null]}],["create","w141","rwt.widgets.GridItem",{"parent'
        '":"w99","index":33,"texts":["34","Se","Selenium","Nonmetal","16","4"],"cellBackgrounds":[null,nu'
        'll,null,[138,226,52,255],null,null]}],["create","w142","rwt.widgets.GridItem",{"parent":"w99","i'
        'ndex":34,"texts":["35","Br","Bromine","Halogen","17","4"],"cellBackgrounds":[null,null,null,[252'
        ',233,79,255],null,null]}],["create","w143","rwt.widgets.GridItem",{"parent":"w99","index":35,"te'
        'xts":["36","Kr","Krypton","Noble gas","18","4"],"cellBackgrounds":[null,null,null,[114,159,207,2'
        '55],null,null]}],["create","w144","rwt.widgets.GridItem",{"parent":"w99","index":36,"texts":["37'
        '","Rb","Rubidium","Alkali metal","1","5"],"cellBackgrounds":[null,null,null,[239,41,41,255],null'
        ',null]}],["create","w145","rwt.widgets.GridItem",{"parent":"w99","index":37,"texts":["38","Sr","'
        'Strontium","Alkaline earth metal","2","5"],"cellBackgrounds":[null,null,null,[233,185,110,255],n'
        'ull,null]}],["create","w146","rwt.widgets.GridItem",{"parent":"w99","index":38,"texts":["39","Y"'
        ',"Yttrium","Transition metal","3","5"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,n'
        'ull]}],["create","w147","rwt.widgets.GridItem",{"parent":"w99","index":39,"texts":["40","Zr","Zi'
        'rconium","Transition metal","4","5"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,nul'
        'l]}],["create","w148","rwt.widgets.GridItem",{"parent":"w99","index":40,"texts":["41","Nb","Niob'
        'ium","Transition metal","5","5"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}]'
        ',["create","w149","rwt.widgets.GridItem",{"parent":"w99","index":41,"texts":["42","Mo","Molybden'
        'um","Transition metal","6","5"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],'
        '["create","w150","rwt.widgets.GridItem",{"parent":"w99","index":42,"texts":["43","Tc","Technetiu'
        'm","Transition metal","7","5"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],['
        '"create","w151","rwt.widgets.GridItem",{"parent":"w99","index":43,"texts":["44","Ru","Ruthenium"'
        ',"Transition metal","8","5"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["c'
        'reate","w152","rwt.widgets.GridItem",{"parent":"w99","index":44,"texts":["45","Rh","Rhodium","Tr'
        'ansition metal","9","5"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["creat'
        'e","w153","rwt.widgets.GridItem",{"parent":"w99","index":45,"texts":["46","Pd","Palladium","Tran'
        'sition metal","10","5"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create'
        '","w154","rwt.widgets.GridItem",{"parent":"w99","index":46,"texts":["47","Ag","Silver","Transiti'
        'on metal","11","5"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w'
        '155","rwt.widgets.GridItem",{"parent":"w99","index":47,"texts":["48","Cd","Cadmium","Transition '
        'metal","12","5"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w156'
        '","rwt.widgets.GridItem",{"parent":"w99","index":48,"texts":["49","In","Indium","Poor metal","13'
        '","5"],"cellBackgrounds":[null,null,null,[238,238,236,255],null,null]}],["create","w157","rwt.wi'
        'dgets.GridItem",{"parent":"w99","index":49,"texts":["50","Sn","Tin","Poor metal","14","5"],"cell'
        'Backgrounds":[null,null,null,[238,238,236,255],null,null]}],["create","w158","rwt.widgets.GridIt'
        'em",{"parent":"w99","index":50,"texts":["51","Sb","Antimony","Metalloid","15","5"],"cellBackgrou'
        'nds":[null,null,null,[156,159,153,255],null,null]}],["create","w159","rwt.widgets.GridItem",{"pa'
        'rent":"w99","index":51,"texts":["52","Te","Tellurium","Metalloid","16","5"],"cellBackgrounds":[n'
        'ull,null,null,[156,159,153,255],null,null]}],["create","w160","rwt.widgets.GridItem",{"parent":"'
        'w99","index":52,"texts":["53","I","Iodine","Halogen","17","5"],"cellBackgrounds":[null,null,null'
        ',[252,233,79,255],null,null]}],["create","w161","rwt.widgets.GridItem",{"parent":"w99","index":5'
        '3,"texts":["54","Xe","Xenon","Noble gas","18","5"],"cellBackgrounds":[null,null,null,[114,159,20'
        '7,255],null,null]}],["create","w162","rwt.widgets.GridItem",{"parent":"w99","index":54,"texts":['
        '"55","Cs","Caesium","Alkali metal","1","6"],"cellBackgrounds":[null,null,null,[239,41,41,255],nu'
        'll,null]}],["create","w163","rwt.widgets.GridItem",{"parent":"w99","index":55,"texts":["56","Ba"'
        ',"Barium","Alkaline earth metal","2","6"],"cellBackgrounds":[null,null,null,[233,185,110,255],nu'
        'll,null]}],["create","w164","rwt.widgets.GridItem",{"parent":"w99","index":56,"texts":["57","La"'
        ',"Lanthanum","Lanthanide","3","6"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,null'
        ']}],["create","w165","rwt.widgets.GridItem",{"parent":"w99","index":57,"texts":["58","Ce","Ceriu'
        'm","Lanthanide","3","6"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],["crea'
        'te","w166","rwt.widgets.GridItem",{"parent":"w99","index":58,"texts":["59","Pr","Praseodymium","'
        'Lanthanide","3","6"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],["create",'
        '"w167","rwt.widgets.GridItem",{"parent":"w99","index":59,"texts":["60","Nd","Neodymium","Lanthan'
        'ide","3","6"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],["create","w168",'
        '"rwt.widgets.GridItem",{"parent":"w99","index":60,"texts":["61","Pm","Promethium","Lanthanide","'
        '3","6"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],["create","w169","rwt.w'
        'idgets.GridItem",{"parent":"w99","index":61,"texts":["62","Sm","Samarium","Lanthanide","3","6"],'
        '"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],["create","w170","rwt.widgets.G'
        'ridItem",{"parent":"w99","index":62,"texts":["63","Eu","Europium","Lanthanide","3","6"],"cellBac'
        'kgrounds":[null,null,null,[173,127,168,255],null,null]}],["create","w171","rwt.widgets.GridItem"'
        ',{"parent":"w99","index":63,"texts":["64","Gd","Gadolinium","Lanthanide","3","6"],"cellBackgroun'
        'ds":[null,null,null,[173,127,168,255],null,null]}],["create","w172","rwt.widgets.GridItem",{"par'
        'ent":"w99","index":64,"texts":["65","Tb","Terbium","Lanthanide","3","6"],"cellBackgrounds":[null'
        ',null,null,[173,127,168,255],null,null]}],["create","w173","rwt.widgets.GridItem",{"parent":"w99'
        '","index":65,"texts":["66","Dy","Dysprosium","Lanthanide","3","6"],"cellBackgrounds":[null,null,'
        'null,[173,127,168,255],null,null]}],["create","w174","rwt.widgets.GridItem",{"parent":"w99","ind'
        'ex":66,"texts":["67","Ho","Holmium","Lanthanide","3","6"],"cellBackgrounds":[null,null,null,[173'
        ',127,168,255],null,null]}],["create","w175","rwt.widgets.GridItem",{"parent":"w99","index":67,"t'
        'exts":["68","Er","Erbium","Lanthanide","3","6"],"cellBackgrounds":[null,null,null,[173,127,168,2'
        '55],null,null]}],["create","w176","rwt.widgets.GridItem",{"parent":"w99","index":68,"texts":["69'
        '","Tm","Thulium","Lanthanide","3","6"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,'
        'null]}],["create","w177","rwt.widgets.GridItem",{"parent":"w99","index":69,"texts":["70","Yb","Y'
        'tterbium","Lanthanide","3","6"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}]'
        ',["create","w178","rwt.widgets.GridItem",{"parent":"w99","index":70,"texts":["71","Lu","Lutetium'
        '","Lanthanide","3","6"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],["creat'
        'e","w179","rwt.widgets.GridItem",{"parent":"w99","index":71,"texts":["72","Hf","Hafnium","Transi'
        'tion metal","4","6"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","'
        'w180","rwt.widgets.GridItem",{"parent":"w99","index":72,"texts":["73","Ta","Tantalum","Transitio'
        'n metal","5","6"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w18'
        '1","rwt.widgets.GridItem",{"parent":"w99","index":73,"texts":["74","W","Tungsten","Transition me'
        'tal","6","6"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w182","'
        'rwt.widgets.GridItem",{"parent":"w99","index":74,"texts":["75","Re","Rhenium","Transition metal"'
        ',"7","6"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w183","rwt.'
        'widgets.GridItem",{"parent":"w99","index":75,"texts":["76","Os","Osmium","Transition metal","8",'
        '"6"],"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w184","rwt.widge'
        'ts.GridItem",{"parent":"w99","index":76,"texts":["77","Ir","Iridium","Transition metal","9","6"]'
        ',"cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w185","rwt.widgets.G'
        'ridItem",{"parent":"w99","index":77,"texts":["78","Pt","Platinum","Transition metal","10","6"],"'
        'cellBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w186","rwt.widgets.Gri'
        'dItem",{"parent":"w99","index":78,"texts":["79","Au","Gold","Transition metal","11","6"],"cellBa'
        'ckgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w187","rwt.widgets.GridItem"'
        ',{"parent":"w99","index":79,"texts":["80","Hg","Mercury","Transition metal","12","6"],"cellBackg'
        'rounds":[null,null,null,[252,175,62,255],null,null]}],["create","w188","rwt.widgets.GridItem",{"'
        'parent":"w99","index":80,"texts":["81","Tl","Thallium","Poor metal","13","6"],"cellBackgrounds":'
        '[null,null,null,[238,238,236,255],null,null]}],["create","w189","rwt.widgets.GridItem",{"parent"'
        ':"w99","index":81,"texts":["82","Pb","Lead","Poor metal","14","6"],"cellBackgrounds":[null,null,'
        'null,[238,238,236,255],null,null]}],["create","w190","rwt.widgets.GridItem",{"parent":"w99","ind'
        'ex":82,"texts":["83","Bi","Bismuth","Poor metal","15","6"],"cellBackgrounds":[null,null,null,[23'
        '8,238,236,255],null,null]}],["create","w191","rwt.widgets.GridItem",{"parent":"w99","index":83,"'
        'texts":["84","Po","Polonium","Metalloid","16","6"],"cellBackgrounds":[null,null,null,[156,159,15'
        '3,255],null,null]}],["create","w192","rwt.widgets.GridItem",{"parent":"w99","index":84,"texts":['
        '"85","At","Astatine","Halogen","17","6"],"cellBackgrounds":[null,null,null,[252,233,79,255],null'
        ',null]}],["create","w193","rwt.widgets.GridItem",{"parent":"w99","index":85,"texts":["86","Rn","'
        'Radon","Noble gas","18","6"],"cellBackgrounds":[null,null,null,[114,159,207,255],null,null]}],["'
        'create","w194","rwt.widgets.GridItem",{"parent":"w99","index":86,"texts":["87","Fr","Francium","'
        'Alkali metal","1","7"],"cellBackgrounds":[null,null,null,[239,41,41,255],null,null]}],["create",'
        '"w195","rwt.widgets.GridItem",{"parent":"w99","index":87,"texts":["88","Ra","Radium","Alkaline e'
        'arth metal","2","7"],"cellBackgrounds":[null,null,null,[233,185,110,255],null,null]}],["create",'
        '"w196","rwt.widgets.GridItem",{"parent":"w99","index":88,"texts":["89","Ac","Actinium","Actinide'
        '","3","7"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],["create","w197","rw'
        't.widgets.GridItem",{"parent":"w99","index":89,"texts":["90","Th","Thorium","Actinide","3","7"],'
        '"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],["create","w198","rwt.widgets.G'
        'ridItem",{"parent":"w99","index":90,"texts":["91","Pa","Protactinium","Actinide","3","7"],"cellB'
        'ackgrounds":[null,null,null,[173,127,168,255],null,null]}],["create","w199","rwt.widgets.GridIte'
        'm",{"parent":"w99","index":91,"texts":["92","U","Uranium","Actinide","3","7"],"cellBackgrounds":'
        '[null,null,null,[173,127,168,255],null,null]}],["create","w200","rwt.widgets.GridItem",{"parent"'
        ':"w99","index":92,"texts":["93","Np","Neptunium","Actinide","3","7"],"cellBackgrounds":[null,nul'
        'l,null,[173,127,168,255],null,null]}],["create","w201","rwt.widgets.GridItem",{"parent":"w99","i'
        'ndex":93,"texts":["94","Pu","Plutonium","Actinide","3","7"],"cellBackgrounds":[null,null,null,[1'
        '73,127,168,255],null,null]}],["create","w202","rwt.widgets.GridItem",{"parent":"w99","index":94,'
        '"texts":["95","Am","Americium","Actinide","3","7"],"cellBackgrounds":[null,null,null,[173,127,16'
        '8,255],null,null]}],["create","w203","rwt.widgets.GridItem",{"parent":"w99","index":95,"texts":['
        '"96","Cm","Curium","Actinide","3","7"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,'
        'null]}],["create","w204","rwt.widgets.GridItem",{"parent":"w99","index":96,"texts":["97","Bk","B'
        'erkelium","Actinide","3","7"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],['
        '"create","w205","rwt.widgets.GridItem",{"parent":"w99","index":97,"texts":["98","Cf","Californiu'
        'm","Actinide","3","7"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],["create'
        '","w206","rwt.widgets.GridItem",{"parent":"w99","index":98,"texts":["99","Es","Einsteinium","Act'
        'inide","3","7"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],["create","w207'
        '","rwt.widgets.GridItem",{"parent":"w99","index":99,"texts":["100","Fm","Fermium","Actinide","3"'
        ',"7"],"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],["create","w208","rwt.wid'
        'gets.GridItem",{"parent":"w99","index":100,"texts":["101","Md","Mendelevium","Actinide","3","7"]'
        ',"cellBackgrounds":[null,null,null,[173,127,168,255],null,null]}],["create","w209","rwt.widgets.'
        'GridItem",{"parent":"w99","index":101,"texts":["102","No","Nobelium","Actinide","3","7"],"cellBa'
        'ckgrounds":[null,null,null,[173,127,168,255],null,null]}],["create","w210","rwt.widgets.GridItem'
        '",{"parent":"w99","index":102,"texts":["103","Lr","Lawrencium","Actinide","3","7"],"cellBackgrou'
        'nds":[null,null,null,[173,127,168,255],null,null]}],["create","w211","rwt.widgets.GridItem",{"pa'
        'rent":"w99","index":103,"texts":["104","Rf","Rutherfordium","Transition metal","4","7"],"cellBac'
        'kgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w212","rwt.widgets.GridItem",'
        '{"parent":"w99","index":104,"texts":["105","Db","Dubnium","Transition metal","5","7"],"cellBackg'
        'rounds":[null,null,null,[252,175,62,255],null,null]}],["create","w213","rwt.widgets.GridItem",{"'
        'parent":"w99","index":105,"texts":["106","Sg","Seaborgium","Transition metal","6","7"],"cellBack'
        'grounds":[null,null,null,[252,175,62,255],null,null]}],["create","w214","rwt.widgets.GridItem",{'
        '"parent":"w99","index":106,"texts":["107","Bh","Bohrium","Transition metal","7","7"],"cellBackgr'
        'ounds":[null,null,null,[252,175,62,255],null,null]}],["create","w215","rwt.widgets.GridItem",{"p'
        'arent":"w99","index":107,"texts":["108","Hs","Hassium","Transition metal","8","7"],"cellBackgrou'
        'nds":[null,null,null,[252,175,62,255],null,null]}],["create","w216","rwt.widgets.GridItem",{"par'
        'ent":"w99","index":108,"texts":["109","Mt","Meitnerium","Transition metal","9","7"],"cellBackgro'
        'unds":[null,null,null,[252,175,62,255],null,null]}],["create","w217","rwt.widgets.GridItem",{"pa'
        'rent":"w99","index":109,"texts":["110","Ds","Darmstadtium","Transition metal","10","7"],"cellBac'
        'kgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w218","rwt.widgets.GridItem",'
        '{"parent":"w99","index":110,"texts":["111","Rg","Roentgenium","Transition metal","11","7"],"cell'
        'Backgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w219","rwt.widgets.GridIte'
        'm",{"parent":"w99","index":111,"texts":["112","Uub","Ununbium","Transition metal","12","7"],"cel'
        'lBackgrounds":[null,null,null,[252,175,62,255],null,null]}],["create","w220","rwt.widgets.GridIt'
        'em",{"parent":"w99","index":112,"texts":["113","Uut","Ununtrium","Poor metal","13","7"],"cellBac'
        'kgrounds":[null,null,null,[238,238,236,255],null,null]}],["create","w221","rwt.widgets.GridItem"'
        ',{"parent":"w99","index":113,"texts":["114","Uuq","Ununquadium","Poor metal","14","7"],"cellBack'
        'grounds":[null,null,null,[238,238,236,255],null,null]}],["create","w222","rwt.widgets.GridItem",'
        '{"parent":"w99","index":114,"texts":["115","Uup","Ununpentium","Poor metal","15","7"],"cellBackg'
        'rounds":[null,null,null,[238,238,236,255],null,null]}],["create","w223","rwt.widgets.GridItem",{'
        '"parent":"w99","index":115,"texts":["116","Uuh","Ununhexium","Poor metal","16","7"],"cellBackgro'
        'unds":[null,null,null,[238,238,236,255],null,null]}],["create","w224","rwt.widgets.GridItem",{"p'
        'arent":"w99","index":116,"texts":["117","Uus","Ununseptium","Halogen","17","7"],"cellBackgrounds'
        '":[null,null,null,[252,233,79,255],null,null]}],["create","w225","rwt.widgets.GridItem",{"parent'
        '":"w99","index":117,"texts":["118","Uuo","Ununoctium","Noble gas","18","7"],"cellBackgrounds":[n'
        'ull,null,null,[114,159,207,255],null,null]}],["create","w226","rwt.widgets.Composite",{"parent":'
        '"w97","style":["BORDER"],"bounds":[10,464,988,25],"children":["w227"],"tabIndex":-1,"clientArea"'
        ':[0,0,986,23]}],["create","w227","rwt.widgets.Label",{"parent":"w226","style":["NONE"],"bounds":'
        '[10,10,966,3],"tabIndex":-1,"text":"Hydrogen (H)"}],["create","w228","rwt.widgets.Label",{"paren'
        't":"w97","style":["WRAP"],"bounds":[10,499,988,16],"tabIndex":-1,"foreground":[150,150,150,255],'
        '"font":[["Verdana","Lucida Sans","Arial","Helvetica","sans-serif"],10,false,false],"text":"Short'
        'cuts: [CTRL+F] - Filter | Sort by: [CTRL+R] - Number, [CTRL+Y] - Symbol, [CTRL+N] - Name, [CTRL+'
        'S] - Series, [CTRL+G] - Group, [CTRL+E] - Period"}],["set","w1",{"focusControl":"w99"}],["call",'
        '"rwt.client.BrowserNavigation","addToHistory",{"entries":[["tableviewer","TableViewer"]]}]]}'
      ) do: [:chunk | ws nextPutAll: chunk].
      RapBenchmarkMinified := ws contents].
    ^RapBenchmarkMinified ]
]
