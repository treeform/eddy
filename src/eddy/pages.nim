import
  std/[times, unicode],
  bumpy, chroma, silky, silky/internal/inputs, vmath,
  documents, editors, lexers, syntaxes

when defined(silkyTesting):
  from silky/semantics import textInputs
else:
  from silky/contexts import textInputs

const
  Colors: array[Token, ColorRGBX] = [
    Plain: rgbx(231, 235, 241, 255),
    Number: rgbx(255, 185, 133, 255),
    StringLiteral: rgbx(176, 221, 146, 255),
    Comment: rgbx(139, 156, 178, 255),
    Variable: rgbx(255, 175, 190, 255),
    Symbol: rgbx(165, 194, 219, 255),
    Highlight: rgbx(255, 209, 130, 255),
    Shadow: rgbx(149, 159, 179, 255),
    Keyword0: rgbx(205, 166, 255, 255),
    Keyword1: rgbx(112, 211, 217, 255),
    Keyword2: rgbx(137, 191, 255, 255),
    Keyword3: rgbx(255, 200, 131, 255),
    Keyword4: rgbx(238, 152, 183, 255),
    Keyword5: rgbx(135, 216, 255, 255),
    Keyword6: rgbx(254, 197, 145, 255),
    Keyword7: rgbx(150, 220, 184, 255),
    Keyword8: rgbx(216, 178, 251, 255),
    Keyword9: rgbx(176, 190, 255, 255)
  ]

proc key(editor: Editor, state: TextBoxState, event: InputEvent) =
  ## Uses Silky's selection and navigation operations on the editable page.
  let
    ctrl = event.super or (event.control and not event.alt)
    word = if defined(macosx): event.alt else: ctrl
    line = defined(macosx) and ctrl
    shift = event.shift
  case event.button
  of KeyBackspace:
    if word:
      state.backspaceWord()
    else:
      state.backspace()
  of KeyDelete:
    if word:
      state.deleteWord()
    else:
      state.delete()
  of KeyEnter:
    state.typeCharacter(Rune(10))
  of KeyLeft:
    if word:
      state.leftWord(shift)
    elif line:
      state.startOfLine(shift)
    else:
      state.left(shift)
  of KeyRight:
    if word:
      state.rightWord(shift)
    elif line:
      state.endOfLine(shift)
    else:
      state.right(shift)
  of KeyUp, KeyHome:
    if (event.button == KeyHome and ctrl) or line:
      state.cursor = 0
      if not shift:
        state.selector = 0
    elif event.button == KeyUp:
      state.up(shift)
    else:
      state.startOfLine(shift)
  of KeyDown, KeyEnd:
    if (event.button == KeyEnd and ctrl) or line:
      state.cursor = state.runes.len
      if not shift:
        state.selector = state.cursor
    elif event.button == KeyDown:
      state.down(shift)
    else:
      state.endOfLine(shift)
  of KeyPageUp:
    state.pageUp(shift)
  of KeyPageDown:
    state.pageDown(shift)
  else:
    if ctrl:
      case event.button
      of KeyA:
        state.selectAll()
      of KeyX:
        editor.execute(Cut)
      of KeyC:
        editor.execute(Copy)
      of KeyV:
        editor.execute(Paste)
      of KeyZ:
        editor.execute(if shift: Redo else: Undo)
      of KeyY:
        editor.execute(Redo)
      else:
        discard

proc process(editor: Editor, state: TextBoxState, event: InputEvent) =
  ## Supplies precise edit boundaries before Silky replaces the selection.
  if event.kind == NativeEdit:
    if editor.active != Body:
      return
    let first = clamp(event.edit.start, 0, state.runes.len)
    state.selector = first
    state.cursor = first + clamp(event.edit.length, 0, state.runes.len - first)
    state.resetBlink()
    if event.edit.kind == SelectText:
      return
  let selection = state.selection
  state.limitHistory()
  let count = state.undoStack.len
  if not state.onInput(state, event):
    case event.kind
    of TextInput:
      state.typeCharacter(event.rune)
    of TextCommit:
      state.pasteText(event.text)
    of NativeEdit:
      state.pasteText(normalizeLineEndings(event.edit.text))
    of InputKind.KeyDown:
      editor.key(state, event)
      if event.button notin {KeyDelete, KeyBackspace, KeyEnter}:
        return
    of InputKind.KeyUp:
      return
  if state.undoStack.len > count:
    editor.syntax.edited(state.runes, selection, state.cursor)

proc pointer(state: TextBoxState, sk: Silky, window: Window, area: Rect) =
  ## Keeps hit testing in the same coordinate system as colored text.
  let
    shift = window.buttonDown[KeyLeftShift] or window.buttonDown[KeyRightShift]
    local = sk.mousePos - area.xy + state.scrollPos
  if sk.buttonPressed[MouseLeft] and sk.mousePos.overlaps(area):
    let now = epochTime()
    if now - state.lastClickTime >= 0.4:
      state.clickCount = 0
    state.lastClickTime = now
    inc state.clickCount
    case state.clickCount
    of 1:
      state.mouseAction(local, shift = shift)
      state.dragging = true
    of 2:
      state.selectWord(local)
    of 3:
      state.selectParagraph(local)
    else:
      state.selectAll()
  if not sk.buttonDown[MouseLeft]:
    state.dragging = false
  elif state.dragging and not sk.buttonPressed[MouseLeft]:
    state.mouseAction(local, click = false, shift = true)

