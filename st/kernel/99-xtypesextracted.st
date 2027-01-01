"Typage, épique #279, étape 6 : déclarations des paquets à setters (Agenda, Tableur,
 Bureau-Composants, Discussion, Données-Registre), extraites par inférence et validées
 (TypeExtraction : base de faits en mode proposition, types observés pendant la suite de tests du
 paquet quand il en a une, réduits aux protocoles requis par les usages, chaque déclaration gardée
 seulement si le vérificateur ne signale rien de nouveau là où elle porte), puis relues. Obtenues
 par EXTRACT=1 ./bench/observe.sh Agenda calendar (Tableur sheet, Bureau-Composants widgetlook) et
 st typecheck --extract --package Discussion (Données-Registre). Déclarations à part : un pragma
 écrit dans le code l'emporte. Pour régénérer un paquet : retirer d'abord sa classe d'ici (sinon
 ses méthodes comptent comme déclarées et ne sont plus proposées)."

TypeDeclarations subclass: AgendaTypes [
  declareIn: env [
    env class: 'AgendaPane' ivars: #('current' 'View').
    env class: 'AgendaPane' sigs: #('children -> Array'
      'drawOn: Canvas -> self'
      'layout -> self'
      'show: View -> self').
    env class: 'CalendarEvent' ivars: #('title' 'String'
      'duration' 'Duration'
      'allDay' 'Boolean'
      'object' 'Array'
      'calendar' 'EventCalendar').
    env class: 'CalendarEvent' sigs: #('allDay: Boolean -> self'
      'count: Integer -> self'
      'dslBodyOn: WriteStream indent: String -> self'
      'duration: Duration -> self'
      'every: Symbol -> self'
      'except: (Date | String) -> self'
      'hasTag: Symbol -> any'
      'interval: Integer -> self'
      'isAllDay -> Boolean'
      'isRecurring -> Boolean'
      'occurrencesFrom: Date to: Date -> any'
      'onDays: Array -> self'
      'postCopy -> self'
      'setTitle: String -> any'
      'start: DateTime -> self'
      'title: String -> self'
      'until: (Date | String) -> self').
    env classSide: 'CalendarEvent' sigs: #('title: String at: (DateTime | String) for: Duration -> CalendarEvent').
    env class: 'CalendarOccurrence' ivars: #('event' 'CalendarEvent'
      'start' 'DateTime'
      'date' 'Date'
      'lastDay' 'Date'
      'key' 'Array').
    env class: 'CalendarOccurrence' sigs: #('calendar -> EventCalendar | nil'
      'color -> Symbol | nil'
      'covers: Date -> Boolean'
      'end -> DateTime'
      'isAllDay -> Boolean'
      'precedes: (CalendarOccurrence | TaskOccurrence) -> any').
    env classSide: 'CalendarOccurrence' sigs: #('event: CalendarEvent start: (DateTime | nil) -> CalendarOccurrence').
    env class: 'CalendarReader' ivars: #('env' 'Dictionary<any, any>'
      'budget' 'Integer').
    env class: 'CalendarReader' sigs: #('apply: BlockClosure at: StMessageNode -> any'
      'fail: String at: (StValueNode | nil) -> any'
      'parse: String -> any'
      'readCalendar: String -> any'
      'readEvents: String into: EventCalendar -> any'
      'run: any on: EventCalendar -> any'
      'setUp -> self'
      'spend -> self').
    env class: 'EventCalendar' ivars: #('name' 'String'
      'color' 'Symbol'
      'events' 'OrderedCollection'
      'history' 'OrderedCollection<Array>'
      'redoList' 'OrderedCollection<Array>'
      'listeners' 'OrderedCollection<BlockClosure>').
    env class: 'EventCalendar' sigs: #('add: CalendarEvent -> any'
      'addEvent: CalendarEvent -> any'
      'addSource: String -> any'
      'canRedo -> Boolean'
      'canUndo -> Boolean'
      'changed -> self'
      'color: Symbol -> any'
      'edit: BlockClosure -> any'
      'event: String at: String for: Duration -> any'
      'event: String at: String for: Duration do: (BlockClosure | nil) -> any'
      'event: String from: String to: String -> any'
      'event: (Integer | String) on: String -> any'
      'event: String on: String do: nil -> any'
      'eventsTagged: Symbol -> OrderedCollection<any>'
      'initCalendar -> self'
      'isEmpty -> Boolean'
      'moveEvent: CalendarEvent by: Duration -> any'
      'name: String -> any'
      'occurrencesOn: Date -> Array<any>'
      'onChange: BlockClosure -> self'
      'redo -> Boolean | nil'
      'removeEvent: CalendarEvent -> any'
      'removeListener: any -> self'
      'replaceEvent: CalendarEvent withSource: String -> any'
      'resizeEvent: CalendarEvent by: Duration -> any'
      'restore: Array -> self'
      'saveTo: String -> self'
      'search: String -> OrderedCollection<any>'
      'size -> Integer'
      'snapshot -> Array'
      'undo -> Boolean | nil').
    env classSide: 'EventCalendar' sigs: #('dateOf: (Date | String) -> any'
      'dateTimeOf: (DateTime | String) -> any'
      'fromICalendar: String -> any'
      'fromString: String -> any'
      'fs -> Fs class'
      'named: String -> EventCalendar'
      'named: String color: Symbol -> EventCalendar'
      'named: String color: Symbol do: BlockClosure -> EventCalendar'
      'named: String do: BlockClosure -> EventCalendar').
    env classSide: 'ICalendar' sigs: #('basicRead: String -> any'
      'crlf -> String'
      'digits: String -> Boolean'
      'durationFrom: String -> any'
      'durationString: Duration -> any'
      'fail: String -> any'
      'fold: String on: WriteStream -> self'
      'property: String -> Array | nil'
      'read: String -> any'
      'rule: String on: CalendarEvent -> any'
      'timeFrom: String params: Dictionary -> any'
      'unescape: String -> any'
      'unfold: String -> OrderedCollection'
      'write: EventCalendar -> any'
      'writeEvent: CalendarEvent index: Integer calendar: EventCalendar with: BlockClosure -> self').
    env class: 'Planner' ivars: #('calendars' 'OrderedCollection'
      'hidden' 'Set<String | nil>'
      'tasks' 'Agenda'
      'taskQuery' 'OutlineQuery').
    env class: 'Planner' sigs: #('addCalendar: EventCalendar -> EventCalendar'
      'calendarNamed: String -> any'
      'hide: EventCalendar -> self'
      'isShown: EventCalendar -> Boolean'
      'occurrencesFrom: Date to: Date -> Array<any>'
      'removeCalendar: EventCalendar -> self'
      'search: String -> Array<any>'
      'setUp -> self'
      'show: EventCalendar -> self'
      'showsTasks -> Boolean'
      'taskOccurrencesFrom: Date to: Date -> OrderedCollection'
      'today: any -> self'
      'toggle: any -> self'
      'upcoming: Integer from: DateTime -> OrderedCollection<any>'
      'visibleCalendars -> OrderedCollection<any>').
    env classSide: 'Planner' sigs: #('calendars: Array -> Planner').
    env classSide: 'PlannerHtml' sigs: #('cssColor: Symbol -> any'
      'esc: String -> any').
    env class: 'PlannerModeView' ivars: #('name' 'String'
      'mode' 'Symbol').
    env class: 'PlannerModeView' sigs: #('setName: String mode: Symbol -> self').
    env classSide: 'PlannerModeView' sigs: #('name: String mode: Symbol -> PlannerModeView').
    env class: 'PlannerView' ivars: #('planner' 'Planner'
      'mode' 'Symbol'
      'date' 'Date'
      'selection' 'Integer'
      'firstHour' 'Integer'
      'onOpen' 'BlockClosure'
      'onMove' 'BlockClosure').
    env class: 'PlannerView' sigs: #('attrOf: (CalendarOccurrence | TaskOccurrence) -> any'
      'dayAttr: Date month: (Integer | nil) -> any'
      'drawColumns: Integer on: Canvas -> self'
      'drawListOn: Canvas -> self'
      'drawMonthOn: Canvas -> self'
      'drawOn: Canvas -> Canvas | self'
      'firstHour: Integer -> self'
      'flush -> self'
      'handleKey: Integer -> Boolean'
      'initView -> self'
      'lanesOf: Collection -> OrderedCollection<any>'
      'mode: any -> self'
      'moveDays: Integer -> self'
      'nextPeriod -> self'
      'occurrencesOn: Date -> any'
      'planner: Planner -> self'
      'previousPeriod -> self'
      'refresh -> self'
      'revealSelection -> self'
      'rowsPerHour -> Integer'
      'selectNext: Integer -> self'
      'selectOccurrence: CalendarOccurrence -> self'
      'shortLabelOf: (CalendarOccurrence | TaskOccurrence) -> any'
      'today -> self').
    env classSide: 'PlannerView' sigs: #('attrOf: (Symbol | nil) -> any'
      'colorIndex: (Symbol | nil) -> Integer'
      'markAttrOf: Symbol -> any').
    env class: 'Recurrence' ivars: #('frequency' 'Symbol'
      'interval' 'Integer'
      'exceptions' 'OrderedCollection').
    env class: 'Recurrence' sigs: #('candidatesOf: Date period: Integer -> any'
      'datesOf: Date from: Date to: Date -> any'
      'dslStatementsOn: WriteStream indent: String -> self'
      'except: (Date | String) -> any'
      'firstPeriodOf: Date for: Date -> Integer'
      'postCopy -> self'
      'setFrequency: Symbol -> any'
      'until: (Date | String) -> self').
    env classSide: 'Recurrence' sigs: #('every: Symbol -> any').
    env class: 'Reminders' ivars: #('planner' 'Planner'
      'base' 'DateTime'
      'baseMs' 'Integer'
      'fired' 'Set<Array>'
      'snoozed' 'OrderedCollection<any>'
      'clock' 'BlockClosure').
    env class: 'Reminders' sigs: #('alarmTimeOf: CalendarOccurrence -> DateTime | Duration'
      'check -> Array<any>'
      'clock: BlockClosure -> self'
      'keyOf: CalendarOccurrence -> Array'
      'pending -> Integer'
      'setPlanner: Planner -> self'
      'snooze: CalendarOccurrence for: Duration -> self').
    env classSide: 'Reminders' sigs: #('on: Planner -> Reminders').
    env class: 'SharedCalendarLink' ivars: #('onMessage' 'BlockClosure').
    env class: 'SharedCalendarLink' sigs: #('apply: any -> self'
      'close -> self'
      'isReady -> Boolean'
      'receive: any version: any -> self'
      'send -> self'
      'setCalendar: any room: any at: any onUpdate: any -> self').
    env classSide: 'SharedCalendarLink' sigs: #('share: any room: any at: any onUpdate: any -> SharedCalendarLink').
    env class: 'SharedCalendarModel' sigs: #('put: any base: any -> self'
      'refresh -> self').
    env class: 'TaskOccurrence' ivars: #('entry' 'AgendaEntry'
      'date' 'Date'
      'overdue' 'Boolean'
      'key' 'Array').
    env class: 'TaskOccurrence' sigs: #('color -> Symbol'
      'covers: Date -> Boolean'
      'end -> DateTime'
      'isOverdue -> Boolean'
      'precedes: TaskOccurrence -> any'
      'setEntry: AgendaEntry date: Date overdue: Boolean -> self'
      'start -> DateTime'
      'timeString -> String').
    env classSide: 'TaskOccurrence' sigs: #('entry: AgendaEntry date: Date overdue: Boolean -> TaskOccurrence').
  ]
]

