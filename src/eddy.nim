## Eddy edits one UTF-8 text file in a standalone Silky window.
## Import this module to read and save documents without opening a window.
import eddy/[documents, languages]

export documents, languages

when isMainModule and not defined(nimdoc):
  import eddy/windows

  try:
    run()
  except EddyError as error:
    quit(error.msg, QuitFailure)
