import
  std/[os, strutils, tempfiles],
  silky, vmath,
  ../src/eddy/[documents, editors, searches, slices, viewers, views]

block:
  let
    directory = createTempDir("mapped-", "", currentSourcePath.parentDir)
    path = directory / "journal.nim"
    small = directory / "small.nim"
    target = directory / "copy.txt"
  defer:
    removeDir(directory)

  echo "Testing the threshold, shared mapping lifetime and read-only guard"
  const
    Header = "let count = 3\r\n"
    Tail = "end 🐈 finish"
    Row = "alpha beta 123456789\r\n"
  writeFile(small, "let x = 0")
  writeFile(path, repeat('x', LargeFileThreshold))
  block:
    let limit = loadDocument(path)
    doAssert not limit.large and limit.text.len == LargeFileThreshold
  let file = open(path, fmWrite)
  file.write(Header)
  for i in 0 ..< 64:
    file.write(Row.repeat(4096))
  file.write(Tail)
  file.close()
  let size = getFileSize(path).int
  block:
    var doc = loadDocument(path)
    let copy = doc
    doAssert doc.large and doc.text.len == 0 and doc.byteSize == size
    doAssertRaises(EddyError):
      doc.save(target, "not a complete file")
    doAssert not fileExists(target)
    doc = Document()
    doAssert copy.readWindow(0).text.startsWith("let count = 3\n")
    doAssert copy.readWindow(size).text.endsWith(Tail)
    var search: Search
    search.start("🐈", 0)
    copy.scan(search)
    doAssert not search.done and search.hits.len == 0
    while not search.done:
      copy.scan(search)
    doAssert search.hits == @[size - "🐈 finish".len]

  echo "Testing mapped navigation and input without loading the whole file"
  let
    window = newWindow(860, 540)
    sk = newSilky(window, sources())
    editor = newEditor()
  defer:
    editor.close()
  sk.configure()
  sk.renderMode = OnDemandRender

  proc frame() =
    ## Draws and dispatches any command queued by a single UI frame.
    sk.beginUi(window, window.size)
    editor.draw(sk, window)
    sk.endUi()
    window.resetInputState()
    if editor.command != Idle:
      let command = editor.command
      editor.command = Idle
      editor.execute(command)
    if editor.doc.large:
      doAssert Body.box.runes.len <= WindowBytes
      doAssert Body.box.layout.len <= WindowBytes
      doAssert editor.syntax.cache.tokens.len == 0
      doAssert not editor.dirty

  proc press(key: Button, ctrl = false) =
    ## Delivers the key to the active field with optional Control.
    if ctrl:
      window.pressButton(KeyLeftControl)
    window.pressButton(key)
    window.releaseButton(key)
    if ctrl:
      window.releaseButton(KeyLeftControl)
    frame()
    frame()

  editor.execute(OpenFile, small)
  doAssert editor.syntax.active == "nim"
  editor.execute(OpenFile, path)
  frame()
  doAssert editor.doc.large and not window.runeInputEnabled
  doAssert editor.syntax.active == "" and editor.viewer.offset == 0
  doAssert editor.values[Body].len == 0 and not Body.box.enabled
  let original = Body.box.getText()
  window.typeText("ignored")
  press(KeyDelete)
  press(KeyTab)
  press(KeyEnter)
  press(KeyBackspace)
  press(KeyV, true)
  press(KeyS, true)
  for command in [SaveFile, SaveAs, Paste, Delete, ShowReplace, ReplaceAll,
    ChooseLanguage, ToggleSyntax]:
      editor.execute(command, target)
  doAssert Body.box.getText() == original
  doAssert not fileExists(target) and editor.error.len == 0
  doAssert not editor.replacing and editor.active == Body
  press(KeyPageDown)
  doAssert editor.viewer.offset > 0
  doAssert not editor.showSpecials
  editor.execute(SelectAll)
  let
    pageOffset = editor.viewer.offset
    pageText = Body.box.getText()
  press(KeyEqual, true)
  doAssert editor.zoom == 110 and editor.viewer.offset == pageOffset
  doAssert Body.box.copyText() == pageText and not window.runeInputEnabled
  press(Key0, true)
  doAssert editor.zoom == 100 and editor.viewer.offset == pageOffset
  editor.execute(ToggleSpecials)
  frame()
  doAssert editor.showSpecials and editor.viewer.offset == pageOffset
  doAssert Body.box.copyText() == pageText and Body.box.getText() == pageText
  doAssert editor.values[Body].len == 0 and not Body.box.enabled
  press(KeyEnd)
  doAssert editor.viewer.page.text.endsWith(Tail)
  doAssert editor.viewer.offset > size - 4096
  press(KeyHome)
  doAssert editor.viewer.offset == 0
  window.moveMouse(854, 270)
  window.pressButton(MouseLeft)
  frame()
  doAssert editor.viewer.offset in (size * 4 div 10) .. (size * 6 div 10)
  window.moveMouse(854, 507)
  frame()
  window.releaseButton(MouseLeft)
  frame()
  doAssert editor.viewer.page.text.endsWith(Tail)
  doAssert editor.viewer.offset > size - 4096
  press(KeyHome)
  window.moveMouse(30, 100)
  window.scrollDelta = vec2(0, if ScrollSpeed > 0: 10 else: -10)
  frame()
  doAssert editor.viewer.offset > 0
  press(KeyHome)

  echo "Testing mapped selection, copying and stable offsets"
  editor.execute(SelectAll)
  editor.execute(Copy)
  frame()
  doAssert getClipboardString() == original
  doAssert Body.box.copyText() == original and editor.viewer.offset == 0
  doAssert editor.values[Body].len == 0
  press(KeyHome)

  echo "Testing mapped live search, continuation, cancellation and wrap"
  press(KeyF, true)
  doAssert editor.finding and window.runeInputEnabled
  window.typeText("alpha")
  frame()
  doAssert editor.viewer.search.limited
  doAssert editor.viewer.search.hits.len == MatchLimit
  doAssert Body.box.copyText() == "alpha"
  doAssert editor.viewer.search.hits[0] == Header.len
  editor.viewer.current = MatchLimit - 1
  editor.execute(FindNext)
  doAssert editor.viewer.search.hits[0] == Header.len + MatchLimit * Row.len
  doAssert editor.viewer.search.hits.len == MatchLimit
  editor.execute(FindPrevious)
  let previous = Header.len + (MatchLimit - 1) * Row.len
  doAssert editor.viewer.search.hits[0] == previous
  press(KeyEscape)
  press(KeyHome)
  press(KeyF, true)
  press(KeyEnter)
  doAssert editor.viewer.current == 1
  editor.execute(FindPrevious)
  doAssert editor.viewer.current == 0
  editor.execute(FindPrevious)
  doAssert editor.viewer.search.backwards
  doAssert editor.viewer.search.hits[0] == size - Tail.len - Row.len
  frame()
  doAssert editor.viewer.offset > size - 4096
  press(KeyA, true)
  window.typeText("no such text")
  frame()
  doAssert editor.viewer.searching
  press(KeyEscape)
  doAssert not editor.viewer.searching and not editor.finding
  press(KeyHome)
  press(KeyF, true)
  window.typeText("🐈")
  frame()
  doAssert editor.viewer.searching
  for i in 0 ..< 4:
    frame()
  doAssert editor.viewer.search.hits.len == 1
  doAssert Body.box.copyText() == "🐈"
  doAssert editor.viewer.offset > size - 4096
  press(KeyEscape)
  editor.execute(OpenFile, directory / "missing")
  doAssert editor.error.len > 0 and editor.doc.large
  editor.execute(Escape)
  editor.execute(OpenFile, small)
  frame()
  doAssert editor.syntax.active == "nim" and not editor.doc.large
  doAssert editor.viewer.page.offsets.len == 0
  doAssert Body.box.enabled
  window.typeText("a")
  frame()
  doAssert editor.dirty
  doAssert getFileSize(path) == size
  editor.execute(NewFile)
  editor.execute(DiscardChanges)

  echo "Testing wide viewports across multiple windows of a single line"
  writeFile(path, "\xEF\xBB\xBF" & repeat('x', LargeFileThreshold + 1))
  window.size = ivec2(2560, 1440)
  editor.execute(OpenFile, path)
  frame()
  doAssert editor.doc.bom and editor.viewer.offset == 3
  for i in 0 ..< 9:
    let offset = editor.viewer.offset
    press(KeyPageDown)
    doAssert editor.viewer.offset > offset
  doAssert editor.viewer.offset > WindowBytes
  for i in 0 ..< 9:
    let offset = editor.viewer.offset
    press(KeyPageUp)
    doAssert editor.viewer.offset < offset
  press(KeyHome)
  doAssert editor.viewer.offset == 3
  when defined(posix):
    echo "Testing reload after a mapped file is replaced"
    writeFile(target, repeat('y', LargeFileThreshold + 1))
    moveFile(target, path)
    editor.execute(ReloadFile)
    frame()
    doAssert editor.error.len == 0 and editor.doc.large
    doAssert editor.readOnly and not Body.box.enabled
    doAssert editor.doc.byteSize == LargeFileThreshold + 1
    doAssert Body.box.getText().startsWith("yyyy")

    echo "Testing a file truncated between mapped reads"
    writeFile(path, "rotated")
    press(KeyEnd)
    doAssert editor.error.len > 0 and not editor.doc.large
    editor.execute(Escape)
  editor.execute(NewFile)
  removeFile(path)