TypeDeclarations subclass: TableurTypes [
  declareIn: env [
    env class: 'ChartView' ivars: #('source' 'BlockClosure').
    env class: 'ChartView' sigs: #('drawBars: any in: Rect on: any attr: any -> self'
      'drawOn: any -> self'
      'pixelsOf: any in: Rect -> Array'
      'chartTheme -> any').
    env class: 'Sheet' ivars: #('name' 'String'
      'cells' 'Dictionary'
      'names' 'Dictionary'
      'spills' 'Dictionary<any, Array>'
      'dependents' 'Dictionary<any, IdentitySet>'
      'extentDependents' 'Dictionary<any, IdentitySet>'
      'stale' 'OrderedCollection'
      'evaluating' 'SheetCell'
      'widths' 'Dictionary'
      'formats' 'Dictionary'
      'trusted' 'Boolean'
      'history' 'OrderedCollection'
      'redoList' 'OrderedCollection<any>'
      'timeLimitMs' 'Integer'
      'formulaStart' 'Integer'
      'autoCompute' 'Boolean'
      'frozenRows' 'Integer'
      'frozenColumns' 'Integer'
      'columnTypes' 'Dictionary<Integer, TyType> | nil').
    env class: 'Sheet' sigs: #('allMacros -> Array<any>'
      'apply: SheetEdit -> SheetEdit'
      'asBytes -> String'
      'asCsv: Character -> any'
      'asData -> Array'
      'asRows -> Array<any>'
      'asValues -> Array<any>'
      'at: (Array | String) -> any'
      'at: (Array | String) put: any -> any'
      'basicSetRow: (Integer | nil) column: (Integer | nil) contents: any formula: (String | nil) -> self'
      'batch: BlockClosure -> self'
      'canRedo -> Boolean'
      'canUndo -> Boolean'
      'cellAt: String -> any'
      'cellAtRow: (Integer | nil) column: (Integer | nil) -> any'
      'changed -> self'
      'clearSpillOf: SheetCell -> self'
      'column: Integer width: any -> self'
      'columnOfKey: Integer -> any'
      'computeStale -> self'
      'computeStaleFor: Integer -> Boolean'
      'contentsChangedAt: Array -> self'
      'copyCellRow: Integer column: Integer toRow: Integer column: Integer into: SheetGroupEdit -> SheetCellEdit'
      'dependentsOfKey: Integer -> OrderedCollection'
      'extentOfColumn: (Integer | nil) -> any'
      'forgetReadsOf: SheetCell -> self'
      'formatAt: String -> any'
      'formatAtRow: (Integer | nil) column: (Integer | nil) -> any'
      'formula: any at: any -> SheetEdit'
      'freezeRows: Integer columns: Integer -> self'
      'globalBinding: Symbol -> Association | nil'
      'initSheet -> self'
      'isComputing -> Boolean'
      'loadEntries: Collection -> self'
      'macro: any do: any -> self'
      'markStale: any -> self'
      'markStaleCells: Collection -> self'
      'markStaleKeys: Array except: SheetCell -> self'
      'meaningOf: String -> Array | nil'
      'name: any at: String -> self'
      'onChange: (BlockClosure | nil) -> self'
      'placeSpillOf: SheetCell -> self'
      'rangeFrom: any to: any -> SheetRange'
      'rawSetRow: (Integer | nil) column: (Integer | nil) contents: any formula: (String | nil) -> any'
      'recalc -> self'
      'recalcLater -> self'
      'removeListener: (BlockClosure | nil) -> self'
      'removeMacro: any -> self'
      'removeName: any -> self'
      'rowOfKey: Integer -> Integer'
      'runMacro: any on: SheetRange -> any'
      'setFormat: SheetFormat row: Integer column: Integer -> self'
      'slideViewIn: any -> SheetView'
      'snapshot -> ArrayedCollection'
      'spillAnchorAt: Integer -> any'
      'spillBlocked: SheetCell -> self'
      'spillValueAt: Integer -> any'
      'startWatchdog -> self'
      'stopWatchdog -> self'
      'templateFor: SheetCell -> Array | nil'
      'textAtRow: Integer column: Integer -> any'
      'timed: BlockClosure -> any'
      'trusted: Boolean -> self'
      'valueAtRow: (Integer | nil) column: (Integer | nil) -> any'
      'widthOfColumn: Integer -> any').
    env classSide: 'Sheet' sigs: #('addressOf: (Array | Integer | String | Symbol) -> any'
      'cleanMessage: String -> String'
      'columnIndexOf: String -> any'
      'compileFormula: String view: (Array | Array<any>) -> any'
      'fromBytes: String -> Sheet'
      'fromCsv: String -> Sheet'
      'fromCsv: String separator: Character -> Sheet'
      'fromData: Array -> Sheet'
      'isPlainData: any depth: Integer -> any'
      'macroMethodsOf: any -> Array<any>'
      'nameOfRow: (Integer | nil) column: (Integer | nil) -> String'
      'named: String -> Sheet'
      'on: any columns: any -> Sheet'
      'parseInput: String -> Array'
      'parseName: String -> Array | nil'
      'parseNumber: String -> Float | Integer | nil'
      'rewrite: String with: BlockClosure -> any'
      'rows: Array -> Sheet'
      'rows: Array trusted: Boolean -> Sheet'
      'shift: String rows: Integer columns: Integer -> any'
      'valueOfField: String -> any').
    env class: 'SheetCell' ivars: #('sheet' 'Sheet'
      'row' 'Integer'
      'column' 'Integer'
      'formula' 'String'
      'state' 'Symbol'
      'value' 'SheetFault | nil'
      'fault' 'SheetFault | nil'
      'spillKeys' 'Array | Array<any>'
      'volatile' 'Boolean | nil'
      'queued' 'Boolean').
    env class: 'SheetCell' sigs: #('address -> String'
      'becomeStale -> self'
      'compileFormula -> self'
      'compute -> self'
      'forgetCode -> self'
      'forgetReads -> self'
      'hasFormula -> Boolean'
      'isComputing -> Boolean'
      'isEmpty -> Boolean'
      'isQueued -> Boolean'
      'isStale -> Boolean'
      'isVolatile -> Boolean'
      'noteExtent: (Integer | nil) -> self'
      'noteRead: Integer -> any'
      'readsExtent: (Integer | nil) -> Boolean'
      'readsKey: Integer -> Boolean'
      'setRow: any column: any -> self'
      'setSpillFault: SheetFault -> self'
      'volatile -> self').
    env classSide: 'SheetCell' sigs: #('sheet: Sheet row: (Integer | nil) column: (Integer | nil) -> SheetCell').
    env class: 'SheetCellEdit' ivars: #('row' 'Integer'
      'column' 'Integer'
      'formula' 'String').
    env class: 'SheetCellEdit' sigs: #('doIn: Sheet -> self'
      'label -> String'
      'undoIn: Sheet -> self').
    env classSide: 'SheetCellEdit' sigs: #('row: Integer column: Integer contents: any formula: (String | nil) -> SheetCellEdit').
    env class: 'SheetChart' ivars: #('values' 'Array<any>'
      'labels' 'Array<any>'
      'kind' 'Symbol').
    env class: 'SheetChart' sigs: #('decorationData: any -> Array'
      'labels: Array<any> -> self'
      'scaled: Integer -> Array<any>'
      'setValues: Collection kind: Symbol -> self'
      'slideViewIn: any -> ChartView'
      'sparkline: Integer -> any').
    env classSide: 'SheetCsv' sigs: #('guessSeparator: String -> any'
      'parse: (Integer | String) separator: Character -> Array | Array<any>'
      'put: String on: WriteStream separator: Character -> any'
      'write: (Array | Array<any>) separator: Character -> any').
    env class: 'SheetEdit' sigs: #('doIn: Sheet -> any').
    env class: 'SheetFault' ivars: #('kind' 'Symbol'
      'message' 'String'
      'origin' 'String').
    env class: 'SheetFault' sigs: #('setKind: Symbol message: String -> self').
    env classSide: 'SheetFault' sigs: #('kind: Symbol message: String -> SheetFault').
    env class: 'SheetFormat' ivars: #('decimals' 'Integer'
      'bold' 'Boolean'
      'fill' 'Symbol').
    env class: 'SheetFormat' sigs: #('bold -> Boolean'
      'isEmpty -> Boolean').
    env class: 'SheetGroupEdit' ivars: #('edits' 'OrderedCollection'
      'label' 'String').
    env class: 'SheetGroupEdit' sigs: #('add: SheetCellEdit -> SheetCellEdit'
      'doIn: Sheet -> self'
      'undoIn: any -> self').
    env class: 'SheetInput' ivars: #('tool' 'SheetTool').
    env class: 'SheetRange' ivars: #('sheet' 'Sheet'
      'left' 'Integer'
      'right' 'Integer'
      'top' 'Integer'
      'bottom' 'Integer'
      'owner' 'SheetCell').
    env class: 'SheetRange' sigs: #('columns -> Array<any>'
      'copyEmpty: any -> Array'
      'count -> Integer'
      'from: Integer to: Integer -> SheetRange'
      'isColumn -> Boolean'
      'name -> String'
      'numbers -> OrderedCollection<any>'
      'row: (Integer | nil) -> any'
      'rows -> Array<any>'
      'sheetCellText -> String'
      'to: any -> SheetRange'
      'values -> OrderedCollection<any>').
    env classSide: 'SheetRange' sigs: #('column: Integer sheet: (Sheet | nil) owner: SheetCell -> SheetRange'
      'sheet: (Sheet | nil) left: (Integer | nil) right: (Integer | nil) top: (Integer | nil) bottom: (Integer | nil) owner: (SheetCell | nil) -> SheetRange').
    env class: 'SheetSpill' ivars: #('collection' 'Array').
    env class: 'SheetSpill' sigs: #('grid -> Array | Array<any>').
    env classSide: 'SheetSpill' sigs: #('on: any -> SheetSpill').
    env class: 'SheetStructEdit' ivars: #('sheet' 'Sheet'
      'before' 'ArrayedCollection'
      'after' 'ArrayedCollection'
      'label' 'String').
    env class: 'SheetStructEdit' sigs: #('doIn: Sheet -> self'
      'setSheet: Sheet label: String action: BlockClosure -> self'
      'undoIn: Sheet -> self').
    env classSide: 'SheetStructEdit' sigs: #('sheet: Sheet label: String do: BlockClosure -> SheetStructEdit').
    env class: 'SheetTool' ivars: #('grid' 'SheetView'
      'input' 'SheetInput'
      'addressLabel' 'Label'
      'status' 'StatusBar'
      'sheet' 'Sheet'
      'editing' 'Boolean'
      'computeScheduled' 'Boolean'
      'clip' 'Array'
      'listener' 'BlockClosure'
      'charts' 'OrderedCollection'
      'path' 'String | nil').
    env class: 'SheetTool' sigs: #('align: any -> self'
      'askDecimals -> self'
      'cancelEdit -> self'
      'chooseFill -> self'
      'clearFormat -> self'
      'clearSelection -> self'
      'commitEditMoving: Symbol -> self'
      'computeSlice -> self'
      'contextMenuEntries -> Array<any>'
      'copySelection -> Boolean'
      'cursorMoved -> self'
      'deleteColumns -> self'
      'deleteRows -> self'
      'enter: any row: (Integer | nil) column: (Integer | nil) -> self'
      'exportCsv -> self'
      'find -> self'
      'formatsDo: BlockClosure -> self'
      'freeze -> self'
      'fs -> Fs class'
      'importCsv -> self'
      'importCsv: String -> any'
      'insertColumns -> self'
      'insertRows -> self'
      'inspectValue -> self'
      'isEditing -> Boolean'
      'loadFile: String -> any'
      'nameCell -> self'
      'newSheet -> self'
      'openFile -> self'
      'openOn: Sheet -> self'
      'paste -> self'
      'recalc -> self'
      'redo -> self'
      'refreshViews -> self'
      'runMacro: any -> self'
      'saveAs -> self'
      'scheduleCompute -> self'
      'selection -> ArrayedCollection'
      'selectionRange -> SheetRange'
      'setSheet: Sheet -> self'
      'sheetChanged -> self'
      'showCell -> self'
      'sortDescending: any -> self'
      'start -> self'
      'startEdit: (String | nil) -> self'
      'stopped -> self'
      'toggleBold -> self'
      'undo -> self'
      'updateStatus -> self'
      'widen: any -> self').
    env classSide: 'SheetTool' sigs: #('chartOf: any top: any left: any bottom: any right: any kind: any title: any -> SheetChart'
      'defineActions: any -> self'
      'defineKeys: any -> self'
      'fieldsOf: any -> Array<any>'
      'openIn: any on: Sheet -> any').
    env class: 'SheetView' ivars: #('sheet' 'Sheet'
      'tool' 'SheetTool'
      'row' 'Integer'
      'col' 'Integer'
      'anchorRow' 'Integer'
      'anchorCol' 'Integer'
      'firstRow' 'Integer'
      'firstCol' 'Integer'
      'dragging' 'Boolean').
    env class: 'SheetView' sigs: #('address -> String'
      'cellAtX: any y: any -> Array'
      'copyToClipboard -> Boolean'
      'cutToClipboard -> Boolean'
      'drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'hasRange -> Boolean'
      'initView -> self'
      'lastColumnOfRow: (Integer | nil) -> any'
      'moveTo: (Integer | nil) column: (Integer | nil) -> self'
      'pasteFromClipboard -> Boolean'
      'pasteText: any -> Boolean'
      'scrollToCursor -> self'
      'selBottom -> Integer'
      'selLeft -> Integer'
      'selRight -> Integer'
      'selTop -> Integer'
      'selectAllContent -> Boolean'
      'selectTop: Integer left: Integer bottom: any right: any -> self'
      'selectionName -> String'
      'visibleColumns -> Array<any>'
      'visibleRows -> Array<any>').
  ]
]

