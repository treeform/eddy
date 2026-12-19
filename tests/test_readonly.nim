import
  std/[os, tempfiles],
  silky,
  ../src/eddy/[documents, editors, views]

block:
  const Source = "let π = 3\necho π\n"
  let
    directory = createTempDir("readonly-", "", currentSourcePath.parentDir)
    path = directory / "sample.nim"
    other = directory / "notes.txt"
    target = directory / "copy.nim"
    window = newWindow(860, 540)
    sk = newSilky(window, sources())
    editor = newEditor(readOnly = true)
  defer:
    editor.close()
    removeDir(directory)
  sk.configure()
  writeFile(path, Source)
  writeFile(other, "second file")

  proc frame() =
    ## Runs a Silky frame including any deferred command.
    sk.beginUi(window, window.size)
    editor.draw(sk, window)
    sk.endUi()
    window.resetInputState()
    if editor.command != Idle:
      let command = editor.command
      editor.command = Idle
      editor.execute(command)

  proc press(key: Button, ctrl = false) =
    ## Sends a key and lets the next input field take focus.
    if ctrl:
      window.pressButton(KeyLeftControl)
    window.pressButton(key)
    window.releaseButton(key)
    if ctrl:
      window.releaseButton(KeyLeftControl)
    frame()
    frame()

  echo "Testing read-only files, shortcuts and commands"
  editor.execute(OpenFile, path)
  frame()
  doAssert editor.readOnly and not editor.doc.large
  doAssert not window.runeInputEnabled and not Body.box.enabled
  doAssert editor.syntax.active == "nim" and editor.syntax.cache.tokens.len > 0
  press(KeyA, true)
  doAssert not editor.showSpecials
  editor.execute(ToggleSpecials)
  frame()
  doAssert editor.showSpecials and not window.runeInputEnabled
  doAssert Body.box.copyText() == Source and Body.box.getText() == Source
  doAssert editor.values[Body] == Source and not editor.dirty
  press(KeyC, true)
  doAssert getClipboardString() == Source
  setClipboardString("changed")
  window.typeText("ignored")
  window.onTextEdit(TextInputEdit(kind: ReplaceText, length: 1, text: "x"))
  for key in [KeyTab, KeyEnter, KeyBackspace, KeyDelete]:
    press(key)
  for key in [KeyX, KeyV, KeyS, KeyH]:
    press(key, true)
  for command in [SaveFile, SaveAs, ShowReplace, Replace, ReplaceAll,
    Undo, Redo, Cut, Paste, Delete]:
      doAssert not editor.allowed(command)
      editor.execute(command, target)
  doAssert not editor.dirty and not editor.replacing
  doAssert Body.box.getText() == Source and editor.values[Body] == Source
  doAssert readFile(path) == Source and not fileExists(target)

  echo "Testing Find and view settings during a read-only session"
  press(KeyF, true)
  doAssert editor.active == Query and window.runeInputEnabled
  window.typeText("echo")
  press(KeyEnter)
  doAssert Body.box.copyText() == "echo"
  window.pressButton(KeyEscape)
  window.releaseButton(KeyEscape)
  window.typeText("ignored")
  frame()
  frame()
  doAssert editor.active == Body and Body.box.getText() == Source

  echo "Testing reload during a read-only session"
  writeFile(path, "echo 42")
  editor.execute(ReloadFile)
  frame()
  doAssert editor.error.len == 0 and editor.values[Body] == "echo 42"
  doAssert editor.readOnly and not Body.box.enabled
  doAssert not window.runeInputEnabled
  press(KeyV, true)
  doAssert Body.box.getText() == "echo 42" and not editor.dirty

  editor.execute(WordWrap)
  editor.execute(ToggleSyntax)
  doAssert editor.wrap and editor.syntax.active == ""
  for command in [OpenFile, NewFile]:
    editor.execute(command, other)
    frame()
    let expected = if command == OpenFile: "second file" else: ""
    doAssert editor.readOnly and not window.runeInputEnabled
    press(KeyV, true)
    doAssert Body.box.getText() == expected and not editor.dirty
