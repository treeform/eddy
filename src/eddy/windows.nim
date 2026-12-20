import
  std/[os, strutils],
  silky, vmath,
  captures, dialogs, documents, editors, views

when defined(macosx):
  import macs
elif defined(windows):
  import winicons

const
  Usage = "Usage: eddy [-r|--read-only] [--show-specials] [--hidden] " &
    "[--screenshot output.png] [file]\n" &
    "  -r, --read-only  Open all files in this session read-only.\n" &
    "  --show-specials  Show whitespace, line breaks and Unicode boxes."

type Options = object
  path, screenshot: string
  hidden, readOnly, showSpecials: bool

proc options(): Options =
  ## Accepts a session mode, optional document and screenshot destination.
  var
    literal = false
    nextPath = false
  for arg in commandLineParams():
    if nextPath:
      if arg.len == 0 or arg.startsWith("--") or arg == "-r":
        raise newException(EddyError, Usage)
      result.screenshot = arg
      nextPath = false
    elif not literal and arg == "--":
      literal = true
    elif not literal and arg in ["-h", "--help"]:
      echo Usage
      quit(QuitSuccess)
    elif not literal and arg in ["-r", "--read-only", "--readonly"]:
      result.readOnly = true
    elif not literal and arg == "--show-specials":
      result.showSpecials = true
    elif not literal and arg == "--hidden":
      result.hidden = true
    elif not literal and arg == "--screenshot":
      nextPath = true
    elif not literal and arg.startsWith("--screenshot="):
      result.screenshot = arg.split('=', 1)[1]
      if result.screenshot.len == 0:
        raise newException(EddyError, Usage)
    elif result.path.len > 0 or (not literal and arg.startsWith("-")):
      raise newException(EddyError, Usage)
    else:
      result.path = arg
  if nextPath:
    raise newException(EddyError, Usage)
  if result.screenshot.len > 0:
    result.hidden = true

proc dispatch(editor: Editor, dropped: string) =
  ## Handles native dialogs outside the drawing pass and resumes editing.
  let command = editor.command
  editor.command = Idle
  if not editor.allowed(command):
    return
  try:
    var path = dropped
    if command == OpenFile and path.len == 0:
      path = chooseOpen()
    elif command == SaveAs or
      (command == SaveFile and editor.doc.path.len == 0):
        path = chooseSave(editor.doc.path)
    editor.execute(command, path)
  except EddyError as error:
    editor.menu = Closed
    editor.pending = Idle
    editor.error = error.msg

proc run*() =
  ## Opens one editor or renders the same view to an offscreen PNG.
  let
    args = options()
    editor = newEditor(readOnly = args.readOnly)
  defer:
    editor.close()
  editor.showSpecials = args.showSpecials
  if args.path.len > 0:
    editor.execute(OpenFile, args.path)
    if args.hidden and editor.error.len > 0:
      raise newException(EddyError, editor.error)
    if args.screenshot.len > 0 and fileExists(args.screenshot):
      try:
        if sameFile(args.path, args.screenshot):
          raise newException(EddyError, "Choose a separate screenshot file.")
      except OSError as error:
        raise newException(EddyError, "Cannot check screenshot. " & error.msg)
  when defined(macosx):
    setAppName(AppName)
  let window = newWindow(
    editor.windowTitle(),
    ivec2(860, 540),
    visible = not args.hidden,
    vsync = false
  )
  when defined(windows):
    let icons = window.installIcons()
    defer: icons.close()
  defer:
    window.close()
  let scale = max(1.0'f, window.contentScale)
  window.size = (vec2(860, 540) * scale).ivec2
  window.makeContextCurrent()
  loadExtensions()
  window.onFocusChange = proc() =
    ## Let Silky recapture the selected field after a native dialog.
    editor.active.box.focused = false
  let sk = newSilky(window, sources(), scale)
  sk.renderMode = OnDemandRender
  sk.configure()
  var titledPath = editor.doc.path

  proc render() =
    ## Keeps the display scale and window title in sync with the editor.
    let scale = max(1.0'f, window.contentScale)
    if sk.uiScale != scale:
      sk.uiScale = scale
      sk.refreshAtlas()
      sk.configure()
    sk.beginUi(window, window.size)
    editor.draw(sk, window)
    sk.endUi()
    if titledPath != editor.doc.path:
      titledPath = editor.doc.path
      window.title = editor.windowTitle()

  if args.hidden:
    if args.screenshot.len > 0:
      capture(window.size, args.screenshot, render)
      echo "Saved ", args.screenshot
    else:
      render()
    return

  when defined(macosx):
    installAppEvents()
  var
    dropped: string
    busy = false
  window.onFileDropPaths = proc(paths: seq[string]) =
    ## Treats a dropped file like Open, including unsaved change protection.
    if paths.len > 0 and editor.pending == Idle and editor.error.len == 0:
      dropped = paths[0]
      editor.command = OpenFile
      sk.requestFrame()

  window.onCloseRequest = proc() =
    ## Delays closing until the last queued text input has been processed.
    window.closeRequested = false
    if window.minimized:
      window.minimized = false
    editor.command = Quit
    sk.requestFrame()

  window.onFrame = proc() =
    ## Draws on input, resize and cursor blink without a continuous redraw.
    if busy or editor.done:
      return
    busy = true
    defer:
      busy = false
    if not window.minimized and sk.needsFrame(window):
      render()
      window.swapBuffers()
    if editor.command != Idle:
      editor.dispatch(dropped)
      dropped = ""
      sk.requestFrame()

  while not editor.done:
    when defined(macosx):
      if takeQuitRequest():
        window.onCloseRequest()
    let delay = if window.minimized: 100 else: sk.nextFrameDelay(window)
    waitEvents(delay)