TypeDeclarations subclass: BureauComposantsTypes [
  declareIn: env [
    env class: 'BarChart' sigs: #('data: any -> self'
      'drawOn: any -> self').
    env class: 'BarFrame' ivars: #('showsBar' 'Boolean').
    env class: 'BarFrame' sigs: #('bar: any -> self'
      'body: any -> self'
      'children -> Array<any>'
      'drawOn: any -> self'
      'initView -> self'
      'layout -> self'
      'showBar: any -> self'
      'showsBar -> Boolean').
    env class: 'Block' ivars: #('title' 'String'
      'padding' 'Insets'
      'kind' 'Symbol').
    env class: 'Block' sigs: #('child: any -> self'
      'children -> Array'
      'drawOn: any -> self'
      'frame -> Integer'
      'initView -> self'
      'layout -> self'
      'padding: any -> self'
      'styleState -> Symbol').
    env classSide: 'Block' sigs: #('on: any -> Block'
      'on: any title: any -> Block').
    env class: 'Button' ivars: #('label' 'String').
    env class: 'Button' sigs: #('drawOn: Canvas -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'label: String -> self'
      'press -> Boolean'
      'translationKey: any -> self').
    env classSide: 'Button' sigs: #('label: String -> Button'
      'label: any do: any -> Button').
    env class: 'Calendar' ivars: #('date' 'Date').
    env class: 'Calendar' sigs: #('dayAtX: any y: any -> Date | nil'
      'drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'lines -> OrderedCollection'
      'marks: any -> self').
    env class: 'Checkbox' ivars: #('label' 'String').
    env class: 'Checkbox' sigs: #('drawOn: Canvas -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'mark -> String'
      'toggle -> Boolean'
      'value: any -> self').
    env classSide: 'Checkbox' sigs: #('label: String -> Checkbox'
      'label: String value: Boolean -> Checkbox').
    env class: 'Collapsible' ivars: #('collapsed' 'Boolean').
    env class: 'Collapsible' sigs: #('children -> Array'
      'collapsed: Boolean -> self'
      'drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'layout -> self'
      'setTitle: any child: any -> self'
      'toggle -> Boolean').
    env classSide: 'Collapsible' sigs: #('title: any child: any -> Collapsible').
    env class: 'Constraint' ivars: #('kind' 'Symbol'
      'value' 'Integer').
    env class: 'Constraint' sigs: #('isFlexible -> Boolean'
      'setKind: Symbol value: Integer -> self').
    env classSide: 'Constraint' sigs: #('auto -> Constraint'
      'fixed: any -> Constraint'
      'fr: Integer -> Constraint'
      'kind: Symbol value: Integer -> Constraint'
      'percent: any -> Constraint').
    env class: 'Container' ivars: #('kids' 'OrderedCollection'
      'gap' 'Integer').
    env class: 'Container' sigs: #('constraintsAlong: Symbol -> OrderedCollection<any>'
      'drawOn: any -> self'
      'gap: any -> self'
      'initView -> self'
      'removeAll -> self').
    env class: 'DataColumn' ivars: #('align' 'Symbol').
    env class: 'DataColumn' sigs: #('setTitle: any -> self').
    env classSide: 'DataColumn' sigs: #('title: any -> DataColumn').
    env class: 'DataTable' ivars: #('order' 'Array<Integer> | nil'
      'sortColumn' 'Integer'
      'sortDescending' 'Boolean'
      'cursor' 'Integer'
      'col' 'Integer'
      'top' 'Integer'
      'left' 'Integer'
      'cellMode' 'Boolean').
    env class: 'DataTable' sigs: #('applySort -> self'
      'cellText: any column: (Integer | nil) -> any'
      'clampCursor -> self'
      'columnAtX: any -> Integer | nil'
      'columns: any -> self'
      'drawOn: any -> self'
      'forgetCaches -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'moveTo: any -> self'
      'rawRowAt: (Integer | nil) -> any'
      'reload -> self'
      'rowCount -> Integer'
      'rowCount: any rowAt: any -> self'
      'rows: any -> self'
      'widths -> Array<any>').
    env classSide: 'DataTable' sigs: #('columns: any -> DataTable').
    env class: 'Footer' sigs: #('drawOn: any -> self'
      'entries -> OrderedCollection | OrderedCollection<any>').
    env class: 'Gauge' sigs: #('drawOn: any -> self').
    env class: 'Grid' sigs: #('columns: any -> self'
      'layout -> self'
      'rows: any -> self').
    env class: 'Header' sigs: #('drawOn: any -> self').
    env class: 'Horizontal' sigs: #('layout -> self').
    env class: 'Input' sigs: #('accept -> self'
      'drawOn: any -> self'
      'error -> nil'
      'handleKey: any -> Boolean'
      'isValid -> Boolean'
      'styleState -> Symbol').
    env class: 'InputBar' ivars: #('label' 'String'
      'placeholder' 'String'
      'field' 'InputField'
      'active' 'Boolean'
      'keepOpen' 'Boolean').
    env class: 'InputBar' sigs: #('accept -> self'
      'activate: String -> self'
      'cancel -> self'
      'children -> Array'
      'complete -> Boolean'
      'deactivate -> self'
      'displayText -> String'
      'drawOn: any -> InputField | self'
      'fieldLostFocus -> self'
      'handleMouse: any -> Boolean'
      'hasCompleter -> Boolean'
      'history -> OrderedCollection | nil'
      'initView -> self'
      'label: any -> self'
      'layout -> self'
      'setCompletion: any -> self'
      'text: any -> self'
      'textChanged -> self').
    env class: 'InputField' ivars: #('bar' 'InputBar').
    env class: 'InputField' sigs: #('canFocus -> Boolean | nil'
      'focused: Boolean -> self'
      'handleKey: any -> Boolean'
      'wantsTab -> Boolean').
    env class: 'Insets' ivars: #('top' 'Integer'
      'right' 'Integer'
      'bottom' 'Integer'
      'left' 'Integer').
    env class: 'Insets' sigs: #('horizontal -> Number'
      'inside: Rect -> Rect'
      'setTop: Integer right: Integer bottom: Integer left: Integer -> self'
      'vertical -> Number').
    env classSide: 'Insets' sigs: #('all: Integer -> Insets'
      'none -> Insets'
      'top: Integer right: Integer bottom: Integer left: Integer -> Insets'
      'vertical: any horizontal: any -> Insets').
    env class: 'Label' ivars: #('text' 'String'
      'align' 'Symbol').
    env class: 'Label' sigs: #('drawOn: any -> self'
      'initView -> self').
    env classSide: 'Label' sigs: #('text: any -> Label').
    env class: 'LineInput' ivars: #('history' 'OrderedCollection'
      'histPos' 'Integer').
    env class: 'LineInput' sigs: #('accept -> self'
      'completeLine -> Boolean'
      'copySelection -> self'
      'cutSelection -> self'
      'drawOn: any -> self'
      'handleKey: any -> Boolean'
      'historyStep: Integer -> self'
      'initView -> self'
      'insert: String -> self'
      'isMasked -> Boolean'
      'setCompleted: any -> self'
      'wantsTab -> Boolean').
    env class: 'ListView' ivars: #('items' 'Array'
      'labels' 'Array | Array<any>'
      'selection' 'Integer'
      'top' 'Integer'
      'displayBlock' 'BlockClosure').
    env class: 'ListView' sigs: #('computeLabels -> self'
      'displayBlock: any -> self'
      'drawOn: any -> self'
      'handleKey: any -> Boolean'
      'initView -> self'
      'items: any -> self'
      'jumpTo: any -> self'
      'open -> self'
      'scrollBy: Integer -> self'
      'scrollToSelection -> self'
      'selectItem: any -> self'
      'selectSilently: any -> self'
      'selection: Integer -> self').
    env class: 'MarkdownViewer' ivars: #('top' 'Integer'
      'pending' 'OrderedCollection<any>'
      'focusedLink' 'Integer').
    env class: 'MarkdownViewer' sigs: #('activateLink: any -> Boolean'
      'add: any to: any -> self'
      'drawOn: any -> self'
      'find: Character in: any from: any -> any'
      'focusLink: any -> self'
      'focused: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'linkTargets: any -> Array<any> | OrderedCollection<any>'
      'markdown: any -> self'
      'plainLines: any -> Array<any>'
      'render: any -> Array<any>'
      'revealLink: any lines: any -> self'
      'updateMarkdown: any -> self'
      'wantsTab -> Boolean'
      'wrap: any width: any -> OrderedCollection').
    env class: 'PopupMenu' ivars: #('entries' 'Array'
      'selection' 'Integer'
      'top' 'Integer'
      'origin' 'Array').
    env class: 'PopupMenu' sigs: #('back -> self'
      'close: any -> self'
      'drawOn: any -> self'
      'enter: any -> self'
      'fitAtX: Integer y: Integer -> self'
      'fitAtX: any y: any in: Rect | nil -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'mnemonics -> Array<any>'
      'preferredHeight -> Integer'
      'refit -> self'
      'scrollToSelection -> self'
      'select: any -> self'
      'setEntries: any -> self').
    env classSide: 'PopupMenu' sigs: #('entries: any -> PopupMenu').
    env class: 'ProgressBar' ivars: #('total' 'Integer').
    env class: 'ProgressBar' sigs: #('advance: any -> self'
      'drawOn: Canvas -> self'
      'isIndeterminate -> Boolean'
      'step -> self'
      'total: Integer -> self'
      'value: any -> self').
    env class: 'RadioSet' ivars: #('options' 'Array<any>'
      'cursor' 'Integer').
    env class: 'RadioSet' sigs: #('drawOn: Canvas -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'options: Array -> self'
      'select: any -> Boolean').
    env classSide: 'RadioSet' sigs: #('options: Array -> RadioSet').
    env class: 'RichLabel' sigs: #('drawOn: any -> self'
      'markup: any -> self').
    env classSide: 'RichLabel' sigs: #('markup: any -> RichLabel').
    env class: 'RichLog' ivars: #('lines' 'OrderedCollection'
      'maxLines' 'Integer'
      'top' 'Integer'
      'follow' 'Boolean').
    env class: 'RichLog' sigs: #('clear -> self'
      'drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'initView -> self'
      'plainLines -> OrderedCollection<any>'
      'scrollBy: Integer -> self'
      'scrollToEnd -> self'
      'write: any -> self').
    env class: 'RichText' ivars: #('segments' 'Collection').
    env classSide: 'RichText' sigs: #('parse: String -> RichText'
      'segmentsOf: String -> OrderedCollection').
    env class: 'Rule' sigs: #('drawOn: any -> self'
      'preferredHeight -> Integer | nil'
      'preferredWidth -> Integer | nil').
    env class: 'ScrollView' ivars: #('offsetX' 'Integer'
      'offsetY' 'Integer').
    env class: 'ScrollView' sigs: #('child: any -> self'
      'children -> Array'
      'contentX -> Integer'
      'drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'initView -> self'
      'layout -> self'
      'reveal: any -> self'
      'scrollBy: Integer -> self'
      'scrollTo: Integer -> self'
      'scrollToX: Integer -> self'
      'thumb -> Array | nil'
      'viewAtX: any y: any -> self').
    env classSide: 'ScrollView' sigs: #('on: any -> ScrollView').
    env class: 'Select' sigs: #('drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'open -> Boolean'
      'options: any -> self'
      'select: any -> Boolean').
    env classSide: 'Select' sigs: #('options: any -> Select').
    env class: 'Sparkline' sigs: #('drawOn: any -> self'
      'values: any -> self').
    env class: 'Spinner' sigs: #('drawOn: any -> self'
      'isSpinning -> Boolean'
      'start -> nil'
      'step -> self'
      'stop -> self').
    env class: 'SplitView' ivars: #('weights' 'Array'
      'orientation' 'Symbol'
      'dragging' 'Integer').
    env class: 'SplitView' sigs: #('drawOn: any -> self'
      'isHorizontal -> Boolean'
      'layout -> self'
      'separatorAt: any -> Integer'
      'setViews: any orientation: Symbol -> self'
      'sizes -> Array'
      'weights: any -> self').
    env classSide: 'SplitView' sigs: #('horizontal: any -> SplitView'
      'vertical: any -> SplitView').
    env class: 'Stack' sigs: #('layout -> self').
    env class: 'StatusBar' ivars: #('left' 'String'
      'right' 'String').
    env class: 'StatusBar' sigs: #('drawOn: any -> self'
      'initView -> self').
    env class: 'Style' ivars: #('fg' 'Integer'
      'bg' 'Integer'
      'bold' 'Boolean'
      'dim' 'Boolean'
      'italic' 'Boolean'
      'underline' 'Boolean'
      'inverse' 'Boolean'
      'border' 'Symbol').
    env class: 'Style' sigs: #('setUp -> self').
    env classSide: 'Style' sigs: #('fg: Integer -> Style'
      'fg: Integer bg: Integer -> Style').
    env class: 'Switch' sigs: #('drawOn: any -> self'
      'mark -> String').
    env class: 'TabbedContent' ivars: #('tabs' 'Tabs'
      'panes' 'OrderedCollection<any>').
    env class: 'TabbedContent' sigs: #('bubbleKey: any -> Boolean'
      'children -> Array'
      'drawOn: any -> self'
      'layout -> self'
      'select: any -> self'
      'setUp -> self').
    env class: 'Tabs' ivars: #('titles' 'Array<any>'
      'active' 'Integer').
    env class: 'Tabs' sigs: #('active: Integer -> self'
      'drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'tabRanges -> OrderedCollection'
      'titles: (Array | Array<any>) -> self').
    env classSide: 'Tabs' sigs: #('titles: Array -> Tabs').
    env class: 'TextArea' sigs: #('drawOn: any -> self').
    env class: 'TextUndo' ivars: #('row' 'Integer'
      'oldLines' 'Array'
      'newLines' 'Array'
      'before' 'Array'
      'after' 'Array').
    env class: 'TextUndo' sigs: #('extendTo: any after: any version: any -> self').
    env classSide: 'TextUndo' sigs: #('row: (Integer | nil) old: Array new: Array before: (Array | nil) after: (Array | nil) versions: nil and: nil -> TextUndo').
    env class: 'TextUndoBatch' ivars: #('parts' 'Array<any>').
    env classSide: 'TextUndoBatch' sigs: #('parts: Array<any> before: Array after: Array versions: any and: any -> any').
    env class: 'TextView' ivars: #('row' 'Integer'
      'col' 'Integer'
      'top' 'Integer'
      'left' 'Integer'
      'anchorCol' 'Integer'
      'readOnly' 'Boolean'
      'typingOpen' 'Boolean'
      'recording' 'Boolean'
      'hlValid' 'Integer'
      'hlDirty' 'Integer'
      'typeCache' 'Array | nil'
      'problemMarks' 'Array | nil'
      'lastClick' 'ArrayedCollection').
    env class: 'TextView' sigs: #('addCaretVertically: Integer -> self'
      'allCarets -> Array'
      'appendLine: any -> self'
      'appendText: String -> self'
      'applyRectangle -> self'
      'applyRedo: any -> self'
      'applyUndo: any -> self'
      'backspace -> self'
      'basicBackspace -> self'
      'basicDeleteForward -> self'
      'basicInsert: any -> self'
      'buffer: TextBuffer -> self'
      'canPasteText -> Boolean'
      'canRedo -> Boolean'
      'canUndo -> Boolean'
      'caretTexts -> OrderedCollection<any>'
      'changed -> self'
      'clearCarets -> self'
      'clearProblems -> self'
      'clearSelection -> self'
      'closeUndoGroup -> self'
      'codeNavigation: any -> Boolean'
      'completeAtCaret -> Boolean'
      'copySelection -> self'
      'cutSelection -> self'
      'cutToClipboard -> Boolean'
      'deleteForward -> self'
      'deleteSelection -> self'
      'deleteWordLeft -> self'
      'deleteWordRight -> self'
      'drawCaretsOn: any -> self'
      'drawHighlightOn: any -> self'
      'drawOn: any -> self'
      'drawProblemMarksOn: any -> self'
      'drawTipOn: any -> self'
      'editRows -> Array'
      'endOf: any -> Array'
      'extendRectangle: any -> self'
      'findNext: any -> Symbol | nil'
      'goToLine: any -> self'
      'handleKey: any -> Boolean'
      'hasCarets -> Boolean'
      'hasSelection -> Boolean'
      'hasTypes -> Boolean'
      'hideTip -> Boolean'
      'highlight -> Boolean'
      'highlight: any -> self'
      'highlightAt: any -> Array<any>'
      'highlightTo: any -> OrderedCollection | nil'
      'hlInserted: any -> self'
      'hlReplaced: (Integer | nil) count: Integer with: Integer -> self'
      'hlStateAt: (Integer | nil) -> any'
      'hoverX: any y: any -> Boolean'
      'initView -> self'
      'insert: String -> self'
      'insertLine: any at: any -> self'
      'isRectangle -> Boolean'
      'isWordChar: String -> Boolean'
      'keepLast: any -> self'
      'killLine -> self'
      'load: any -> self'
      'mergeCarets -> self'
      'move: BlockClosure extend: any -> self'
      'moveAll: BlockClosure extend: any -> self'
      'moveLeft -> self'
      'moveRight -> self'
      'moveToEnd -> self'
      'moveVertically: any -> self'
      'multiEdit: Symbol text: String -> self'
      'multiEdit: Symbol texts: Array -> self'
      'newline -> self'
      'notifyChange -> self'
      'paste -> self'
      'pasteFromClipboard -> Boolean'
      'pasteString: any -> self'
      'pasteText: any -> Boolean'
      'placeCursorX: any y: any -> self'
      'pointAtX: any y: any -> Array'
      'posOf: any -> Array'
      'position: Array before: Array -> any'
      'rangeFor: any kind: any -> Array | nil'
      'rebase: any -> self'
      'rectangleFrom: any column: any to: any column: any -> self'
      'redo -> Boolean'
      'removeLineAt: (Integer | nil) -> self'
      'replaceAll: any with: any fromRow: any col: any -> Integer'
      'replaceAll: any with: any where: BlockClosure -> Integer'
      'replaceFrom: any to: any with: any -> Array'
      'replaceLinesAt: (Integer | nil) count: Integer with: Array -> self'
      'resetHighlight -> self'
      'row: Integer col: Integer -> self'
      'scrollBy: Integer -> self'
      'scrollToCursor -> self'
      'searchStart -> Array'
      'selectAll -> self'
      'selectAllContent -> Boolean'
      'selectAllOccurrences: any -> Integer'
      'selectCurrentLine -> self'
      'selectFrom: any col: any to: any col: any -> self'
      'selectNextOccurrence -> self'
      'selectWordAtCursor -> self'
      'selectionRange -> ArrayedCollection'
      'selectionStart -> Array | ArrayedCollection'
      'setCarets: (Array | Array<any>) primary: Array -> self'
      'setLine: (Integer | nil) to: any -> self'
      'shift: any from: any to: Array -> Array'
      'showProblems: any -> self'
      'showProblems: any version: any -> self'
      'showTip: (Array | Array<any> | nil) row: (Integer | nil) column: any -> Boolean'
      'snapshot -> Array'
      'sortedCarets: Array -> Array<any>'
      'startOf: any -> Array'
      'startSelection -> self'
      'text: String -> self'
      'toggleRectangle -> self'
      'toggleTypeTip -> Boolean'
      'typeSource: any -> self'
      'undo -> Boolean'
      'wantsTab -> Boolean'
      'wordBoundsAtCursor -> Array').
    env classSide: 'TextView' sigs: #('clipboard: any -> self'
      'doubleClickMs: any -> self').
    env class: 'Theme' ivars: #('normal' 'Integer | SmallInteger'
      'selected' 'Integer | SmallInteger'
      'selectedFocus' 'SmallInteger'
      'border' 'SmallInteger'
      'borderFocus' 'SmallInteger'
      'title' 'SmallInteger'
      'titleFocus' 'SmallInteger'
      'status' 'SmallInteger'
      'menu' 'SmallInteger'
      'menuSelected' 'SmallInteger'
      'error' 'SmallInteger'
      'dim' 'SmallInteger'
      'accent' 'SmallInteger'
      'syntax' 'Dictionary<Symbol, any>'
      'syntaxAttrs' 'Array<any> | nil').
    env class: 'Theme' sigs: #('defaultStyles -> Dictionary'
      'setDefault -> self'
      'styleFor: Symbol state: Symbol -> any'
      'syntax: any attr: any -> self').
    env classSide: 'Theme' sigs: #('current: any -> self'
      'styles: Dictionary of: Theme -> self'
      'stylesOf: Theme -> any').
    env class: 'Tree' ivars: #('labelBlock' 'BlockClosure'
      'expanded' 'Set'
      'cache' 'IdentityDictionary'
      'leaves' 'IdentityDictionary'
      'rows' 'OrderedCollection'
      'cursor' 'Integer'
      'top' 'Integer').
    env class: 'Tree' sigs: #('addRow: any depth: Integer parent: nil -> self'
      'collapse: any -> self'
      'drawOn: any -> self'
      'expand: any -> self'
      'forgetCaches -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'isExpanded: any -> Boolean'
      'labelBlock: any -> self'
      'leafBlock: any -> self'
      'moveTo: any -> self'
      'refresh -> self'
      'reload -> self'
      'setRoots: any children: any -> self'
      'toggle: any -> self').
    env classSide: 'Tree' sigs: #('roots: any children: any -> Tree').
    env class: 'Vertical' sigs: #('layout -> self').
    env class: 'ViewMessage' ivars: #('name' 'Symbol'
      'sender' 'RadioSet'
      'data' 'String'
      'stopped' 'Boolean').
    env class: 'ViewMessage' sigs: #('setName: Symbol sender: RadioSet data: String -> self'
      'stop -> self').
    env class: 'Widget' ivars: #('hover' 'Boolean').
    env class: 'Widget' sigs: #('canFocus -> Boolean'
      'disabled -> Boolean'
      'disabled: any -> self'
      'focused: Boolean -> self'
      'hideTip -> Boolean'
      'hoverX: any y: any -> Boolean'
      'isEnabled -> Boolean'
      'styleState -> Symbol'
      'tooltip: any -> self').
    "thèmes des maquettes (épique #358), écrites à la main : menus de NeXT en cascade et raccourcis
     du GEM, barres de défilement des vues de texte et des listes, soulignement des problèmes"
    env class: 'PopupMenu' ivars: #('compact' 'Boolean'
      'style' 'Symbol'
      'title' 'String'
      'titles' 'OrderedCollection'
      'pitch' 'Array').
    env class: 'PopupMenu' sigs: #('border -> Integer'
      'cellPx -> Integer'
      'cellsForRows: Integer -> Integer'
      'compact: Boolean -> self'
      'compactWidthOf: Array title: any -> Integer'
      'drawPitchedLevel: Array current: Boolean x: Integer width: Integer on: Canvas -> self'
      'hasPitch -> Boolean'
      'isCascade -> Boolean'
      'isCompact -> Boolean'
      'isSeparator: any -> Boolean'
      'keyChoice: Integer ifNone: BlockClosure -> any'
      'kindOf: any -> Symbol'
      'levelAtX: Integer y: Integer -> Array | nil'
      'levels -> Array'
      'pitch: Array -> self'
      'rowPx -> Integer'
      'shortcutLetterOf: String -> String | nil'
      'skipSeparator: Integer -> self'
      'style -> Symbol'
      'style: Symbol title: any -> self'
      'titleRows -> Integer'
      'widthOf: Array title: any -> Integer'
      'withoutSeparators: Array -> Array').
    env classSide: 'PopupMenu' sigs: #('gemShortcutOf: String | nil -> String | nil'
      'isShortcut: String -> Boolean'
      'labelWithoutShortcut: String -> String'
      'nextLetterOf: String | nil -> String | nil'
      'shortcutOf: String -> String | nil'
      'shortcutStartIn: String -> Integer | nil').
    env class: 'ListView' ivars: #('arrows' 'Boolean').
    env class: 'ListView' sigs: #('arrows: Boolean -> self').
    env class: 'TextView' ivars: #('vbar' 'Boolean').
    env class: 'TextView' sigs: #('drawSquigglesOn: Canvas -> self'
      'drawTextOn: Canvas -> self'
      'hasVBar -> Boolean'
      'noteVBar: Boolean -> self'
      'squiggleColumnsIn: String message: String -> Array | nil'
      'textColumns -> Integer'
      'wantsVBar -> Boolean').
    env class: 'LineInput' sigs: #('wantsVBar -> Boolean').
    env class: 'ScrollView' sigs: #('barWidth -> Integer'
      'isOnBarX: Integer -> Boolean').
  ]
]

