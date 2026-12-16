when defined(linux):
  import std/[osproc, streams]
else:
  import std/os, windy

import documents

when defined(linux):
  proc choose(args: openArray[string]): string {.raises: [EddyError].} =
    ## Keep Zenity diagnostics separate from paths and detect a missing chooser.
    try:
      let dialog = startProcess("zenity", args = args, options = {poUsePath})
      defer:
        dialog.close()
      result = dialog.outputStream.readAll()
      case dialog.waitForExit()
      of 0:
        # Remove only the newline Zenity appends to the path.
        if result.len > 0 and result[^1] == '\n':
          result.setLen(result.len - 1)
      of 1:
        return ""
      else:
        raise newException(EddyError, "Zenity could not show the file dialog.")
    except OSError, IOError, ValueError:
      let message = "Cannot run Zenity. " & getCurrentExceptionMsg()
      raise newException(EddyError, message)

proc chooseOpen*(): string {.raises: [EddyError].} =
  ## Ask for a document to open and return an empty path on cancel.
  when defined(linux):
    choose(["--file-selection", "--title=Open"])
  else:
    openFileDialog("Open")

proc chooseSave*(path: string): string {.raises: [EddyError].} =
  ## Suggest the current filename or Untitled.txt and allow any extension.
  let suggested =
    if path.len == 0:
      "Untitled.txt"
    else:
      path
  when defined(linux):
    choose([
      "--file-selection",
      "--save",
      "--confirm-overwrite",
      "--title=Save As",
      "--filename=" & suggested
    ])
  else:
    let (directory, name) = splitPath(suggested)
    saveFileDialog("Save As", defaultPath = directory, defaultName = name)
