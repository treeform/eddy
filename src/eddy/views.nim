import
  std/[math, unicode],
  bumpy, chroma, silky, vmath,
  associations, documents, editors, highlights, pages, syntaxes, viewers

from std/strutils import formatFloat, ffDecimal, insertSep

from pixie import
  parseTtf, newImage, fill, HorizontalAlignment, VerticalAlignment

const
  Mono = staticRead("../../data/JuliaMono-Regular.ttf")
  Sans = staticRead("../../data/Rubik-Regular.ttf")
  Paper = rgbx(23, 26, 33, 255)
  Panel = rgbx(32, 36, 45, 255)
  Raised = rgbx(43, 49, 61, 255)
  Hover = rgbx(57, 65, 80, 255)
  Edge = rgbx(54, 61, 74, 255)
  Ink = rgbx(231, 235, 241, 255)
  White = rgbx(255, 255, 255, 255)
  Muted = rgbx(168, 179, 198, 255)
  Accent = rgbx(139, 222, 199, 255)
  Header = 40.0'f
  Footer = 30.0'f
  Row = 36.0'f
  Modifier = when defined(macosx): "Cmd+" else: "Ctrl+"
  Titles = ["", "File", "Edit", "Search", "View"]

proc sources*(): AtlasSources =
  ## Embeds all UI assets so Eddy can run from any working directory.
  let
    atlas = newAtlasSources(1024, 2)
    mono = parseTtf(Mono)
    sans = parseTtf(Sans)
  sans.fallbacks.add(mono)
  atlas.addFont(sans, "Default", 14, dynamic = true)
  atlas.addFont(sans, "Small", 13, dynamic = true)
  atlas.addFont(sans, "Toast", 17, dynamic = true)
  atlas.addSvg(
    "toast.9patch",
    "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 48 40'>" &
    "<rect width='48' height='40' rx='20' fill='#050505'/></svg>"
  )
  # Seed each size with a space so Silky can load other glyphs on demand.
  for zoom in countup(MinZoom, MaxZoom, ZoomStep):
    let scale = zoom.float32 / 100
    for (name, size) in [("Editor", 16'f), ("Hex", 7'f)]:
      atlas.addFont(
        mono,
        name.zoomStyle(zoom),
        size * scale,
        chars = @[" "],
        dynamic = true,
        monospace = true
      )

  proc patch(name: string, color: ColorRGBX) =
    ## Wraps one solid color as a stretchable Silky texture.
    let tile = newImage(14, 14)
    tile.fill(color)
    atlas.addImage(name & ".9patch", tile)

  patch("textbox", Paper)
  patch("scrollbar.track", Panel)
  patch("scrollbar", rgbx(100, 113, 133, 255))
  atlas

proc configure*(sk: Silky) =
  ## Keeps tabs in the document while rendering each one four spaces wide.
  sk.theme.frameFocusColor = White
  sk.theme.textColor = Ink
  for zoom in countup(MinZoom, MaxZoom, ZoomStep):
    let font = sk.atlas.fonts["Editor".zoomStyle(zoom)]
    var space = font.entries[" "][0]
    space.advance *= 4
    font.lookup.entries[Rune(9)] = GlyphEntries(entries: @[space])

proc paint(sk: Silky, area: Rect, color: ColorRGBX) =
  ## Fills a region in logical window coordinates.
  sk.drawRect(area.xy, area.wh, color)

proc label(
  sk: Silky,
  area: Rect,
  text: string,
  color = Ink,
  align = LeftAlign,
  font = "Default"
) =
  ## Centers the label vertically while clipping to available space.
  discard sk.drawText(
    font,
    text,
    area.xy,
    color,
    maxWidth = area.w,
    maxHeight = area.h,
    hAlign = align,
    vAlign = MiddleAlign
  )

proc hit(sk: Silky, area: Rect): bool =
  ## Shows the pointer cursor over a clickable control.
  if sk.mousePos.overlaps(area):
    sk.cursor = Cursor(kind: PointerCursor)
    return true

proc button(
  editor: Editor,
  sk: Silky,
  area: Rect,
  text: string,
  command: Command,
  primary = false
) =
  ## Activates only when the same button receives a press and a release.
  let hover = sk.hit(area)
  if hover and sk.buttonPressed[MouseLeft]:
    editor.pressed = command
  if hover and sk.buttonReleased[MouseLeft] and editor.pressed == command:
    editor.command = command
  let color =
    if primary and hover:
      rgbx(172, 238, 219, 255)
    elif primary:
      Accent
    elif hover:
      Hover
    else:
      Raised
  sk.paint(area, color)
  sk.label(area, text, if primary: Paper else: Ink, CenterAlign)

