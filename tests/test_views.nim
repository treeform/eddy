import
  std/strutils,
  silky, vmath,
  ../src/eddy/[editors, views]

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
  click(115, 17)
  doAssert editor.menu == EditMenu
  click(110, 138)
  doAssert getClipboardString() == "two"
  doAssert editor.menu == Closed and Body.box.copyText() == "two"
  click(228, 18)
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
