import
  std/[os, strutils, unicode],
  silky, silky/internal/inputs,
  documents, slices, syntaxes, viewers

const
  AppName* = "Eddy"
  OffId* = "-off"
  MinZoom* = 50
  MaxZoom* = 250
  ZoomStep* = 10
  ToastDuration = 3000
  MaxUndoSteps = 256
  MaxUndoRunes = 8 * 1024 * 1024

type
  Field* = enum
    Body, Query, Replacement, Filter

  Command* = enum
    Idle, NewFile, OpenFile, SaveFile, SaveAs, ReloadFile, Quit,
    Undo, Redo, Cut, Copy, Paste, Delete, SelectAll,
    Find, FindNext, FindPrevious, ShowReplace, Replace, ReplaceAll,
    WordWrap, ToggleSpecials, ToggleSyntax, ChooseLanguage, ApplyLanguage,
    ZoomIn, ZoomOut, ResetZoom, Escape, DiscardChanges

  Menu* = enum
    Closed, FileMenu, EditMenu, SearchMenu, ViewMenu

  Picker* = object
    previous*: Field
    rows*: seq[string]
    selected*, offset*: int
    query*: string

  Editor* = ref object
    sessionReadOnly: bool
    doc*: Document
    viewer*: Viewer
    syntax*: Syntax
    picker*: Picker
    pageFont*: FontAtlas
    pageWidth*: float32
    pageWrap*: bool
    zoom*: int
    zoomUntil*: int64
    values*: array[Field, string]
    active*: Field
    menu*: Menu
    wrap*, showSpecials*, finding*, replacing*, missed*, done*: bool
    command*, pending*, pressed*: Command
    openPath*, error*: string

proc box*(field: Field): TextBoxState =
  ## Returns the Silky input named for this field.
  textBoxStates[$field]

proc readOnly*(editor: Editor): bool =
  ## Applies the launch flag to every document, including later opens.
  editor.sessionReadOnly or editor.doc.large

proc dirty*(editor: Editor): bool =
  ## Includes undo and redo when comparing the buffer with its last save.
  not editor.readOnly and editor.values[Body] != editor.doc.text

proc allowed*(editor: Editor, command: Command): bool =
  ## Keeps Find editable and reserves layout restrictions for mapped files.
  case command
  of ReloadFile:
    editor.doc.path.len > 0
  of SaveFile, SaveAs, ShowReplace, Replace, ReplaceAll:
    not editor.readOnly
  of Undo, Redo, Cut, Paste, Delete:
    editor.active != Body or not editor.readOnly
  of WordWrap, ToggleSyntax, ChooseLanguage, ApplyLanguage:
    not editor.doc.large
  else:
    true

proc name*(editor: Editor): string =
  ## Identifies the document in the unsaved changes prompt.
  if editor.doc.path.len == 0:
    "Untitled"
  else:
    editor.doc.path.extractFilename()

proc windowTitle*(editor: Editor): string {.raises: [].} =
  ## Shows the full document path with the home directory shortened to ~.
  var path = editor.doc.path
  if path.len == 0:
    return AppName
  if not path.isAbsolute:
    try:
      path = getCurrentDir() / path
    except OSError:
      # Keep the original name if the working directory was removed.
      return AppName & " " & path
  path.normalizePath()
  # An unset HOME can leave getHomeDir with just a directory separator.
  var home = getHomeDir().normalizedPath()
  if home.isAbsolute and home != $DirSep:
    home.normalizePathEnd(trailingSep = true)
    if path.startsWith(home):
      path = "~" / path[home.len .. ^1]
  AppName & " " & path

proc lineColumn*(state: TextBoxState): tuple[line, column: int] =
  ## Counts Unicode characters and hard line breaks from one.
  result = (1, 1)
  for i in 0 ..< state.cursor:
    if state.runes[i] == Rune(10):
      inc result.line
      result.column = 1
    else:
      inc result.column

proc limitHistory*(state: TextBoxState) =
  ## Caps Silky's full-buffer snapshots by count and total rune storage.
  var
    first = state.undoStack.len
    budget = MaxUndoRunes
  while first > 0 and state.undoStack.len - first < MaxUndoSteps:
    budget -= state.undoStack[first - 1][0].len
    if budget < 0:
      break
    dec first
  if first > 0:
    state.undoStack = state.undoStack[first .. ^1]