proc visible(state: TextBoxState): HSlice[int, int] =
  ## Finds the visible rows by binary search over Silky's glyph positions.
  var
    first = 0
    last = state.layout.len
  while first < last:
    let mid = (first + last) div 2
    if state.layout[mid].y + state.lineHeight <= state.scrollPos.y:
      first = mid + 1
    else:
      last = mid
  result.a = first
  last = state.layout.len
  while first < last:
    let mid = (first + last) div 2
    if state.layout[mid].y < state.scrollPos.y + state.boxSize.y:
      first = mid + 1
    else:
      last = mid
  result.b = first

proc drawRuns(
  sk: Silky,
  state: TextBoxState,
  origin: Vec2,
  rows: HSlice[int, int],
  tokens: openArray[Token]
) =
  ## Emits only visible runs, reusing the layout for wrap and tab positions.
  let
    left = state.scrollPos.x
    right = left + state.boxSize.x
  var
    buffer: string
    i = rows.a
  while i < rows.b:
    let cell = state.layout[i]
    if cell.x + cell.w <= left or cell.x >= right or cell.w <= 0:
      inc i
      continue
    let kind = if tokens.len == 0: Plain else: tokens[i]
    buffer.setLen(0)
    while i < rows.b and state.layout[i].y == cell.y and
      state.layout[i].x < right and state.runes[i] != Rune(10) and
      (tokens.len == 0 or tokens[i] == kind):
        buffer.add(state.runes[i])
        inc i
    discard sk.drawText(
      "Editor",
      buffer,
      origin + cell.xy,
      Colors[kind],
      clip = false
    )

proc publish(
  editor: Editor,
  sk: Silky,
  area: Rect,
  caret: Rect,
  rows: HSlice[int, int]
) =
  ## Publishes native editing and IME coordinates for the visible page.
  let
    layer = sk.currentDrawLayer()
    mark = sk.vertexMark()
    selection = Body.box.selection
    bounds = rect(caret.xy * sk.uiScale, caret.wh * sk.uiScale)
  var input = TextInputState(
    id: $Body,
    text: editor.values[Body],
    selectionStart: selection.a,
    selectionEnd: selection.b,
    visibleStart: rows.a,
    visibleEnd: rows.b,
    bounds: rect(area.xy * sk.uiScale, area.wh * sk.uiScale),
    multiline: true
  )
  when compiles(input.caret):
    input.caret = bounds
  sk.textInputs.publishImeCaret(bounds, layer, mark)
  sk.textInputs.publishTextInput(input, layer, mark)

proc page*(editor: Editor, sk: Silky, window: Window, outer: Rect) =
  ## Renders a Silky text box with per-run colors and shared edit geometry.
  let
    state = Body.box
    font = sk.atlas.fonts["Editor"]
    area = rect(outer.xy + vec2(15), max(outer.wh - vec2(30), vec2(1)))
  state.boxSize = area.wh
  state.wordWrap = editor.wrap

  proc layout() =
    ## Refreshes positions only when the document or its metrics changed.
    state.computeLayout(font, area.w)
    editor.pageFont = font
    editor.pageWidth = state.innerWidth()

  if state.dirty or state.lastMaxWidth != area.w or
    editor.pageFont != font or editor.pageWrap != editor.wrap:
      editor.pageWrap = editor.wrap
      layout()
  if sk.mousePos.overlaps(outer) and window.scrollDelta.y != 0:
    state.scrollBy(window.scrollDelta.y * ScrollSpeed, area.h)
  state.pointer(sk, window, area)
  sk.textInputs.submitInput(window, $Body, state.focused, true)
  if state.focused:
    let events = sk.textInputs.takeInput()
    for event in events:
      if state.dirty and event.kind == InputKind.KeyDown:
        layout()
      editor.process(state, event)
    if events.len > 0:
      if state.dirty:
        layout()
      editor.values[Body] = state.getText()
      state.scrollToCursor()
  let
    maxY = max(0'f, state.innerHeight - area.h)
    maxX = max(0'f, editor.pageWidth + CursorWidth - area.w)
  state.scrollPos.y = clamp(state.scrollPos.y, 0, maxY)
  state.scrollPos.x = clamp(state.scrollPos.x, 0, maxX)
  if editor.wrap:
    state.scrollPos.x = 0
  let
    origin = area.xy - state.scrollPos
    rows = state.visible()
    selection = state.selection
  sk.pushClipRect(area)
  if selection.a < rows.b and selection.b > rows.a:
    for r in getSelectionRects(
      state.layout,
      max(rows.a, selection.a),
      min(rows.b, selection.b)
    ):
      sk.drawRect(origin + r.xy, r.wh, rgbx(47, 83, 148, 165))
  sk.drawRuns(state, origin, rows, editor.syntax.cache.tokens)
  if state.focused:
    let
      local = state.locationRect(state.cursor)
      caret = rect(origin + local.xy, local.wh)
    if state.cursorVisible:
      sk.drawRect(caret.xy, caret.wh, Colors[Plain])
    sk.requestCursorFrame(window, state, area)
    editor.publish(sk, area, caret, rows)
  sk.popClipRect()
  sk.drawScrollbars(
    state,
    window,
    outer,
    area,
    sk.mousePos,
    sk.clipRect,
    editor.pageWidth
  )