TypeDeclarations subclass: DiscussionTypes [
  declareIn: env [
    env class: 'CHistory' ivars: #('target' 'String'
      'count' 'Integer').
    env class: 'CLogin' ivars: #('create' 'Boolean').
    env class: 'CLogin' sigs: #('create -> Boolean').
    env class: 'Chat' sigs: #('host: any port: any nick: any -> ShellSilent'
      'value -> ShellSilent').
    env class: 'ChatClient' ivars: #('tls' 'Boolean'
      'create' 'Boolean'
      'state' 'Symbol'
      'conversations' 'Dictionary'
      'joined' 'Array'
      'online' 'SortedCollection'
      'listeners' 'OrderedCollection<any>'
      'trust' 'BlockClosure'
      'reconnect' 'Boolean'
      'stopping' 'Boolean'
      'delays' 'Array'
      'convLock' 'Semaphore'
      'spkiPin' '(String | nil)').
    env class: 'ChatClient' sigs: #('active: any -> self'
      'connect -> self'
      'conversation: String -> any'
      'direct: any -> String'
      'directs -> Array<any>'
      'disconnect -> self'
      'handle: any -> MessageChannel | self'
      'history: String -> any'
      'isConnected -> Boolean'
      'isOnline: any -> Boolean'
      'mentionsMe: any -> Boolean'
      'onEvent: any -> self'
      'online -> Array<any>'
      'post: any to: any replyTo: nil -> any'
      'refusedBecause: String -> self'
      'runLoop -> self'
      'session -> self'
      'setHost: any port: any nick: any password: any -> self'
      'setState: Symbol -> self'
      'spkiPin -> (String | nil)'
      'tlsConnect -> TlsStream'
      'tlsRefused: TlsError -> self').
    env classSide: 'ChatClient' sigs: #('host: any port: any nick: any password: any -> ChatClient'
      'knownHosts -> TlsKnownHosts'
      'knownHostsPath -> String'
      'knownHostsPath: String -> self'
      'knownServersPath -> String'
      'maxKnownServersBytes -> Integer'
      'migrateKnownServers -> Integer'
      'parseKnownServers: String -> Dictionary').
    env class: 'ChatConversation' ivars: #('messages' 'OrderedCollection'
      'unread' 'Integer'
      'mentions' 'Integer'
      'more' 'Boolean'
      'topic' 'String'
      'members' 'Array'
      'loaded' 'Boolean'
      'byId' 'Dictionary<any, any>'
      'version' 'Integer'
      'counts' 'Dictionary'
      'countsVersion' 'Integer'
      'pendingOlder' 'Boolean').
    env class: 'ChatConversation' sigs: #('activity: any -> self'
      'add: any -> Boolean'
      'changed -> self'
      'countUnread: any -> self'
      'hasId: any -> Boolean'
      'markRead -> self'
      'more: any -> self'
      'repliesTo: any -> OrderedCollection<any>'
      'replyCount: any -> Integer'
      'roots -> OrderedCollection<any>'
      'setTarget: any -> self'
      'threadOf: any -> OrderedCollection').
    env classSide: 'ChatConversation' sigs: #('target: any -> ChatConversation').
    env class: 'ChatCrumb' ivars: #('thread' 'ChatThread').
    env class: 'ChatCrumb' sigs: #('drawOn: any -> self'
      'handleMouse: any -> Boolean').
    env classSide: 'ChatEmoji' sigs: #('at: any put: any -> self'
      'defaultTable -> Dictionary'
      'e: Integer -> any'
      'enabled: any -> self'
      'reset -> self').
    env class: 'ChatInput' ivars: #('onSend' 'BlockClosure'
      'onCancel' 'BlockClosure'
      'onEditLast' 'BlockClosure'
      'onComplete' 'BlockClosure').
    env class: 'ChatInput' sigs: #('handleKey: any -> Boolean').
    env class: 'ChatMessagesView' ivars: #('tool' 'ChatTool'
      'top' 'Integer'
      'follow' 'Boolean'
      'thread' 'ChatThread'
      'msgRows' 'IdentityDictionary').
    env class: 'ChatMessagesView' sigs: #('buildRows: any -> Array<any> | OrderedCollection'
      'conversation: nil -> self'
      'drawReferences: any on: any y: any -> self'
      'rowsOf: any replies: any width: any -> OrderedCollection'
      'sameKey: any as: Array -> Boolean'
      'shown -> Array | OrderedCollection'
      'threadRoot: any -> self'
      'tool: ChatTool -> self').
    env classSide: 'ChatProtocol' sigs: #('buildRegistry -> DataRegistry'
      'channel: any -> MessageChannel'
      'idType -> DataInteger'
      'isNameChar: Character -> Boolean'
      'isNameStop: Character -> Boolean'
      'nickType -> DataString'
      'referencesIn: String -> Array | Array<any>'
      'targetType -> DataString'
      'textType -> DataString'
      'validName: any max: Integer -> any').
    env class: 'ChatServer' ivars: #('port' 'Integer'
      'host' 'String'
      'tls' 'Boolean'
      'name' 'String'
      'openRegistration' 'Boolean'
      'iterations' 'Integer'
      'lock' 'Semaphore'
      'accounts' 'Dictionary'
      'channels' 'Dictionary'
      'sessions' 'Dictionary'
      'nextId' 'Integer'
      'keep' 'Integer'
      'running' 'Boolean'
      'onChange' 'BlockClosure'
      'rateLimit' 'Integer'
      'onlineNicks' 'SortedCollection'
      'arrived' 'OrderedCollection'
      'departed' 'OrderedCollection'
      'presenceDue' 'Boolean'
      'presenceDelay' 'Integer'
      'logSize' 'Integer'
      'logIndex' 'Dictionary'
      'logDeltas' 'Dictionary'
      'convIds' 'Dictionary'
      'lastFrameRef' 'Integer | Number'
      'framesSinceSnap' 'Integer'
      'snapshotEvery' 'Integer'
      'loaded' 'Boolean'
      'dmIndex' 'Dictionary'
      'loadInfo' 'Array'
      'accountsLoaded' 'Boolean'
      'onTrace' 'BlockClosure').
    env class: 'ChatServer' sigs: #('addAccount: any password: any email: String -> any'
      'appendLog: any -> ChatStore | self'
      'apply: any to: any -> self'
      'channel: String -> any'
      'checkPassword: any for: any -> Boolean'
      'dataOf: any -> Array'
      'decode: String -> any'
      'delete: any from: any on: any -> self'
      'deliver: any in: String -> self'
      'directory: String -> self'
      'directsOf: any -> Array<any> | OrderedCollection | OrderedCollection<any>'
      'dmKey: any with: any -> String'
      'edit: any from: any on: any -> self'
      'ensureAccounts -> self'
      'ensureChannel: String -> any'
      'flushPresence -> self'
      'frameOf: (SMention | SPresence) -> any'
      'handle: any from: any on: any -> self'
      'history: any for: any on: any -> self'
      'init -> self'
      'join: any from: any on: any -> self'
      'leave: any from: any on: any -> self'
      'lengthBytes: Integer -> ArrayedCollection'
      'lengthIn: String at: any -> Integer'
      'loadLog -> self'
      'logout: any channel: any -> self'
      'messageFrom: any -> SMessage'
      'noteChange -> self'
      'noteFrame: any at: any size: (Integer | nil) -> self'
      'notePresence: any here: Boolean -> self'
      'notifyMentions: any in: any -> self'
      'openStore -> ChatStore | nil'
      'password: any for: any on: any -> self'
      'path: String -> any'
      'post: any from: any on: any -> self'
      'rateLimit: any -> self'
      'react: any from: any on: any -> self'
      'readSnapshot: any -> Boolean'
      'refuse: any on: any -> self'
      'remember: SMessage in: any -> self'
      'removeAccount: any -> self'
      'replayLogFrom: Integer -> self'
      'resetLogState -> self'
      'run -> self'
      'saveAccounts -> self'
      'send: any to: any -> self'
      'sendFrame: any to: any -> self'
      'serve: any -> self'
      'setPassword: any for: any -> self'
      'setPassword: any for: any email: any -> self'
      'settings -> Array'
      'settings: any -> self'
      'spkiPin -> (String | nil)'
      'start -> self'
      'startInBackground -> self'
      'stop -> self'
      'topic: any from: any on: any -> self'
      'trace: String -> self'
      'writeSnapshot -> self').
    env classSide: 'ChatServer' sigs: #('fromEnvironment -> ChatServer'
      'runFromEnvironment -> ChatServer'
      'validEmail: String -> Boolean').
    env class: 'ChatServerTool' ivars: #('info' 'TextView'
      'table' 'DataTable'
      'status' 'StatusBar'
      'server' 'ChatServer'
      'refreshQueued' 'Boolean').
    env class: 'ChatServerTool' sigs: #('after: any done: String -> any'
      'editSettings -> self'
      'errorOf: BlockClosure -> any'
      'handleToolKey: any -> Boolean'
      'kickSelected -> self'
      'kickUser: any -> nil'
      'message: String -> self'
      'newServer -> ChatServer'
      'promptEmail -> self'
      'promptNewUser -> self'
      'promptPassword -> self'
      'promptRemove -> self'
      'refresh -> self'
      'refreshIfChanged -> self'
      'refreshRows: any -> self'
      'serverChanged -> self'
      'settingsDictionary -> Dictionary'
      'settingsForm -> FormDialog'
      'start -> self'
      'startServer -> self'
      'stopServer -> self'
      'stopped -> self'
      'try: BlockClosure -> any'
      'userForm: String login: Boolean password: Boolean email: (String | nil) -> FormDialog').
    env classSide: 'ChatServerTool' sigs: #('defineActions: any -> self'
      'defineKeys: any -> self'
      'saveSettings: any -> self').
    env class: 'ChatSession' ivars: #('stamps' 'OrderedCollection<Integer>'
      'limit' 'Integer').
    env class: 'ChatSession' sigs: #('allow -> Boolean'
      'close -> self'
      'nick: any channel: any -> self').
    env class: 'ChatStore' ivars: #('queue' 'SharedQueue'
      'commits' 'Integer'
      'writes' 'Integer'
      'failures' 'Integer'
      'done' 'Semaphore').
    env class: 'ChatStore' sigs: #('account: any put: any -> self'
      'channels: Array<any> -> self'
      'close -> self'
      'commitWrites: OrderedCollection -> self'
      'do: BlockClosure -> any'
      'ensureRoot -> self'
      'lastMessages: (Integer | nil) do: BlockClosure -> self'
      'loop -> self'
      'message: any in: any bytes: String isNew: any -> self'
      'setDir: any -> self'
      'stats -> Array'
      'sync -> self'
      'transaction: BlockClosure -> any'
      'write: BlockClosure -> any').
    env classSide: 'ChatStore' sigs: #('on: any -> ChatStore').
    env class: 'ChatThread' ivars: #('tool' 'ChatTool'
      'target' 'String'
      'crumb' 'ChatCrumb'
      'messages' 'ChatMessagesView'
      'input' 'ChatInput'
      'view' 'SplitView').
    env class: 'ChatThread' sigs: #('crumbText -> String'
      'isWindow -> Boolean'
      'matches: (String | nil) id: any -> any'
      'refresh -> self'
      'title -> String').
    env classSide: 'ChatThread' sigs: #('tool: ChatTool target: (String | nil) root: any -> ChatThread').
    env class: 'ChatTool' ivars: #('sidebar' 'NavList'
      'messages' 'ChatMessagesView'
      'input' 'ChatInput'
      'topicLabel' 'Label'
      'status' 'StatusBar'
      'frame' 'BarFrame'
      'right' 'SplitView'
      'threads' 'OrderedCollection').
    env class: 'ChatTool' sigs: #('closeThread: (ChatThread | nil) -> self'
      'command: any -> self'
      'completionsFor: any -> Array<any>'
      'cycleConversation: any -> self'
      'dayLabel: any -> String'
      'deleteMessage: any -> self'
      'deleteMessage: any in: (String | nil) -> self'
      'disconnect -> self'
      'editLastIn: ChatThread -> any'
      'editMessage: any -> self'
      'editMessage: any in: (String | nil) -> self'
      'focusThread: any -> self'
      'join: String -> self'
      'layoutPane -> self'
      'leaveCurrent -> self'
      'listChannels -> self'
      'loadOlder -> self'
      'mentionsMe: any -> Boolean'
      'menuEntries -> Array<any>'
      'messageActions: any -> Array<any>'
      'messageClicked: any atX: any y: any -> self'
      'messageClicked: any in: (ChatMessagesView | nil) atX: any y: any -> self'
      'notifyOutsideMention: any -> self'
      'openIn: any client: any -> self'
      'openThread: any in: (String | nil) -> ChatThread | self | nil'
      'openThreadWindow: any in: (String | nil) -> any'
      'promptDirect -> self'
      'promptJoin -> self'
      'promptTopic -> self'
      'react: any to: any -> self'
      'react: any to: any in: (String | nil) -> self'
      'reconnect -> self'
      'referenceEntriesOf: any -> OrderedCollection'
      'refresh -> self'
      'rest: any after: Integer -> any'
      'scrollPage: any -> self'
      'select: (String | nil) -> self'
      'send: any inThread: ChatThread -> self'
      'showHelp -> self'
      'sidebarItems -> Array<any>'
      'sidebarOpen: any -> self'
      'stateText -> String'
      'threadRootOf: any in: (String | nil) -> any'
      'wrap: any width: any -> Array | OrderedCollection').
    env classSide: 'ChatTool' sigs: #('defineActions: any -> self'
      'defineKeys: any -> self'
      'openIn: any -> self'
      'openIn: any client: ChatClient -> any'
      'openIn: any host: any port: any nick: any -> self'
      'saveSettings: Array -> self'
      'vatFiles -> Array').
    env class: 'SChannel' ivars: #('name' 'String').
    env class: 'SError' ivars: #('text' 'String').
    env class: 'SLeft' ivars: #('channel' 'String').
    env class: 'SMessage' ivars: #('id' 'Integer'
      'reactions' 'Array').
    env class: 'SMessage' sigs: #('copyWithTarget: any -> self').
    env class: 'SOk' ivars: #('text' 'String').
    env class: 'SPresence' sigs: #('here -> Boolean').
    env class: 'SRefused' ivars: #('reason' 'String').
    env class: 'SWelcome' ivars: #('server' 'String').
    env class: 'SharedChat' ivars: #('log' 'TextView'
      'input' 'LineInput'
      'lines' 'OrderedCollection').
    env class: 'SharedChat' sigs: #('leave -> self'
      'openIn: any room: any address: any name: any -> self'
      'say: any -> self'
      'show: any -> self'
      'stopProcess -> self').
    env class: 'SharedChatModel' ivars: #('messages' 'OrderedCollection').
    env class: 'SharedChatModel' sigs: #('refresh -> self'
      'say: any as: any -> self').
  ]
]