proc shortcut(event: InputEvent, field: Field): Command =
  ## Leaves ordinary typing, editing and navigation to Silky.
  if event.button == KeyEscape:
    return Escape
  if event.button == KeyF3 or
    (field == Query and event.button in {KeyEnter, NumpadEnter}):
      return if event.shift: FindPrevious else: FindNext
  if field == Replacement and event.button in {KeyEnter, NumpadEnter}:
    return Replace
  if event.alt and not event.control and event.button == KeyZ:
    if not defined(macosx) or event.super:
      return WordWrap
  if event.super or (event.control and not event.alt):
    case event.button
    of KeyEqual, NumpadAdd, NumpadEqual:
      return ZoomIn
    of KeyMinus, NumpadSubtract:
      return ZoomOut
    of Key0, Numpad0:
      return ResetZoom
    of KeyI:
      if event.shift:
        return ToggleSpecials
    of KeyL:
      if event.shift:
        return ChooseLanguage
    of KeyN:
      return NewFile
    of KeyO:
      return OpenFile
    of KeyR:
      return ReloadFile
    of KeyS:
      return if event.shift: SaveAs else: SaveFile
    of KeyW, KeyQ:
      return Quit
    of KeyF:
      return if event.alt: ShowReplace else: Find
    of KeyH:
      return ShowReplace
    of KeyG:
      return if event.shift: FindPrevious else: FindNext
    else:
      discard

proc filterLanguages*(editor: Editor) =
  ## Searches all labels and places suggested languages above the others.
  let query = editor.values[Filter].toLowerAscii()
  editor.picker.query = editor.values[Filter]
  editor.picker.offset = 0
  editor.picker.selected = 0
  editor.picker.rows.setLen(0)
  if "automatic".startsWith(query):
    editor.picker.rows.add("")
  if "off".startsWith(query):
    editor.picker.rows.add(OffId)
  editor.picker.rows.add(editor.syntax.choices(query))

proc openPicker(editor: Editor) =
  ## Captures the filter without changing the document or search selection.
  editor.picker = Picker(previous: editor.active)
  editor.active = Filter
  editor.values[Filter] = ""
  Filter.box.setText("")
  Filter.box.undoStack.setLen(0)
  Filter.box.redoStack.setLen(0)
  editor.filterLanguages()

proc closePicker(editor: Editor) =
  ## Restores focus to the field used before the picker opened.
  editor.active = editor.picker.previous
  Filter.box.focused = false

proc execute*(editor: Editor, command: Command, path = "")
  ## Runs a command with a resolved filename, leaving canceled dialogs alone.

proc handle(
  editor: Editor,
  field: Field,
  state: TextBoxState,
  event: InputEvent
): bool =
  ## Preserves event order and defers file dialogs until after the frame.
  if field != Body:
    state.limitHistory()
  let target = editor.active
  if target == Body and editor.readOnly:
    if event.kind in {TextInput, TextCommit, NativeEdit}:
      return true
    if event.kind == InputKind.KeyDown and event.button in {
      KeyTab, KeyEnter, NumpadEnter, KeyBackspace, KeyDelete
    }:
      return true
  if target != field and event.kind in {TextInput, TextCommit}:
    # A shortcut and the first typed characters can share an input batch.
    let
      text = if event.kind == TextInput: $event.rune else: event.text
      selection = target.box.selection
    target.box.pasteText(normalizeLineEndings(text))
    if target == Body:
      editor.syntax.edited(target.box.runes, selection, target.box.cursor)
    editor.values[target] = target.box.getText()
    return true
  case event.kind
  of InputKind.KeyDown:
    if target == Filter:
      if event.button in {KeyEnter, NumpadEnter, KeyUp, KeyDown}:
        editor.values[Filter] = Filter.box.getText()
        if editor.picker.query != editor.values[Filter]:
          editor.filterLanguages()
      case event.button
      of KeyEscape:
        editor.command = Escape
      of KeyEnter, NumpadEnter:
        editor.command = ApplyLanguage
      of KeyUp, KeyDown:
        let delta = if event.button == KeyUp: -1 else: 1
        editor.picker.selected = clamp(
          editor.picker.selected + delta,
          0,
          max(0, editor.picker.rows.high)
        )
      else:
        return field != Filter
      return true
    if target != field:
      return true
    let command = shortcut(event, target)
    if not editor.allowed(command):
      return true
    if command in {Find, ShowReplace, Escape, ChooseLanguage} or
      command in {ZoomIn .. ResetZoom}:
        editor.execute(command)
        return true
    if command != Idle:
      editor.command = command
      return true
    if event.button == KeyTab:
      if field == Body:
        state.typeCharacter(Rune(9))
      elif editor.replacing:
        editor.active = if field == Query: Replacement else: Query
      else:
        editor.active = Body
      return true
    if event.button == NumpadEnter and field == Body:
      state.typeCharacter(Rune(10))
      return true
  of NativeEdit:
    return target != field
  of TextCommit:
    if '\r' in event.text:
      state.pasteText(normalizeLineEndings(event.text))
      return true
  else:
    discard