proc menuBar(editor: Editor, sk: Silky): float32 =
  ## Draws the menu strip and locates the selected popup.
  let width = sk.size.x
  sk.paint(rect(0, 0, width, Header), Panel)
  sk.paint(rect(0, Header - 1, width, 1), Edge)
  var x = 5.0'f
  for menu in FileMenu .. ViewMenu:
    let
      title = Titles[menu.ord]
      w = ceil(sk.getTextSize("Default", title).x) + 22
      area = rect(x, 5, w, Header - 10)
      hover = sk.hit(area)
    if hover:
      if sk.buttonPressed[MouseLeft]:
        editor.menu = if editor.menu == menu: Closed else: menu
      elif editor.menu != Closed:
        editor.menu = menu
    if editor.menu == menu or hover:
      sk.paint(area, Hover)
    if editor.menu == menu:
      result = x
    sk.label(area, title, Ink, CenterAlign)
    x += w
  if width > x + 80 and not editor.doc.large and
    (editor.readOnly or editor.dirty):
      sk.label(
        rect(x, 0, width - x - 15, Header),
        if editor.readOnly: "Read-only" else: "Modified",
        Accent,
        RightAlign
      )

proc popup(editor: Editor, sk: Silky, x: float32) =
  ## Shows available commands and the keyboard equivalents for this platform.
  let
    state = editor.active.box
    selected = state.cursor != state.selector
    preferred = if editor.menu == ViewMenu: 308'f else: 256'f
    width = min(preferred, sk.size.x - 4)
    left = min(x, sk.size.x - width - 2)
  var y = Header - 3

  proc item(title, keys: string, command: Command, enabled = true) =
    ## Adds one row with a right-aligned shortcut.
    let
      area = rect(left, y, width, 29)
      available = enabled and editor.allowed(command)
      hover = available and sk.hit(area)
      color = if available: Ink else: rgbx(125, 135, 151, 255)
    sk.paint(rect(left - 1, y - 1, width + 2, 31), Edge)
    sk.paint(area, if hover: Hover else: Raised)
    sk.label(rect(left + 12, y, width - 20, 29), title, color)
    sk.label(
      rect(left, y, width - 12, 29),
      keys,
      if available: Muted else: color,
      RightAlign,
      "Small"
    )
    if hover and sk.buttonPressed[MouseLeft]:
      editor.pressed = command
    if hover and sk.buttonReleased[MouseLeft] and editor.pressed == command:
      editor.command = command
    y += 29

  case editor.menu
  of FileMenu:
    item("New", Modifier & "N", NewFile)
    item("Open...", Modifier & "O", OpenFile)
    item("Save", Modifier & "S", SaveFile)
    item("Save As...", Modifier & "Shift+S", SaveAs)
    item("Reload", Modifier & "R", ReloadFile)
    item("Quit", Modifier & "Q", Quit)
  of EditMenu:
    item("Undo", Modifier & "Z", Undo, state.undoStack.len > 0)
    item("Redo", Modifier & "Shift+Z", Redo, state.redoStack.len > 0)
    item("Cut", Modifier & "X", Cut, selected)
    item("Copy", Modifier & "C", Copy, selected)
    item("Paste", Modifier & "V", Paste)
    item("Delete", "Del", Delete, selected)
    let select =
      if editor.doc.large and editor.active == Body:
        "Select Loaded Text"
      else:
        "Select All"
    item(select, Modifier & "A", SelectAll)
  of SearchMenu:
    item("Find...", Modifier & "F", Find)
    item("Find Next", "F3", FindNext)
    item("Find Previous", "Shift+F3", FindPrevious)
    item("Replace...", Modifier & "H", ShowReplace)
  of ViewMenu:
    let wrapKey = when defined(macosx): "Cmd+Option+Z" else: "Alt+Z"
    let wrapping = editor.doc.large or editor.wrap
    item(if wrapping: "✓  Word Wrap" else: "Word Wrap", wrapKey, WordWrap)
    let toggle =
      if editor.syntax.enabled and not editor.doc.large:
        "✓  Syntax Highlighting"
      else:
        "Syntax Highlighting"
    item(toggle, "", ToggleSyntax)
    item("Choose Language...", Modifier & "Shift+L", ChooseLanguage)
    let check = if editor.showSpecials: "✓  " else: ""
    item(
      check & "Show Special Characters",
      Modifier & "Shift+I",
      ToggleSpecials
    )
    item("Zoom In", Modifier & "+", ZoomIn, editor.zoom < MaxZoom)
    item("Zoom Out", Modifier & "-", ZoomOut, editor.zoom > MinZoom)
    item("Reset Zoom", Modifier & "0", ResetZoom)
  of Closed:
    discard
  if sk.buttonPressed[MouseLeft] and sk.mousePos.y >= Header and
    not sk.mousePos.overlaps(rect(left, Header - 3, width, y - Header + 3)):
      editor.menu = Closed