TypeDeclarations subclass: DonneesRegistreTypes [
  declareIn: env [
    env class: 'DataArray' ivars: #('collection' 'Array class | OrderedCollection class').
    env class: 'DataArray' sigs: #('fastStrings: any with: any -> Array | nil'
      'setType: any collection: (Array class | OrderedCollection class) -> self'
      'signature -> String').
    env class: 'DataClassEntry' sigs: #('setClass: any fields: any -> self'
      'shape -> ClassShape').
    env class: 'DataDecoder' ivars: #('registry' 'DataRegistry'
      'objects' 'Dictionary<any, any>'
      'records' 'OrderedCollection<ArrayedCollection>'
      'count' 'Integer'
      'maxObjects' 'Integer'
      'maxValues' 'Integer'
      'maxString' 'Integer'
      'maxArray' 'Integer'
      'shapes' 'Set<any>'
      'descriptions' 'Dictionary<any, any>'
      'migrating' 'Dictionary<any, Array>').
    env class: 'DataDecoder' sigs: #('countValues: any -> self'
      'decodeObject: any as: DataObject -> any'
      'fail: String -> any'
      'hasShape: any entry: any -> Boolean'
      'migrate: any entry: any names: any hash: any -> Boolean'
      'registry: DataRegistry -> self').
    env class: 'DataEncoder' ivars: #('registry' 'DataRegistry'
      'ids' 'IdentityDictionary'
      'next' 'Integer'
      'records' 'OrderedCollection'
      'objects' 'OrderedCollection<any>').
    env class: 'DataEncoder' sigs: #('descriptionsFor: Array<any> -> Array<any>'
      'encode: any as: any -> Array'
      'mark -> Integer'
      'maxArray -> Integer'
      'maxString -> Integer'
      'registry: DataRegistry -> self'
      'rollback: any -> self'
      'shapes -> Array<any>').
    env class: 'DataFloat' sigs: #('min: any max: any -> self').
    env class: 'DataInteger' sigs: #('min: any max: any -> self').
    env class: 'DataNumber' sigs: #('min: any max: any -> self').
    env class: 'DataObject' ivars: #('classes' 'Array | Array<any>'
      'subclasses' 'Boolean').
    env class: 'DataObject' sigs: #('accepts: any -> Boolean'
      'setClasses: (Array | Array<any>) subclasses: Boolean -> self').
    env class: 'DataOptional' sigs: #('signature -> String').
    env class: 'DataRegistry' ivars: #('entries' 'Dictionary'
      'roots' 'Dictionary<any, any>'
      'initRequirement' 'InitRequirement | nil').
    env class: 'DataRegistry' sigs: #('classes -> OrderedCollection<any>'
      'encode: any as: any -> Array'
      'encode: any root: any -> Array'
      'init -> self'
      'unregister: any -> self').
    env classSide: 'DataRegistry' sigs: #('fieldsFromTypesOf: any resolver: BlockClosure -> any').
    env classSide: 'DataType' sigs: #('arrayOf: any -> DataArray'
      'boolean -> DataBoolean'
      'float -> DataFloat'
      'integer -> DataInteger'
      'kindOf: Object class -> DataObject'
      'number -> DataNumber'
      'object: any -> DataObject'
      'oneOf: Collection -> DataObject'
      'optional: any -> DataOptional'
      'orderedOf: any -> DataArray'
      'string -> DataString'
      'symbol -> DataSymbol'
      'union: any -> DataUnion').
    env class: 'DataUnion' sigs: #('first: BlockClosure with: any -> any').
  ]
]