proc register(editor: Editor, field: Field) =
  ## Installs one input hook with a stable field identifier.
  let state = TextBoxState(
    singleLine: field != Body,
    enabled: field != Body or not editor.readOnly
  )
  state.onInput = proc(state: TextBoxState, event: InputEvent): bool =
    ## Handles shortcuts for the field that received this event.
    editor.handle(field, state, event)
  textBoxStates[$field] = state

proc newEditor*(readOnly = false): Editor =
  ## Creates a blank document with its search and language fields.
  result = Editor(syntax: newSyntax(), sessionReadOnly: readOnly, zoom: 100)
  for field in Field:
    result.register(field)

proc close*(editor: Editor) =
  ## Releases input callbacks and buffers from Silky's widget registry.
  for field in Field:
    textBoxStates.del($field)
  editor.viewer = Viewer()
  editor.doc = Document()

proc reset(editor: Editor, doc: Document, change = Opened) =
  ## Replaces the buffer and undo history, keeping the view on reload.
  let
    previous = Body.box
    sameMode = change == Reloaded and editor.doc.large == doc.large
  var viewer: Viewer
  if doc.large:
    # Fetch the new page before releasing the previous document.
    if sameMode:
      viewer.offset = min(editor.viewer.offset, doc.byteSize)
      viewer.placement = AtTop
    viewer.page = doc.readWindow(viewer.offset)
  editor.doc = doc
  editor.viewer = move(viewer)
  editor.values[Body] = doc.text
  editor.active = Body
  editor.finding = false
  editor.replacing = false
  editor.missed = false
  editor.register(Body)
  let state = Body.box
  if doc.large:
    state.setText(editor.viewer.page.text)
    editor.syntax.associate("", "", [], Opened)
    state.cursor = editor.viewer.page.runeIndex(editor.viewer.offset)
    state.selector = state.cursor
  else:
    state.setText(doc.text)
    editor.syntax.associate(doc.path, doc.text, state.runes, change)
    state.cursor = 0
    state.selector = 0
    if sameMode:
      state.cursor = min(previous.cursor, state.runes.len)
      state.selector = min(previous.selector, state.runes.len)
      state.scrollPos = previous.scrollPos

proc search(editor: Editor, backwards = false) =
  ## Finds a literal match in either direction, wrapping once at the ends.
  let
    query = editor.values[Query]
    state = Body.box
    selection = state.selection
  if query.len == 0:
    editor.finding = true
    editor.active = Query
    return
  if editor.doc.large:
    editor.finding = true
    editor.viewer.find(editor.doc, state, query, backwards)
    return
  let text = editor.values[Body]
  var pos = -1
  if backwards:
    let stop = text.runeOffset(selection.a)
    if stop >= query.len:
      pos = text.rfind(query, last = stop - 1)
    if pos < 0:
      pos = text.rfind(query)
  else:
    let start = text.runeOffset(selection.b)
    if start >= 0:
      pos = text.find(query, start = start)
    if pos < 0:
      pos = text.find(query)
  editor.missed = pos < 0
  if editor.missed:
    editor.finding = true
  else:
    state.selector = text[0 ..< pos].runeLen
    state.cursor = state.selector + query.runeLen
    state.scrollToCursor()
    state.resetBlink()

proc changeMatches(editor: Editor, all: bool) =
  ## Replaces a selected match or all matches as one undoable operation.
  let
    state = Body.box
    query = editor.values[Query]
    replacement = editor.values[Replacement]
  if query.len == 0:
    editor.active = Query
    return
  if all:
    let text = editor.values[Body]
    editor.missed = query notin text
    if not editor.missed and query != replacement:
      state.undoSave()
      state.setText(text.replace(query, replacement), preserveSelection = true)
      state.selector = state.cursor
      editor.syntax.restored(state.undoStack[^1][0], state.runes)
      editor.values[Body] = state.getText()
  else:
    if state.copyText() == query:
      let selection = state.selection
      state.typeCharacters(replacement)
      editor.syntax.edited(state.runes, selection, state.cursor)
      editor.values[Body] = state.getText()
    editor.search()

