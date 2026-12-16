import
  windy/platforms/macos/macdefs,
  documents

const TerminateCancel = 0'u

var quitRequested: bool

objc:
  proc delegate(self: NSApplication): ID
    ## Returns the application delegate created by Windy.
  proc setProcessName(self: NSProcessInfo, x: NSString)
    ## Sets the name Windy uses for the application menu.

proc setAppName*(name: string) =
  ## Keeps the macOS menu name consistent when launched from the terminal.
  autoreleasepool:
    NSProcessInfo.processInfo().setProcessName(@name)

proc shouldTerminate(self: ID, cmd: SEL, app: NSApplication): uint
    {.cdecl, raises: [].} =
  ## Cancel immediate termination so Eddy can run its usual close checks.
  quitRequested = true
  TerminateCancel

proc installAppEvents*() {.raises: [EddyError].} =
  ## Routes menu and Dock quit requests through Eddy after window creation.
  if not class_addMethod(
    object_getClass(NSApp.delegate()),
    s"applicationShouldTerminate:",
    cast[IMP](shouldTerminate),
    "Q@:@"
  ):
    raise newException(EddyError, "Could not install the macOS quit handler.")

proc takeQuitRequest*(): bool {.raises: [].} =
  ## Consumes a pending quit request on the next editor tick.
  result = quitRequested
  quitRequested = false