"Bureau-Composants, épique #504 (widgets et mises en page) : classes nouvelles, extraites par
 st typecheck --extract --class … (une option par classe)"
TypeDeclarations subclass: BureauWidgetsTypes [
  declareIn: env [
    env class: 'Accordion' sigs: #('multiple: any -> self'
      'sections -> OrderedCollection<any>'
      'toggled: any -> self').
    env class: 'Adaptive' sigs: #('breakpoint: any -> self'
      'children -> OrderedCollection<any>'
      'layout -> self').
    env class: 'BadgeView' ivars: #('text' 'String'
      'kind' 'Symbol').
    env class: 'BadgeView' sigs: #('drawOn: any -> self'
      'initView -> self'
      'text: any -> self').
    env classSide: 'BadgeView' sigs: #('attrFor: (Symbol | nil) -> any'
      'text: any -> BadgeView').
    env class: 'Breadcrumb' sigs: #('drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'path: any -> self'
      'placement -> OrderedCollection'
      'select: any -> Boolean').
    env classSide: 'Breadcrumb' sigs: #('path: any -> Breadcrumb').
    env class: 'ColorPalette' ivars: #('typed' 'String | nil'
      'onPick' 'BlockClosure').
    env class: 'ColorPalette' sigs: #('drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'initView -> self'
      'pick -> Boolean').
    env class: 'ColorPicker' ivars: #('value' 'Integer').
    env class: 'ColorPicker' sigs: #('closePalette -> Boolean'
      'drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'hex: any -> self'
      'initView -> self'
      'isOpen -> Boolean'
      'openPalette -> Boolean'
      'popupClosed -> self'
      'value: any -> self').
    env classSide: 'ColorPicker' sigs: #('hexOf: (Integer | nil) -> any'
      'nearestIndexOf: (Integer | nil) -> Integer | nil'
      'value: any -> ColorPicker').
    env class: 'ComboBox' ivars: #('restricted' 'Boolean'
      'maxItems' 'Integer'
      'button' 'Boolean').
    env class: 'ComboBox' sigs: #('closeList -> Boolean'
      'focused: any -> self'
      'isOpen -> Boolean'
      'openList -> Boolean'
      'openWith: any -> Boolean'
      'options: any -> self'
      'pick: any -> self'
      'popupClosed -> self'
      'refresh -> self'
      'restricted: any -> self').
    env classSide: 'ComboBox' sigs: #('options: any -> ComboBox').
    env class: 'DatePicker' sigs: #('closeCalendar -> Boolean'
      'date -> Date | nil'
      'date: any -> self'
      'focused: any -> self'
      'isOpen -> Boolean'
      'openCalendar -> Boolean'
      'parse: any -> Date | nil'
      'pick: any -> self'
      'popupClosed -> self').
    env classSide: 'DatePicker' sigs: #('date: any -> DatePicker').
    env class: 'DockPanel' ivars: #('collapsed' 'Boolean').
    env class: 'DockPanel' sigs: #('extent -> Integer'
      'isVertical -> Boolean'
      'setView: any title: any edge: any size: any -> self'
      'size: any -> self').
    env classSide: 'DockPanel' sigs: #('view: any title: any edge: any size: any -> DockPanel').
    env class: 'DockView' ivars: #('panels' 'OrderedCollection').
    env class: 'DockView' sigs: #('add: any title: any edge: any size: any -> DockPanel'
      'center: any -> self'
      'children -> OrderedCollection'
      'collapse: any -> self'
      'dragTo: any -> Boolean'
      'drawOn: any -> self'
      'handleMouse: any -> Boolean'
      'initView -> self'
      'layout -> self'
      'layoutState -> Array<any>'
      'layoutState: any -> self'
      'move: any to: any -> self'
      'regions -> Array').
    env class: 'DragSession' sigs: #('canGoTo: any -> Boolean'
      'moveToX: any y: any -> self'
      'objectFor: any -> nil'
      'setSource: any object: any -> self'
      'targetIn: any atWindowX: any y: any -> Array | nil').
    env classSide: 'DragSession' sigs: #('isTransferable: nil -> Boolean'
      'isTransferable: nil depth: Integer -> Boolean'
      'source: any object: any -> DragSession').
    env class: 'DrawingView' ivars: #('resX' 'Integer'
      'resY' 'Integer'
      'drawn' 'Array | nil').
    env class: 'DrawingView' sigs: #('drawBlock: any -> self'
      'ensureDrawn -> Form | nil'
      'handleMouse: any -> Boolean'
      'initView -> self'
      'pixelOfX: any y: any -> Array'
      'pixelsPerCell: any -> self'
      'redraw -> self').
    "écran natif (épique #522) : forme du pointeur et accessibilité des vues"
    env class: 'View' sigs: #('cursorAtX: Integer y: Integer -> Symbol'
      'a11yRole -> Symbol'
      'a11yName -> any'
      'a11yValue -> any'
      'a11yFlags -> Integer').
    env class: 'TextView' sigs: #('cursorAtX: Integer y: Integer -> Symbol' 'a11yRole -> Symbol' 'a11yValue -> any').
    env class: 'Widget' sigs: #('cursorAtX: Integer y: Integer -> Symbol' 'cursorWhenEnabled -> Symbol').
    env class: 'Button' sigs: #('cursorWhenEnabled -> Symbol' 'a11yRole -> Symbol' 'a11yName -> any').
    env class: 'Checkbox' sigs: #('cursorWhenEnabled -> Symbol' 'a11yRole -> Symbol' 'a11yName -> any' 'a11yFlags -> Integer').
    env class: 'RadioSet' sigs: #('cursorWhenEnabled -> Symbol' 'a11yRole -> Symbol' 'a11yValue -> any').
    env class: 'Select' sigs: #('cursorWhenEnabled -> Symbol' 'a11yRole -> Symbol' 'a11yValue -> any').
    env class: 'Tabs' sigs: #('cursorWhenEnabled -> Symbol').
    env class: 'Collapsible' sigs: #('cursorWhenEnabled -> Symbol').
    env class: 'Label' sigs: #('a11yRole -> Symbol' 'a11yName -> any').
    env class: 'ListView' sigs: #('a11yRole -> Symbol' 'a11yValue -> any').
    env class: 'ProgressBar' sigs: #('a11yRole -> Symbol' 'a11yValue -> any').
    "animations courtes (épique #522, étape 11)"
    env class: 'NativeCellDevice' sigs: #('motionFrames -> Integer'
      'animates -> Boolean'
      'forceMotion: Boolean -> self'
      'framesShown -> Integer'
      'noteMotion: Array -> self'
      'motionArea: Array -> Rect'
      'play: any areas: any before: any -> any'
      'motion: Array frame: Integer of: Integer before: Form after: Form area: Rect -> Form'
      'lastPointerPixels -> Array | nil').
    env classSide: 'NativeCellDevice' sigs: #('isScale: any -> Boolean').
    env class: 'PixelCache' sigs: #('flush -> self').
    env class: 'DisplaySession' sigs: #('beSimulated -> self' 'isSimulated -> Boolean' 'reducedMotion -> Boolean').
    env class: 'UiSettings' sigs: #('motion -> Symbol' 'motion: any -> self').
    env classSide: 'UiSettings' sigs: #('motionModes -> Array').
    env class: 'Desktop' sigs: #('motion: Array -> self' 'dockTileOf: any -> Rect' 'toastRectOf: String -> Rect').
    env class: 'Switch' sigs: #('toggle -> Boolean').
    env class: 'PixelRecorder' ivars: #('width' 'Integer'
      'height' 'Integer'
      'ops' 'OrderedCollection').
    env class: 'PixelRecorder' sigs: #('setWidth: Integer height: Integer -> self'
      'width -> Integer'
      'height -> Integer'
      'bounds -> Rect'
      'ops -> Array'
      'add: Array -> self'
      'fill: Rect color: Integer -> self'
      'fillX: Integer y: Integer width: Integer height: Integer color: Integer -> self'
      'clear: Integer -> self'
      'hline: Integer y: Integer width: Integer color: Integer -> self'
      'vline: Integer y: Integer height: Integer color: Integer -> self'
      'frame: Rect color: Integer -> self'
      'frame: Rect color: Integer width: Integer -> self'
      'text: String x: Integer y: Integer role: Symbol size: Integer color: Integer -> self'
      'text: String x: Integer y: Integer role: Symbol size: Integer color: Integer paper: Integer -> self'
      'draw: Form atX: Integer y: Integer -> self').
    env classSide: 'PixelRecorder' sigs: #('width: Integer height: Integer -> PixelRecorder').
    env class: 'PixelView' ivars: #('drawBlock' 'BlockClosure | nil'
      'mouseBlock' 'BlockClosure | nil'
      'alt' 'String'
      'fallback' 'BlockClosure | nil'
      'ops' 'Array | nil'
      'key' 'Array | nil').
    env class: 'PixelView' sigs: #('initView -> self'
      'drawBlock: any -> self'
      'onMouse: any -> self'
      'alt: String -> self'
      'fallback: any -> self'
      'redraw -> self'
      'pixelWidth -> Integer'
      'pixelHeight -> Integer'
      'ops -> Array'
      'drawOn: any -> any'
      'handleMouse: any -> Boolean').
    env classSide: 'PixelView' sigs: #('draw: any -> PixelView'
      'cellPixels -> Array'
      'color: Symbol -> Integer'
      'dataFor: Rect drawing: any -> Array').
    env class: 'ProseView' ivars: #('text' 'String'
      'caret' 'Integer'
      'anchor' 'Integer'
      'layout' 'Array | nil'
      'layoutKey' 'Array | nil').
    env class: 'ProseView' sigs: #('initView -> self'
      'text -> String'
      'text: String -> self'
      'canFocus -> Boolean'
      'focused: any -> self'
      'caret -> Integer'
      'selection -> Array'
      'selectedText -> String'
      'select: Integer to: Integer -> self'
      'lineHeight -> Integer'
      'bodyFont -> any'
      'headingFont -> any'
      'layout -> Array'
      'layoutWidth: Integer -> Array'
      'wrap: Integer to: Integer font: any width: Integer do: any -> any'
      'xOf: Integer in: Array -> Integer'
      'indexAtX: Integer y: Integer -> Integer'
      'paintOn: PixelRecorder -> self'
      'drawOn: any -> any'
      'cellLines: Integer -> OrderedCollection'
      'pointOf: any -> Array'
      'handleMouse: any -> Boolean'
      'handleKey: Integer -> Boolean'
      'lineOf: Integer -> Array'
      'moveTo: Integer extend: Boolean -> Boolean').
    env classSide: 'ProseView' sigs: #('text: String -> ProseView').
    env class: 'FormLayout' ivars: #('fields' 'OrderedCollection'
      'labelAlign' 'Symbol'
      'rowGap' 'Integer').
    env class: 'FormLayout' sigs: #('children -> OrderedCollection'
      'drawOn: any -> self'
      'initView -> self'
      'invalidNames -> OrderedCollection<any>'
      'isValid -> Boolean'
      'labelAlign: any -> self'
      'labelWidth: any -> self'
      'layout -> self'
      'names -> OrderedCollection<any>'
      'refresh -> self'
      'rowGap: any -> self'
      'values -> Dictionary'
      'widgets -> OrderedCollection<any>').
    env class: 'ImageView' ivars: #('form' 'Form'
      'mode' 'Symbol'
      'alt' 'String').
    env class: 'ImageView' sigs: #('forget -> self'
      'form: any -> self'
      'initView -> self'
      'mode: any -> self'
      'pixelAt: Integer y: Integer in: Rect -> any').
    env classSide: 'ImageView' sigs: #('form: any -> ImageView'
      'placeWidth: any height: any in: any by: any mode: (Symbol | nil) -> Rect').
    env class: 'ListBox' ivars: #('labelBlock' 'BlockClosure'
      'cache' 'Dictionary<any, any>'
      'cursor' 'Integer'
      'top' 'Integer'
      'selection' 'Set | Set<Integer> | Set<any>'
      'anchor' 'Integer'
      'multiple' 'Boolean').
    env class: 'ListBox' sigs: #('changedSelection -> self'
      'count: any item: any -> self'
      'dragObjectAtX: any y: any -> Array | Array<any> | nil'
      'draggable: any -> self'
      'drawOn: any -> self'
      'drop: any atX: any y: any -> Boolean'
      'fetchedCount -> Integer'
      'handleKey: any -> Boolean'
      'initView -> self'
      'isSelected: Integer -> Boolean'
      'itemAt: (Integer | nil) -> any'
      'items: any -> self'
      'labelAt: Integer -> any'
      'labelBlock: any -> self'
      'moveTo: Integer extend: Boolean -> self'
      'onDrop: any -> self'
      'onDrop: any accepts: any -> self'
      'open -> Boolean'
      'reload -> self'
      'selectAllContent -> Boolean'
      'selectedIndices -> Array | Array<Integer> | Array<any>'
      'selectedItems -> Array<any>'
      'toggle: Integer -> self').
    env classSide: 'ListBox' sigs: #('count: any item: any -> ListBox'
      'items: any -> ListBox').
    env class: 'NumberInput' ivars: #('step' 'Integer'
      'decimals' 'Integer').
    env class: 'NumberInput' sigs: #('decimals: any -> self'
      'errorFor: any -> String | nil'
      'min: any max: any -> self'
      'scale -> Number'
      'stepBy: Integer -> Boolean'
      'value: any -> self').
    env class: 'Pagination' ivars: #('page' 'Integer'
      'count' 'Integer').
    env class: 'Pagination' sigs: #('drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'initView -> self'
      'numbers -> OrderedCollection'
      'pages: any -> self'
      'placement -> OrderedCollection').
    env classSide: 'Pagination' sigs: #('pages: any -> Pagination'
      'total: any pageSize: any -> Pagination').
    env class: 'PopupList' ivars: #('items' 'Array'
      'selection' 'Integer'
      'top' 'Integer'
      'rows' 'Integer'
      'onPick' 'BlockClosure').
    env class: 'PopupList' sigs: #('drawOn: any -> self'
      'handleMouse: any -> Boolean'
      'initView -> self'
      'items: any -> self'
      'moveBy: Integer -> self'
      'pick -> Boolean'
      'preferredHeight -> Integer'
      'reveal -> self'
      'selection: Integer -> self').
    env class: 'ScrollBar' ivars: #('total' 'Integer'
      'visible' 'Integer'
      'position' 'Integer'
      'vertical' 'Boolean').
    env class: 'ScrollBar' sigs: #('drawOn: any -> self'
      'handleMouse: any -> Boolean'
      'initView -> self'
      'isNeeded -> Boolean'
      'maxPosition -> Number'
      'position: any -> Boolean'
      'preferredHeight -> Integer | nil'
      'preferredWidth -> Integer | nil'
      'thumb -> Array | nil'
      'total: any visible: any position: any -> self').
    env class: 'Slider' ivars: #('min' 'Integer'
      'max' 'Integer'
      'step' 'Integer'
      'value' 'Integer'
      'vertical' 'Boolean').
    env class: 'Slider' sigs: #('drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'initView -> self'
      'min: any max: any -> self'
      'preferredHeight -> Integer | nil'
      'preferredWidth -> Integer | nil'
      'step: any -> self'
      'stepBy: Integer -> Boolean'
      'value: any -> self').
    env classSide: 'Slider' sigs: #('min: any max: any -> Slider').
    env class: 'ToolItem' ivars: #('label' 'String'
      'toggle' 'Boolean'
      'on' 'Boolean'
      'separator' 'Boolean').
    env class: 'ToolItem' sigs: #('isEnabled -> Boolean'
      'isOn -> Boolean | nil'
      'isToggle -> Boolean'
      'label -> String | nil'
      'press -> Boolean'
      'setAction: any target: any -> self'
      'setLabel: any do: any -> self'
      'setSeparator -> self').
    env classSide: 'ToolItem' sigs: #('action: any target: any -> ToolItem'
      'label: any do: any -> ToolItem'
      'separator -> ToolItem').
    env class: 'Toolbar' ivars: #('items' 'OrderedCollection'
      'cursor' 'Integer').
    env class: 'Toolbar' sigs: #('add: ToolItem -> ToolItem'
      'add: any do: any -> ToolItem'
      'add: any icon: any do: any -> ToolItem'
      'addAction: any target: any -> ToolItem'
      'addSeparator -> ToolItem'
      'addToggle: any do: any -> ToolItem'
      'drawOn: any -> self'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'initView -> self'
      'moveBy: Integer -> Boolean'
      'openOverflow -> Boolean'
      'placement -> Array'
      'pressItem: any -> Boolean').
    env class: 'TreeTable' ivars: #('sortColumn' 'Integer'
      'sortDescending' 'Boolean'
      'col' 'Integer').
    env class: 'TreeTable' sigs: #('columns: any -> self'
      'sortDescending -> Boolean'
      'valueOf: any column: (Integer | nil) -> any'
      'widths -> Array<any>').
    env classSide: 'TreeTable' sigs: #('roots: any children: any columns: any -> Tree').
  ]
]