proc input(
  editor: Editor,
  sk: Silky,
  window: Window,
  field: Field,
  area: Rect
) =
  ## Shares focus and input routing between the document and search fields.
  let
    state = field.box
    body = field == Body
    previous = if editor.missed: editor.values[field] else: ""
  sk.textStyle = if body: "Editor".zoomStyle(editor.zoom) else: "Default"
  sk.theme.padding = if body: 15 else: 5
  if sk.mousePos.overlaps(area):
    sk.cursor = Cursor(kind: IBeamCursor)
    if sk.buttonPressed[MouseLeft]:
      editor.active = field
  if editor.pending != Idle or editor.error.len > 0 or not window.focused or
    (editor.active == Filter and field != Filter):
      state.focused = false
  elif editor.active == field and not state.focused:
    state.focus(sk, window, $field)
  if body:
    editor.page(sk, window, area)
    state.limitHistory()
    sk.textStyle = "Default"
    return
  sk.at = area.xy
  sk.textBox(
    window,
    $field,
    editor.values[field],
    max(40.0'f, area.w),
    max(28.0'f, area.h),
    wrapWords = false,
    singleLine = true,
    centerVertically = true
  )
  if field != Filter and editor.missed and previous != editor.values[field]:
    editor.missed = false
  if state.focused:
    sk.paint(rect(area.x, area.y + area.h - 1, area.w, 1), Accent)
  state.limitHistory()
  sk.textStyle = "Default"

proc searchBar(editor: Editor, sk: Silky, window: Window) =
  ## Exposes literal search and optional replacement above the page.
  let
    width = sk.size.x
    height = if editor.replacing: Row * 2 else: Row
    start = if editor.replacing: 79.0'f else: 55.0'f
    x = max(start + 55, width - 218)
  sk.paint(rect(0, Header, width, height + 4), Panel)
  sk.label(rect(15, Header, start - 15, Row), "Find", Muted)
  editor.input(sk, window, Query, rect(start, Header + 4, x - start - 8, 28))
  editor.button(sk, rect(x, Header + 4, 80, 28), "Previous", FindPrevious)
  editor.button(sk, rect(x + 86, Header + 4, 70, 28), "Next", FindNext)
  editor.button(sk, rect(x + 162, Header + 4, 42, 28), "×", Escape)
  if editor.replacing:
    let y = Header + Row
    sk.label(rect(15, y, start - 15, Row), "Replace", Muted)
    editor.input(sk, window, Replacement, rect(start, y + 4, x - start - 8, 28))
    editor.button(sk, rect(x, y + 4, 80, 28), "Replace", Replace)
    editor.button(sk, rect(x + 86, y + 4, 118, 28), "Replace All", ReplaceAll)

proc updateSearch(editor: Editor, sk: Silky) =
  ## Restarts live searches on input and yields to the UI between chunks.
  let query = editor.values[Query]
  if editor.command in {FindNext, FindPrevious}:
    return
  if query != editor.viewer.search.query:
    editor.viewer.find(editor.doc, Body.box, query)
  elif editor.viewer.searching:
    editor.viewer.tick(editor.doc, Body.box)
  if editor.viewer.searching:
    sk.requestFrame()
  editor.missed = query.len > 0 and editor.viewer.search.done and
    editor.viewer.search.hits.len == 0

proc fileStatus(editor: Editor, sk: Silky) =
  ## Reports real byte positions and bounded results instead of line numbers.
  let
    width = sk.size.x
    y = sk.size.y - Footer
    offset = editor.viewer.offset
    size = editor.doc.byteSize
    percent = formatFloat(offset.float * 100 / size.float, ffDecimal, 1)
    position =
      "Byte " & insertSep($offset, ',') & " of " & insertSep($size, ',')
    title =
      if width >= 470:
        "Large file  ·  Read-only"
      else:
        "Read-only"
    endWidth = if width >= 470: 160'f else: 80'f
    count = editor.viewer.search.hits.len
    current = editor.viewer.current
    resultText =
      if editor.missed:
        "No matches"
      elif editor.viewer.searching and current >= count:
        "Searching…"
      elif count > 0:
        let suffix =
          if editor.viewer.search.limited or editor.viewer.searching: "+"
          else: ""
        $(current + 1) & " of " & insertSep($count, ',') & suffix & " matches"
      else:
        ""
  sk.paint(rect(0, y, width, Footer), Panel)
  sk.paint(rect(0, y, width, 1), Edge)
  sk.label(rect(15, y, endWidth, Footer), title, Accent, font = "Small")
  let
    x = endWidth + 21
    label =
      if width >= 650: position & "   " & percent & "%"
      else: percent & "%"
    w = sk.getTextSize("Small", label).x + 5
    available = width - x - 14
  if w + sk.getTextSize("Small", resultText).x <= available:
    sk.label(rect(x, y, w, Footer), label, Muted, font = "Small")
  sk.label(rect(x, y, available, Footer), resultText, Ink, RightAlign, "Small")

proc status(editor: Editor, sk: Silky) =
  ## Shows the logical cursor, character count, wrap mode and file format.
  let
    state = Body.box
    (line, column) =
      if editor.syntax.active.len > 0:
        editor.syntax.cache.lineColumn(state.cursor)
      else:
        state.lineColumn()
    width = sk.size.x
    y = sk.size.y - Footer
    selected = abs(state.cursor - state.selector)
    position = "Ln " & $line & ", Col " & $column
    encoding = if editor.doc.bom: "UTF-8 BOM" else: "UTF-8"
    wrap = if editor.wrap: "Wrap on" else: "Wrap off"
    count =
      if editor.missed:
        "No matches"
      elif selected > 0:
        $selected & " selected"
      elif state.runes.len == 1:
        "1 character"
      else:
        $state.runes.len & " characters"
  sk.paint(rect(0, y, width, Footer), Panel)
  sk.paint(rect(0, y, width, 1), Edge)
  let
    formatWidth = if width >= 480: 151.0'f else: 0.0'f
    wrapWidth = if width >= 565: 78.0'f else: 0.0'f
    right = width - formatWidth - wrapWidth
    language = rect(max(0'f, right - 146), y, min(146'f, right), Footer)
    title =
      if not editor.syntax.enabled:
        "Syntax off"
      elif editor.syntax.active.len > 0:
        displayName(editor.syntax.active)
      else:
        "Plain text"
    color = if editor.syntax.active.len > 0: Accent else: Muted
    x = 37 + sk.getTextSize("Small", position).x
  if language.x > 32:
    let positionArea = rect(15, y, language.x - 20, Footer)
    sk.label(positionArea, position, Muted, font = "Small")
  if x + sk.getTextSize("Small", count).x < language.x:
    sk.label(
      rect(x, y, language.x - x, Footer),
      count,
      if editor.missed: Accent else: Muted,
      font = "Small"
    )
  if sk.hit(language):
    sk.paint(language, Raised)
    if sk.buttonPressed[MouseLeft]:
      editor.command = ChooseLanguage
  sk.label(
    rect(language.x, y, language.w - 24, Footer),
    title,
    color,
    RightAlign,
    "Small"
  )
  sk.label(rect(right - 19, y, 16, Footer), "▾", color)
  if wrapWidth > 0:
    let area = rect(width - 229, y, 74, Footer)
    if sk.hit(area):
      sk.paint(area, Raised)
      if sk.buttonPressed[MouseLeft]:
        editor.command = WordWrap
    let color = if editor.wrap: Accent else: Muted
    sk.label(area, wrap, color, CenterAlign, "Small")
  if formatWidth > 0:
    let area = rect(width - 151, y, 85, Footer)
    sk.label(area, encoding, Muted, CenterAlign, "Small")
    sk.paint(rect(width - 60, y + 8, 1, Footer - 16), Hover)
    sk.label(
      rect(width - 56, y, 50, Footer),
      editor.doc.lineEndingLabel,
      Muted,
      CenterAlign,
      "Small"
    )

proc drawPicker(editor: Editor, sk: Silky, window: Window) =
  ## Puts file matches first and keeps the full language list searchable.
  const
    Height = 28.0'f
    Top = 82.0'f
  let
    width = min(328.0'f, sk.size.x - 12)
    length = clamp(int((sk.size.y - Footer - Top - 14) / Height), 1, 10)
    height = Top + length.float32 * Height + 6
    left = max(6.0'f, sk.size.x - width - 12)
    top = max(4.0'f, sk.size.y - Footer - height - 4)
    panel = rect(left, top, width, height)
    search = rect(left + 12, top + 40, width - 24, 30)
    list = rect(left + 6, top + Top, width - 12, Height * length.float32)
  sk.paint(rect(panel.xy - vec2(1), panel.wh + vec2(2)), Hover)
  sk.paint(panel, Panel)
  sk.label(rect(left + 14, top, width - 58, 40), "Syntax highlighting")
  sk.label(rect(left + width - 36, top, 32, 40), "Esc", Muted, font = "Small")
  sk.paint(rect(search.xy - vec2(1), search.wh + vec2(2)), Edge)
  editor.input(sk, window, Filter, search)
  if editor.values[Filter].len == 0:
    sk.label(
      rect(search.x + 10, search.y, search.w - 12, search.h),
      "Search languages",
      Muted
    )
  if editor.picker.query != editor.values[Filter]:
    editor.filterLanguages()
  let
    count = editor.picker.rows.len
    limit = max(0, count - length)
    current =
      if not editor.syntax.enabled:
        OffId
      else:
        editor.syntax.manual
  if count == 0:
    sk.label(rect(list.x + 8, list.y, list.w - 16, Height), "No matches", Muted)
  if sk.mousePos.overlaps(list) and window.scrollDelta.y != 0:
    let step = if window.scrollDelta.y * ScrollSpeed > 0: 3 else: -3
    editor.picker.offset = clamp(editor.picker.offset + step, 0, limit)
    editor.picker.selected = clamp(
      editor.picker.selected,
      editor.picker.offset,
      editor.picker.offset + length - 1
    )
  let selected = editor.picker.selected
  editor.picker.offset = clamp(
    editor.picker.offset,
    max(0, selected - length + 1),
    min(selected, limit)
  )
  let start = editor.picker.offset
  for i in start ..< min(start + length, count):
    let
      id = editor.picker.rows[i]
      y = list.y + (i - start).float32 * Height
      area = rect(list.x, y, list.w - 5, Height)
      hover = sk.hit(area)
      title =
        case id
        of "": "Automatic"
        of OffId: "Off"
        else: displayName(id)
      hint =
        if id == "":
          if editor.syntax.detected.len > 0:
            displayName(editor.syntax.detected)
          else:
            "Plain text"
        elif id in editor.syntax.matches:
          "File match"
        else:
          ""
    if hover or selected == i:
      sk.paint(area, if hover: Hover else: Raised)
    if current == id:
      sk.label(rect(area.x + 8, y, 18, Height), "✓", Accent)
    sk.label(rect(area.x + 29, y, area.w - 35, Height), title)
    sk.label(
      rect(area.x + 117, y, area.w - 127, Height),
      hint,
      Muted,
      RightAlign,
      "Small"
    )
    if hover and sk.buttonPressed[MouseLeft]:
      editor.picker.selected = i
      editor.command = ApplyLanguage
  if count > length:
    let
      size = max(18.0'f, list.h * length.float32 / count.float32)
      y = list.y + (list.h - size) * start.float32 / limit.float32
    sk.paint(rect(list.x + list.w - 2, y, 2, size), Muted)
  if sk.buttonPressed[MouseLeft] and not sk.mousePos.overlaps(panel):
    editor.command = Escape

proc prompt(editor: Editor, sk: Silky, window: Window) =
  ## Protects unsaved text and keeps file errors visible until dismissed.
  let
    error = editor.error.len > 0
    reload = editor.pending == ReloadFile
    w = min(420.0'f, sk.size.x - 16)
    x = floor((sk.size.x - w) / 2)
    y = max(0.0'f, floor((sk.size.y - 150) / 2))
    right = x + w - 18
    heading =
      if error:
        "File error"
      elif reload:
        "Reload from disk?"
      else:
        "Save changes before continuing?"
    message =
      if error:
        editor.error
      else:
        "Unsaved changes to " & editor.name & " will be lost."
  sk.paint(rect(vec2(0), sk.size), rgbx(0, 0, 0, 145))
  sk.paint(rect(x, y, w, 150), Hover)
  sk.paint(rect(x + 1, y + 1, w - 2, 148), Panel)
  sk.label(rect(x + 18, y + 13, w - 36, 26), heading)
  discard sk.drawText(
    "Default",
    message,
    vec2(x + 18, y + 45),
    Muted,
    maxWidth = w - 36,
    maxHeight = 52,
    wordWrap = true
  )
  let
    enter = window.buttonPressed[KeyEnter] or window.buttonPressed[NumpadEnter]
    top = y + 103
  if error:
    editor.button(sk, rect(right - 70, top, 70, 30), "OK", Escape, true)
  elif reload:
    editor.button(sk, rect(x + 18, top, 88, 30), "Reload", DiscardChanges)
    editor.button(sk, rect(right - 74, top, 74, 30), "Cancel", Escape, true)
  else:
    editor.button(sk, rect(x + 18, top, 88, 30), "Discard", DiscardChanges)
    editor.button(sk, rect(right - 154, top, 74, 30), "Cancel", Escape)
    editor.button(sk, rect(right - 72, top, 72, 30), "Save", SaveFile, true)
  if window.buttonPressed[KeyEscape] or ((error or reload) and enter):
    editor.command = Escape
  elif enter:
    editor.command = SaveFile

proc zoomToast(editor: Editor, sk: Silky) =
  ## Matches Runway's scaling notice at the bottom of the window.
  let remaining = editor.zoomUntil - frameMilliseconds()
  if remaining <= 0:
    editor.zoomUntil = 0
    return
  let
    text = "Scaling: " & $editor.zoom & "%"
    size = vec2(sk.getTextSize("Toast", text).x + 40, 40)
    pos = vec2((sk.rootSize.x - size.x) / 2, sk.rootSize.y - size.y - 24)
  sk.pushLayer(PopupsLayer)
  sk.draw9Patch("toast.9patch", 0, 20, 0, 20, pos, size)
  sk.label(rect(pos, size), text, White, CenterAlign, "Toast")
  sk.popLayer()
  sk.requestFrame(remaining.int)

proc drawFrame(editor: Editor, sk: Silky, window: Window) =
  ## Routes pointer input to the topmost surface before drawing the text.
  let
    modal = editor.pending != Idle or editor.error.len > 0
    choosing = editor.active == Filter
    zoom = editor.zoom
    mouse = sk.mousePos
  sk.clearScreen(Paper)
  for field in Field:
    if field != editor.active:
      field.box.focused = false
  if modal or choosing:
    sk.mousePos = vec2(-1)
  let left = editor.menuBar(sk)
  if editor.menu != Closed:
    sk.mousePos = vec2(-1)
  var top = Header
  if editor.finding:
    editor.searchBar(sk, window)
    if editor.doc.large and editor.finding:
      editor.updateSearch(sk)
    top += (if editor.replacing: 2 * Row else: Row) + 4
  let area = rect(0, top, sk.size.x, sk.size.y - top - Footer)
  editor.input(sk, window, Body, area)
  if editor.doc.large:
    editor.fileStatus(sk)
  else:
    editor.status(sk)
  sk.mousePos = mouse
  if modal:
    editor.prompt(sk, window)
  elif editor.active == Filter:
    editor.drawPicker(sk, window)
  elif editor.menu != Closed:
    editor.popup(sk, left)
  if zoom != editor.zoom:
    sk.requestFrame()
  elif editor.zoomUntil != 0:
    editor.zoomToast(sk)
  if sk.buttonReleased[MouseLeft]:
    editor.pressed = Idle

proc draw*(editor: Editor, sk: Silky, window: Window) =
  ## Stops a mapped view if the underlying file becomes unavailable.
  try:
    editor.drawFrame(sk, window)
  except EddyError as error:
    if not editor.doc.large:
      raise
    editor.execute(NewFile)
    editor.error = error.msg
    sk.requestFrame()