proc edit(editor: Editor, command: Command) =
  ## Uses Silky's editing operations for the active field's menu commands.
  let
    state = editor.active.box
    count = state.undoStack.len
    selection = state.selection
  case command
  of Undo:
    state.undo()
  of Redo:
    state.redo()
  of Cut, Copy:
    let text = if command == Cut: state.cutText() else: state.copyText()
    if text.len > 0:
      setClipboardString(text)
  of Paste:
    let text = getClipboardString()
    if text.len > 0:
      state.pasteText(normalizeLineEndings(text))
  of Delete:
    if state.cursor != state.selector:
      state.delete()
  of SelectAll:
    state.selectAll()
  else:
    discard
  if editor.readOnly and editor.active == Body:
    return
  if editor.active == Body and count != state.undoStack.len:
    case command
    of Undo:
      editor.syntax.restored(state.redoStack[^1][0], state.runes)
    of Redo:
      editor.syntax.restored(state.undoStack[^1][0], state.runes)
    else:
      editor.syntax.edited(state.runes, selection, state.cursor)
  editor.values[editor.active] = state.getText()
  state.scrollToCursor()
  state.resetBlink()

proc finish(editor: Editor, command: Command) =
  ## Commits a document transition only after any required save succeeds.
  case command
  of NewFile:
    editor.reset(Document())
  of OpenFile:
    editor.reset(loadDocument(editor.openPath))
  of ReloadFile:
    editor.reset(loadDocument(editor.doc.path), Reloaded)
  of Quit:
    editor.done = true
  else:
    discard

proc execute*(editor: Editor, command: Command, path = "") =
  ## Guards pending changes before updating the editor or its file.
  let menu = editor.menu
  editor.menu = Closed
  if not editor.allowed(command):
    return
  if editor.active == Filter:
    if command == ApplyLanguage:
      if editor.picker.rows.len == 0:
        return
      let id = editor.picker.rows[editor.picker.selected]
      if id == OffId:
        if editor.syntax.enabled:
          editor.syntax.toggle(Body.box.runes)
      else:
        editor.syntax.choose(id, Body.box.runes)
    editor.closePicker()
    if command in {Escape, ApplyLanguage, ChooseLanguage}:
      return
  if command == Escape:
    if menu == Closed:
      if editor.pending != Idle or editor.error.len > 0:
        editor.error = ""
        editor.pending = Idle
      else:
        editor.finding = false
        editor.viewer.cancel()
        editor.replacing = false
        editor.missed = false
        editor.active = Body
    return
  if editor.error.len > 0 or
    (editor.pending == ReloadFile and command != DiscardChanges) or
    (editor.pending != Idle and command notin {DiscardChanges, SaveFile}):
      return
  try:
    case command
    of NewFile, OpenFile, ReloadFile, Quit:
      if command == OpenFile:
        if path.len == 0:
          return
        editor.openPath = path
      if editor.dirty:
        editor.pending = command
      else:
        editor.finish(command)
    of SaveFile, SaveAs, DiscardChanges:
      let pending = editor.pending
      editor.pending = Idle
      if command != DiscardChanges:
        let target =
          if command == SaveFile and editor.doc.path.len > 0:
            editor.doc.path
          else:
            path
        if target.len == 0:
          return
        editor.doc.save(target, editor.values[Body])
        editor.syntax.associate(target, editor.doc.text, Body.box.runes, Saved)
      editor.finish(pending)
    of Undo .. SelectAll:
      editor.edit(command)
    of Find, ShowReplace:
      editor.finding = true
      editor.replacing = command == ShowReplace
      editor.missed = false
      editor.active = Query
      let selected = Body.box.copyText()
      if selected.len > 0 and '\n' notin selected:
        editor.values[Query] = selected
        Query.box.setText(selected)
      Query.box.selectAll()
    of FindNext, FindPrevious:
      editor.search(command == FindPrevious)
    of Replace, ReplaceAll:
      editor.changeMatches(command == ReplaceAll)
    of WordWrap:
      editor.wrap = not editor.wrap
    of ToggleSpecials:
      editor.showSpecials = not editor.showSpecials
    of ZoomIn, ZoomOut, ResetZoom:
      let previous = editor.zoom
      editor.zoom =
        case command
        of ZoomIn: min(MaxZoom, editor.zoom + ZoomStep)
        of ZoomOut: max(MinZoom, editor.zoom - ZoomStep)
        else: 100
      if editor.zoom != previous:
        editor.zoomUntil = frameMilliseconds() + ToastDuration
    of ChooseLanguage:
      editor.openPicker()
    of ToggleSyntax:
      editor.syntax.toggle(Body.box.runes)
    of Idle, Escape, ApplyLanguage:
      discard
  except EddyError as error:
    if command in {FindNext, FindPrevious}:
      editor.viewer.cancel()
      editor.finding = false
      editor.active = Body
    editor.error = error.msg