"Bureau-Composants, épique #504 : méthodes ajoutées aux classes existantes (et quelques autres
 restées sans déclaration), extraites par st typecheck --extract --package Bureau-Composants"
TypeDeclarations subclass: BureauWidgetsExistingTypes [
  declareIn: env [
    env class: 'Button' sigs: #('badge: any -> self'
      'mnemonicSpot -> Array | nil').
    env classSide: 'Constraint' sigs: #('split: any among: OrderedCollection<any> gap: Integer -> Array').
    env class: 'Container' sigs: #('align: any -> self'
      'cross: any align: any avail: any pref: BlockClosure -> Array'
      'cross: any avail: any pref: BlockClosure -> Array'
      'justify: any -> self'
      'positionsOf: Array in: any -> Array').
    env class: 'DataTable' sigs: #('resizeColumn: Integer by: Integer -> self'
      'rowAt: Integer -> any'
      'sortBy: Integer -> self').
    env class: 'Grid' sigs: #('place: any x: any y: any width: any height: any -> self'
      'verticalAlign: any -> self').
    env classSide: 'IdentityKey' sigs: #('on: any -> IdentityKey').
    env classSide: 'Input' sigs: #('suggestions: any -> ComboBox').
    env class: 'PopupMenu' ivars: #('stack' 'OrderedCollection').
    env class: 'RichLabel' sigs: #('canFocus -> Boolean'
      'focused: any -> self'
      'follow: any -> Boolean'
      'handleKey: any -> Boolean'
      'handleMouse: any -> Boolean'
      'links -> OrderedCollection'
      'onLink: any -> self').
    env class: 'SplitView' sigs: #('moveSeparator: Integer to: any -> self').
    env class: 'Tabs' sigs: #('badge: any at: any -> self').
    env class: 'TextView' sigs: #('drop: any atX: any y: any -> Boolean'
      'leftOf: Integer in: any -> any'
      'linesFrom: Integer to: any -> Array'
      'record: Integer to: Integer typing: Boolean during: BlockClosure -> any'
      'rightOf: Integer in: any -> any'
      'tipLinesAtRow: Integer byte: Integer -> Array<any> | nil'
      'wordLeft -> Integer'
      'wordRight -> Integer').
    env class: 'Tree' sigs: #('attrBlock: any -> self'
      'expand: any upTo: any -> self'
      'expandAll -> self'
      'expandToDepth: Integer -> self'
      'expandedKeys -> Array<any>'
      'keyBlock: any -> self'
      'keyOf: any -> IdentityKey'
      'roots: any -> self'
      'selectKey: IdentityKey -> Boolean'
      'selectNode: any -> Boolean').
    env classSide: 'ViewMessage' sigs: #('name: any sender: any data: any -> ViewMessage').
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: TypeDeclarations"
