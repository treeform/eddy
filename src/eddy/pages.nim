import
  std/[times, unicode],
  bumpy, chroma, silky, silky/internal/inputs, vmath,
  documents, editors, lexers, slices, syntaxes, viewers

from std/strutils import toHex

when defined(silkyTesting):
  from silky/semantics import textInputs
else:
  from silky/contexts import textInputs

const
  MarkColor = rgbx(129, 155, 180, 255)
  CodeColor = rgbx(151, 223, 204, 255)
  CodeBackground = rgbx(36, 76, 76, 255)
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

type
  Special* = enum
    Ordinary, SpaceMark, TabMark, ParagraphMark, UnicodeBox

proc zoomStyle*(name: string, zoom: int): string =
  ## Keeps the original font names for the default text size.
  if zoom == 100: name else: name & $zoom

proc special*(font: FontAtlas, rune: Rune): Special {.inline.} =
  ## Classifies invisible characters and glyphs missing after layout.
  case rune.int
  of 9: TabMark
  of 10: ParagraphMark
  of 32: SpaceMark
  of 33 .. 126: Ordinary
  of 0 .. 8, 11 .. 31, 127 .. 160, 0xAD, 0x34F, 0x61C, 0x1680,
    0x180B .. 0x180F, 0x2000 .. 0x200F, 0x2028 .. 0x202F, 0x205F .. 0x206F,
    0x2800, 0x3000, 0xFE00 .. 0xFE0F, 0xFEFF, 0xFFF9 .. 0xFFFB,
    0xE0000 .. 0xE007F, 0xE0100 .. 0xE01EF:
      UnicodeBox
  else:
    if rune in font.lookup.entries: Ordinary else: UnicodeBox

proc drawCode(
  sk: Silky,
  cell: Rect,
  rune: Rune,
  selected: bool,
  style: string,
  scale: float32
) =
  ## Fits two or three pairs of hexadecimal digits into a single text cell.
  let
    pairs = if rune.int > 0xFFFF: 3 else: 2
    hex = rune.int.toHex(pairs * 2)
    step = (if pairs == 3: 6'f else: 7'f) * scale
    inset = (cell.h - step * pairs.float32) / 2
    background = if selected: rgbx(50, 93, 159, 255) else: CodeBackground
  sk.drawRect(cell.xy + vec2(0.3, 0.5), cell.wh - vec2(0.6, 1), background)
  for i in 0 ..< pairs:
    discard sk.drawText(
      style,
      hex[i * 2 .. i * 2 + 1],
      cell.xy + vec2(0.6 * scale, inset + i.float32 * step - 0.5 * scale),
      CodeColor,
      clip = false
    )

