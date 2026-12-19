import
  std/[os, strutils, tempfiles],
  silky, vmath,
  ../src/eddy/[catalogs, editors, highlights, lexers, pages, syntaxes, views]

from std/unicode import Rune

block:
  let
    window = newWindow(860, 540)
    sk = newSilky(window, sources())
    editor = newEditor()
  defer:
    editor.close()
  sk.configure()
  sk.renderMode = OnDemandRender

  proc frame() =
    ## Runs the same Silky inputs and view as the desktop window.
    sk.beginUi(window, window.size)
    editor.draw(sk, window)
    sk.endUi()
    window.resetInputState()
    if editor.command != Idle:
      editor.execute(editor.command)
      editor.command = Idle

  proc press(key: Button, modifier = ButtonUnknown) =
    ## Delivers a full shortcut including modifier release between frames.
    if modifier != ButtonUnknown:
      window.pressButton(modifier)
    window.pressButton(key)
    window.releaseButton(key)
    if modifier != ButtonUnknown:
      window.releaseButton(modifier)
    frame()
    frame()

  proc click(x, y: int) =
    ## Uses distinct press and release frames like a desktop mouse.
    window.moveMouse(x, y)
    window.pressButton(MouseLeft)
    frame()
    window.releaseButton(MouseLeft)
    frame()
    frame()

  echo "Testing Silky typing, selection, tabs and clipboard"
  frame()
  doAssert window.runeInputEnabled and Body.box.focused
  window.typeText("one")
  press(KeyTab)
  window.typeText("two")
  press(KeyEnter)
  window.typeText("three")
  frame()
  doAssert editor.values[Body] == "one\ttwo\nthree"
  doAssert Body.box.layout[3].w == 4 * Body.box.layout[0].w
  doAssert editor.dirty
  press(KeyA, KeyLeftSuper)
  press(KeyX, KeyLeftControl)
  doAssert editor.values[Body].len == 0
  press(KeyV, KeyLeftControl)
  doAssert editor.values[Body] == "one\ttwo\nthree"
  press(KeyZ, KeyLeftSuper)
  doAssert editor.values[Body].len == 0
  press(KeyY, KeyLeftControl)
  doAssert editor.values[Body] == "one\ttwo\nthree"

  echo "Testing keyboard and menu focus"
  press(KeyF, KeyLeftSuper)
  doAssert window.textInput.id == $Query
  window.typeText("two")
  press(KeyEnter)
  doAssert Body.box.copyText() == "two"
  press(KeyEscape)
  doAssert window.textInput.id == $Body
  click(77, 17)
  doAssert editor.menu == EditMenu
  click(110, 138)
  doAssert getClipboardString() == "two"
  doAssert editor.menu == Closed and Body.box.copyText() == "two"
  click(190, 18)
  doAssert editor.menu == ViewMenu
  click(260, 53)
  doAssert editor.wrap
  press(KeyH, KeyLeftControl)
  doAssert editor.replacing and editor.values[Query] == "two"
  press(KeyTab)
  doAssert window.textInput.id == $Replacement
  window.typeText("second")
  press(KeyEnter)
  doAssert editor.values[Body] == "one\tsecond\nthree"
  press(KeyEscape)

  echo "Testing text queued immediately after Find"
  window.pressButton(KeyLeftSuper)
  window.pressButton(KeyF)
  window.releaseButton(KeyF)
  window.releaseButton(KeyLeftSuper)
  window.typeText("three")
  frame()
  frame()
  doAssert editor.values[Query] == "three"
  doAssert editor.values[Body] == "one\tsecond\nthree"
  press(KeyEscape)
  press(KeyF, KeyLeftSuper)
  doAssert window.textInput.id == $Query
  press(KeyEscape)

  echo "Testing unsaved changes and keyboard isolation"
  press(KeyN, KeyLeftControl)
  doAssert editor.pending == NewFile and not window.runeInputEnabled
  window.typeText("ignored")
  press(KeyEscape)
  doAssert editor.values[Body] == "one\tsecond\nthree"
  doAssert editor.pending == Idle and window.textInput.id == $Body
  press(KeyN, KeyLeftControl)
  click(290, 311)
  doAssert editor.values[Body].len == 0 and not editor.dirty
  doAssert window.textInput.id == $Body

  echo "Testing scrolling, wrapping and bounded undo"
  window.typeText("note\n".repeat(60))
  frame()
  doAssert Body.box.scrollPos.y > 0
  press(KeyHome, KeyLeftControl)
  doAssert Body.box.scrollPos.y == 0
  for i in 0 ..< 300:
    window.typeText("a")
  frame()
  doAssert Body.box.undoStack.len <= 256
  doAssert Body.box.lineColumn() == (1, 301)
  doAssert Body.box.cursorPos().y > 0

  echo "Testing automatic and manual highlighting in the Silky editor"
  let
    directory = createTempDir("syntax-", "", currentSourcePath.parentDir)
    source = directory / "sound.m"
    config = directory / "app.config"
    sample = "% Volume\nx = 1;\n"
  defer:
    removeDir(directory)
  writeFile(source, sample)
  editor.execute(OpenFile, source)
  editor.execute(DiscardChanges)
  frame()
  doAssert editor.syntax.active == "matlab"
  doAssert editor.syntax.cache.tokens[0] == Comment
  doAssert not editor.dirty
  press(KeyA, KeyLeftControl)
  click(590, 526)
  doAssert editor.active == Filter and window.textInput.id == $Filter
  doAssert editor.picker.rows.len == catalog().names.len + 2
  doAssert editor.picker.rows[0 .. 4] ==
    @["", OffId, "matlab", "objective-c", "octave"]
  click(611, 316)
  doAssert editor.syntax.active == "objective-c"
  doAssert editor.syntax.cache.tokens[0] != Comment
  doAssert Body.box.copyText() == sample
  doAssert not editor.dirty and Body.box.undoStack.len == 0
  click(190, 18)
  click(260, 79)
  doAssert not editor.syntax.enabled
  doAssert editor.syntax.cache.tokens.len == 0
  editor.execute(ToggleSyntax)
  doAssert editor.syntax.active == "objective-c"
  editor.execute(SaveAs, config)
  doAssert editor.syntax.active == "objective-c"
  doAssert editor.syntax.detected == "ini"
  editor.execute(ChooseLanguage)
  editor.execute(ApplyLanguage)
  doAssert editor.syntax.active == "ini"
  doAssert "yaml" in editor.syntax.matches
  doAssert readFile(config) == sample

  echo "Testing language filter, shortcuts, focus and disabled colors"
  frame()
  window.pressButton(KeyLeftControl)
  window.pressButton(KeyLeftShift)
  window.pressButton(KeyL)
  window.releaseButton(KeyL)
  window.releaseButton(KeyLeftShift)
  window.releaseButton(KeyLeftControl)
  frame()
  frame()
  doAssert window.textInput.id == $Filter
  window.typeText("PyThOn")
  press(KeyEnter)
  doAssert editor.syntax.active == "python"
  doAssert window.textInput.id == $Body
  doAssert Body.box.copyText() == sample
  press(KeyF, KeyLeftControl)
  click(604, 526)
  window.typeText("unrecognized")
  press(KeyEnter)
  doAssert editor.active == Filter
  press(KeyEscape)
  doAssert editor.active == Query and window.textInput.id == $Query
  press(KeyEscape)
  click(604, 526)
  press(KeyDown)
  press(KeyEnter)
  doAssert not editor.syntax.enabled
  editor.execute(OpenFile, source)
  doAssert editor.syntax.active == ""
  doAssert editor.syntax.detected == "matlab"
  frame()
  window.typeText("x")
  frame()
  doAssert editor.syntax.cache.tokens.len == 0
  editor.execute(ToggleSyntax)
  doAssert editor.syntax.active == "matlab"
  doAssert editor.syntax.cache.tokens.len == Body.box.runes.len
  editor.execute(NewFile)
  editor.execute(DiscardChanges)
  frame()
  doAssert editor.syntax.active == ""
  click(604, 526)
  window.typeText("C++")
  press(KeyEnter)
  doAssert editor.syntax.active == "cplusplus"
  doAssert not editor.dirty

  proc verifyColors() =
    ## Compares actual Silky edits with a fresh whole-document scan.
    var fresh: Highlights
    fresh.reset(compileLexer(definition("cplusplus")), Body.box.runes)
    doAssert editor.syntax.cache.tokens == fresh.tokens
    doAssert $Body.box.runes == editor.values[Body]

  echo "Testing editing commands with active syntax colors"
  window.typeText("int first;\nint π;\nint last;\n")
  frame()
  verifyColors()
  Body.box.cursor = 15
  Body.box.selector = 15
  window.typeText("half")
  frame()
  doAssert editor.syntax.cache.scanned == 1
  verifyColors()
  press(KeyBackspace)
  verifyColors()
  press(KeyDelete)
  verifyColors()
  press(KeyHome)
  window.typeText("/*")
  frame()
  doAssert editor.syntax.cache.tokens[^3] == Comment
  verifyColors()
  press(KeyZ, KeyLeftControl)
  verifyColors()
  press(KeyY, KeyLeftControl)
  verifyColors()
  press(KeyTab)
  press(KeyEnter)
  verifyColors()
  press(KeyA, KeyLeftControl)
  press(KeyX, KeyLeftControl)
  verifyColors()
  press(KeyV, KeyLeftControl)
  verifyColors()
  editor.execute(ShowReplace)
  Query.box.setText("int")
  editor.values[Query] = "int"
  Replacement.box.setText("auto")
  editor.values[Replacement] = "auto"
  editor.execute(FindNext)
  editor.execute(Replace)
  verifyColors()
  editor.execute(ReplaceAll)
  verifyColors()
  editor.execute(Escape)
  editor.execute(Undo)
  verifyColors()

  echo "Testing queued picker events and native replacements"
  frame()
  window.onTextEdit(TextInputEdit(
    kind: ReplaceText,
    start: 2,
    length: 3,
    text: "猫\n//"
  ))
  frame()
  verifyColors()
  press(KeyA, KeyLeftControl)
  let before = Body.box.copyText()
  window.pressButton(KeyLeftSuper)
  window.pressButton(KeyLeftShift)
  window.pressButton(KeyL)
  window.releaseButton(KeyL)
  window.releaseButton(KeyLeftShift)
  window.releaseButton(KeyLeftSuper)
  window.pressButton(KeyBackspace)
  window.releaseButton(KeyBackspace)
  window.typeText("YAML")
  press(KeyEnter)
  doAssert editor.syntax.active == "yaml"
  doAssert editor.values[Body] == before
  doAssert Body.box.copyText() == before

  echo "Testing Save from the File menu and keyboard only"
  let draft = directory / "notes.yaml"
  editor.execute(SaveAs, draft)
  window.typeText("enabled: true")
  frame()
  click(817, 20)
  doAssert editor.dirty and readFile(draft) == before
  click(27, 20)
  doAssert editor.menu == FileMenu
  click(100, 108)
  doAssert not editor.dirty and readFile(draft) == "enabled: true"
  window.typeText("\n")
  press(KeyS, KeyLeftControl)
  doAssert not editor.dirty and readFile(draft) == "enabled: true\n"

  echo "Testing Reload from the File menu and keyboard"
  let cursor = Body.box.cursor
  writeFile(draft, "enabled: false\n")
  click(27, 20)
  click(100, 167)
  doAssert editor.menu == Closed and editor.pending == Idle
  doAssert Body.box.getText() == "enabled: false\n" and not editor.dirty
  doAssert Body.box.cursor == cursor and Body.box.undoStack.len == 0
  doAssert editor.syntax.manual == "yaml"
  doAssert editor.syntax.cache.tokens.len == Body.box.runes.len
  window.typeText("!")
  frame()
  let localText = Body.box.getText()
  writeFile(draft, "π\n")
  press(KeyR, KeyLeftSuper)
  doAssert editor.pending == ReloadFile and not window.runeInputEnabled
  press(KeyEscape)
  doAssert editor.pending == Idle and editor.dirty
  doAssert Body.box.getText() == localText and readFile(draft) == "π\n"
  press(KeyR, KeyLeftControl)
  click(290, 311)
  doAssert editor.pending == Idle and not editor.dirty
  doAssert editor.values[Body] == "π\n" and readFile(draft) == "π\n"
  doAssert Body.box.cursor == 2 and window.textInput.id == $Body
  press(KeyZ, KeyLeftSuper)
  doAssert Body.box.getText() == "π\n"

  echo "Testing special characters without changing the document"
  let
    notes = directory / "markers.md"
    sampleText = "# Notes\n\nA B\tC  \n\u00A0\u200B\u202E\x1Bπ🪐\n" &
      "wrapped text ".repeat(14)
    savedText = sampleText.replace("\n", "\r\n")
  writeFile(notes, savedText)
  editor.execute(OpenFile, notes)
  frame()
  doAssert not editor.showSpecials and editor.wrap
  press(KeyA, KeyLeftSuper)
  let
    originalLayout = Body.box.layout
    originalColors = editor.syntax.cache.tokens
    font = sk.atlas.fonts["Editor"]
  doAssert font.special(Rune(32)) == SpaceMark
  doAssert font.special(Rune(9)) == TabMark
  doAssert font.special(Rune(10)) == ParagraphMark
  doAssert font.special(Rune(0x3C0)) == Ordinary
  for code in [0x1B, 0x7F, 0xA0, 0x200B, 0x202E, 0xFEFF, 0x1FA90]:
    doAssert font.special(Rune(code)) == UnicodeBox
  click(190, 18)
  click(250, 139)
  doAssert editor.showSpecials and editor.menu == Closed
  doAssert Body.box.copyText() == sampleText and not editor.dirty
  doAssert Body.box.layout == originalLayout
  doAssert editor.syntax.cache.tokens == originalColors
  doAssert Body.box.undoStack.len == 0
  let box = originalLayout[sampleText.find("\u00A0")]
  window.moveMouse(20 + box.x.int, 60 + box.y.int)
  frame()
  press(KeyC, KeyLeftSuper)
  doAssert getClipboardString() == sampleText
  editor.execute(SaveFile)
  doAssert readFile(notes) == savedText

  echo "Testing text zoom, View menu shortcuts and toast expiry"
  let
    width = Body.box.layout[0].w
    tab = sampleText.find('\t')
  doAssert editor.zoom == 100 and editor.zoomUntil == 0
  doAssert sk.atlas.fonts["Toast"].size == 17
  press(Key0, KeyLeftControl)
  doAssert editor.zoomUntil == 0
  let started = frameMilliseconds()
  window.pressButton(KeyLeftShift)
  press(KeyEqual, KeyLeftControl)
  window.releaseButton(KeyLeftShift)
  frame()
  doAssert editor.zoom == 110
  doAssert editor.zoomUntil in (started + 3000) .. (frameMilliseconds() + 3000)
  doAssert Body.box.layout[0].w > width
  doAssert Body.box.layout[tab].w == 4 * Body.box.layout[0].w
  press(KeyMinus, KeyLeftSuper)
  doAssert Body.box.layout[0].w == width
  press(NumpadSubtract, KeyLeftControl)
  doAssert Body.box.layout[0].w < width
  press(Key0, KeyLeftControl)
  doAssert editor.zoom == 100
  click(190, 18)
  click(250, 167)
  doAssert editor.zoom == 110 and editor.menu == Closed
  click(190, 18)
  click(250, 225)
  doAssert editor.zoom == 100 and editor.zoomUntil > 0
  editor.zoomUntil = frameMilliseconds() - 1
  frame()
  doAssert editor.zoomUntil == 0 and Body.box.layout == originalLayout
  doAssert Body.box.copyText() == sampleText and not editor.dirty
  doAssert editor.syntax.cache.tokens == originalColors
  doAssert Body.box.undoStack.len == 0 and window.textInput.id == $Body

  window.pressButton(KeyLeftShift)
  press(KeyI, KeyLeftSuper)
  window.releaseButton(KeyLeftShift)
  frame()
  doAssert not editor.showSpecials
  doAssert Body.box.getText() == sampleText and not editor.dirty

  echo "Testing repeated zoom while scrolled away from the caret"
  editor.execute(NewFile)
  frame()
  window.typeText("note\n".repeat(80))
  frame()
  press(KeyHome, KeyLeftControl)
  Body.box.scrollPos.y = 30.5'f * Body.box.lineHeight
  window.pressButton(KeyLeftControl)
  for i in 0 ..< 2:
    window.pressButton(NumpadAdd)
    window.releaseButton(NumpadAdd)
  window.releaseButton(KeyLeftControl)
  frame()
  frame()
  doAssert editor.zoom == 120 and Body.box.cursor == 0
  doAssert abs(Body.box.scrollPos.y / Body.box.lineHeight - 30.5'f) < 0.01
  for i in 0 ..< 30:
    editor.execute(ZoomOut)
  doAssert editor.zoom == MinZoom
  for i in 0 ..< 30:
    editor.execute(ZoomIn)
  doAssert editor.zoom == MaxZoom