proc codeHint(sk: Silky, area: Rect, rune: Rune) =
  ## Shows the full code point at normal size without covering its cell.
  let
    digits =
      if rune.int <= 0xFFFF: 4
      elif rune.int <= 0xFFFFF: 5
      else: 6
    label = "U+" & rune.int.toHex(digits)
    size = sk.getTextSize("Editor", label) + vec2(16, 8)
    x = min(sk.mousePos.x + 12, area.x + area.w - size.x)
    y =
      if sk.mousePos.y - 20 - size.y >= area.y:
        sk.mousePos.y - 20 - size.y
      else:
        sk.mousePos.y + 20
    pos = vec2(max(area.x, x), y)
  sk.drawRect(pos, size, CodeBackground)
  discard sk.drawText(
    "Editor",
    label,
    pos + vec2(8, 4),
    CodeColor,
    clip = false
  )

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
    if editor.active != Body or editor.readOnly:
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
  tokens: openArray[Token],
  showSpecials: bool,
  zoom: int
): int =
  ## Emits visible runs and returns the index of a hovered Unicode box.
  result = -1
  let
    left = state.scrollPos.x
    right = left + state.boxSize.x
    style = sk.textStyle
    font = sk.atlas.fonts[style]
    hex = "Hex".zoomStyle(zoom)
    scale = zoom.float32 / 100
    advance = font.entries[" "][0].advance
    selection = state.selection
  var
    buffer: string
    i = rows.a
  while i < rows.b:
    let cell = state.layout[i]
    if state.runes[i] == Rune(10):
      # A real line break has a position but no advance in Silky's layout.
      if showSpecials and cell.x + advance > left and cell.x < right:
        discard sk.drawText(
          style,
          "¶",
          origin + cell.xy,
          MarkColor,
          clip = false
        )
      inc i
      continue
    if cell.x + cell.w <= left or cell.x >= right or cell.w <= 0:
      inc i
      continue
    let kind = if tokens.len == 0: Plain else: tokens[i]
    buffer.setLen(0)
    while i < rows.b and state.layout[i].y == cell.y and
      state.layout[i].x < right and state.runes[i] != Rune(10) and
      (tokens.len == 0 or tokens[i] == kind):
        var rune = state.runes[i]
        if showSpecials:
          let
            box = state.layout[i]
            pos = origin + box.xy
          case font.special(rune)
          of SpaceMark:
            discard sk.drawText(style, "·", pos, MarkColor, clip = false)
          of TabMark:
            let center = pos + vec2((box.w - advance) / 2, 0)
            discard sk.drawText(
              style,
              "→",
              center,
              MarkColor,
              clip = false
            )
          of UnicodeBox:
            let bounds = rect(pos, box.wh)
            let selected = i >= selection.a and i < selection.b
            sk.drawCode(bounds, rune, selected, hex, scale)
            if sk.mousePos.overlaps(bounds):
              result = i
            # Leave a blank in the draw buffer to align the following glyph.
            rune = Rune(32)
          of Ordinary, ParagraphMark:
            discard
        buffer.add(rune)
        inc i
    discard sk.drawText(
      style,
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

proc browse(
  editor: Editor,
  state: TextBoxState,
  event: InputEvent,
  height: float32
) =
  ## Routes mapped navigation without passing edits into the document.
  if state.onInput(state, event) or event.kind != InputKind.KeyDown:
    return
  let ctrl = event.super or (event.control and not event.alt)
  case event.button
  of KeyHome, KeyEnd, KeyUp, KeyDown:
    let first = event.button in {KeyHome, KeyUp}
    if event.button in {KeyHome, KeyEnd} or ctrl:
      editor.viewer.seek(
        editor.doc,
        state,
        if first: 0 else: editor.doc.byteSize
      )
    else:
      state.scrollBy(if first: -state.lineHeight else: state.lineHeight, height)
  of KeyPageUp, KeyPageDown:
    let step = max(state.lineHeight, height - state.lineHeight)
    state.scrollBy(if event.button == KeyPageUp: -step else: step, height)
  of KeyC:
    if ctrl:
      editor.execute(Copy)
  of KeyA:
    if ctrl:
      state.selectAll()
  else:
    discard

proc position(
  editor: Editor,
  state: TextBoxState,
  area: Rect
) =
  ## Applies a requested file position after local glyph layout is known.
  let
    target = state.locationRect(state.selector)
    shift =
      if editor.viewer.placement == AtMatch:
        max(0'f, (area.h - state.lineHeight) / 2)
      else:
        0'f
    limit = max(0'f, state.innerHeight - area.h)
  state.scrollPos.y = clamp(target.y - shift, 0, limit)
  editor.viewer.placement = Stationary

proc fileScrollbar(
  editor: Editor,
  sk: Silky,
  state: TextBoxState,
  outer: Rect
): bool =
  ## Uses estimated rows for thumb size and exact byte ratios for seeking.
  let
    track = rect(outer.x + outer.w - 14, outer.y, 14, max(1'f, outer.h))
    size = editor.doc.byteSize
    rows = state.boxSize.y / max(1'f, state.lineHeight)
    estimate = rows * EstimatedColumns.float32 / size.float32
    thumb = min(track.h, max(26'f, track.h * estimate))
    travel = track.h - thumb
    atEnd = editor.viewer.page.offsets[^1] == size and
      state.scrollPos.y + state.boxSize.y >= state.innerHeight - 0.5'f
    fraction =
      if atEnd: 1.0
      else: editor.viewer.offset.float / size.float
    inside = sk.mousePos.overlaps(track)
  var y = track.y + fraction.float32 * travel
  if inside and sk.buttonPressed[MouseLeft]:
    editor.viewer.dragging = true
    editor.viewer.grab =
      if sk.mousePos.y in y .. y + thumb:
        sk.mousePos.y - y
      else:
        thumb / 2
  if not sk.buttonDown[MouseLeft]:
    editor.viewer.dragging = false
  if editor.viewer.dragging and travel > 0:
    let
      top = sk.mousePos.y - track.y - editor.viewer.grab
      ratio = clamp(top.float / travel.float, 0.0, 1.0)
      offset = int(ratio * size.float)
    y = track.y + ratio.float32 * travel
    if offset != editor.viewer.offset:
      editor.viewer.seek(editor.doc, state, offset)
      result = true
  let color =
    if inside or editor.viewer.dragging:
      sk.cursor = Cursor(kind: PointerCursor)
      rgbx(147, 162, 185, 255)
    else:
      rgbx(100, 113, 133, 255)
  sk.drawRect(track.xy, track.wh, rgbx(32, 36, 45, 255))
  sk.drawRect(vec2(track.x + 3, y), vec2(8, thumb), color)

proc page*(editor: Editor, sk: Silky, window: Window, outer: Rect) =
  ## Renders a Silky text box with per-run colors and shared edit geometry.
  let
    state = Body.box
    mapped = editor.doc.large
    zoom = editor.zoom
    font = sk.atlas.fonts[sk.textStyle]
    area = rect(outer.xy + vec2(15), max(outer.wh - vec2(30), vec2(1)))
  state.boxSize = area.wh
  state.wordWrap = mapped or editor.wrap

  proc layout() =
    ## Refreshes positions only when the document or its metrics changed.
    state.computeLayout(font, area.w)
    editor.pageFont = font
    editor.pageWidth = if mapped: area.w else: state.innerWidth()

  if editor.pageFont != font and not state.dirty and state.layout.len > 0:
    # Keep the top visible row anchored even when the caret is offscreen.
    let
      anchor = state.visible().a
      dy = state.scrollPos.y - state.locationRect(anchor).y
      ratio = font.lineHeight / state.lineHeight
      viewport = rect(state.scrollPos, area.wh)
      caretVisible = state.locationRect(state.cursor).xy.overlaps(viewport)
    layout()
    state.scrollPos.x *= ratio
    state.scrollPos.y = state.locationRect(anchor).y + dy * ratio
    if caretVisible and not mapped:
      state.scrollToCursor()
  elif state.dirty or state.lastMaxWidth != area.w or
    editor.pageFont != font or editor.pageWrap != state.wordWrap:
      editor.pageWrap = state.wordWrap
      layout()
  if mapped and editor.viewer.placement != Stationary:
    editor.position(state, area)
  if sk.mousePos.overlaps(outer) and window.scrollDelta.y != 0:
    state.scrollBy(window.scrollDelta.y * ScrollSpeed, area.h)
  state.pointer(sk, window, area)
  sk.textInputs.submitInput(window, $Body, state.focused, state.enabled)
  if state.focused:
    let
      events = sk.textInputs.takeInput()
      cursor = state.cursor
    for event in events:
      if state.dirty and event.kind == InputKind.KeyDown:
        layout()
      if mapped:
        editor.browse(state, event, area.h)
      else:
        editor.process(state, event)
    if not mapped and events.len > 0:
      let reveal = state.dirty or cursor != state.cursor
      if state.dirty:
        layout()
      if state.enabled:
        editor.values[Body] = state.getText()
      if reveal:
        state.scrollToCursor()
  if mapped:
    if editor.viewer.placement != Stationary:
      if state.dirty:
        layout()
      editor.position(state, area)
    let
      rows = state.visible()
      dy = state.scrollPos.y - state.locationRect(rows.a).y
    if editor.viewer.recenter(editor.doc, state, rows):
      layout()
      let anchor = editor.viewer.page.runeIndex(editor.viewer.offset)
      state.scrollPos.y = state.locationRect(anchor).y + dy
    if editor.fileScrollbar(sk, state, outer):
      if state.dirty:
        layout()
      editor.position(state, area)
  let
    # Allow horizontal scrolling past the last glyph to reveal its line break.
    width =
      if editor.showSpecials and not state.wordWrap:
        editor.pageWidth + font.entries[" "][0].advance
      else:
        editor.pageWidth
    maxY = max(0'f, state.innerHeight - area.h)
    maxX = max(0'f, width + CursorWidth - area.w)
  state.scrollPos.y = clamp(state.scrollPos.y, 0, maxY)
  state.scrollPos.x = clamp(state.scrollPos.x, 0, maxX)
  if state.wordWrap:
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
  let hovered = sk.drawRuns(
    state,
    origin,
    rows,
    editor.syntax.cache.tokens,
    editor.showSpecials,
    zoom
  )
  if state.focused and not mapped:
    let
      local = state.locationRect(state.cursor)
      caret = rect(origin + local.xy, local.wh)
    if state.cursorVisible:
      sk.drawRect(caret.xy, caret.wh, Colors[Plain])
    sk.requestCursorFrame(window, state, area)
    if state.enabled:
      editor.publish(sk, area, caret, rows)
  if hovered >= 0 and not state.dragging and sk.mousePos.overlaps(area):
    sk.codeHint(area, state.runes[hovered])
  sk.popClipRect()
  if mapped:
    return
  sk.drawScrollbars(
    state,
    window,
    outer,
    area,
    sk.mousePos,
    sk.clipRect,
    width
  )
