import std/[os, strutils, tempfiles, unicode]

when defined(posix):
  from std/posix import access, F_OK, W_OK

const
  MaxFileSize = 2 * 1024 * 1024
  BomBytes = "\xEF\xBB\xBF"

type
  EddyError* = object of CatchableError

  LineEnding = enum
    LF, CRLF, CR

  Document* = object
    ## Stores the last saved text with LF separators and no byte order mark.
    path*, text*: string
    bom*: bool
    ending: LineEnding

proc lineEndingLabel*(doc: Document): string {.raises: [].} =
  ## Returns the line ending used when writing this document.
  $doc.ending

proc normalizeLineEndings*(text: string): string {.raises: [].} =
  ## Converts Windows and classic Mac line breaks to LF.
  if '\r' in text:
    return text.replace("\r\n", "\n").replace('\r', '\n')
  text

proc validText(text: string): bool {.raises: [].} =
  ## Rejects NUL bytes, malformed sequences and non-scalar Unicode values.
  if text.validateUtf8() != -1:
    return false
  # Nim checks continuation bytes but accepts some overlong encodings.
  for i, c in text:
    if c == '\0' or c > '\xF4' or
      (c == '\xE0' and text[i + 1] < '\xA0') or
      (c == '\xED' and text[i + 1] >= '\xA0') or
      (c == '\xF0' and text[i + 1] < '\x90') or
      (c == '\xF4' and text[i + 1] >= '\x90'):
        return false
  true

proc loadDocument*(path: string): Document {.raises: [EddyError].} =
  ## Opens a UTF-8 file and remembers its first line ending and optional BOM.
  if '\0' in path or not fileExists(path):
    raise newException(EddyError, "Cannot open file: " & path)
  try:
    if getFileSize(path) > MaxFileSize:
      raise newException(EddyError, "Eddy opens files up to 2 MiB.")
    let bytes = readFile(path)
    if not bytes.validText():
      raise newException(EddyError, "Expected a UTF-8 text file: " & path)
    result.path = path
    result.bom = bytes.startsWith(BomBytes)
    let i = bytes.find({'\r', '\n'})
    if i >= 0 and bytes[i] == '\r':
      result.ending =
        if i + 1 < bytes.len and bytes[i + 1] == '\n':
          CRLF
        else:
          CR
    let start =
      if result.bom:
        BomBytes.len
      else:
        0
    result.text = normalizeLineEndings(bytes[start .. ^1])
  except IOError, OSError:
    let message = "Cannot open " & path & ": " & getCurrentExceptionMsg()
    raise newException(EddyError, message)

proc writeDocument(path, bytes: string) {.raises: [IOError, OSError].} =
  ## Replaces the destination only after writing a complete file beside it.
  var target = path
  when defined(posix):
    if symlinkExists(path):
      target = expandFilename(path)
    if access(target.cstring, F_OK) == 0:
      if not fileExists(target) or access(target.cstring, W_OK) != 0:
        raise newException(IOError, "Expected a writable regular file")
  let
    directory = target.parentDir()
    (file, temporary) = createTempFile(
      ".eddy-",
      ".tmp",
      if directory.len == 0: "." else: directory
    )
  var moved = false
  defer:
    if not moved:
      discard tryRemoveFile(temporary)
  when defined(windows):
    # The temporary handle uses text mode, so reopen it in binary mode.
    file.close()
    writeFile(temporary, bytes)
  else:
    try:
      file.write(bytes)
    finally:
      file.close()
    if fileExists(target):
      setFilePermissions(temporary, getFilePermissions(target))
  if getFileSize(temporary) != bytes.len:
    raise newException(IOError, "Incomplete write")
  moveFile(temporary, target)
  moved = true

proc save*(doc: var Document, path, text: string) {.raises: [EddyError].} =
  ## Writes UTF-8 and updates the saved snapshot only after a successful save.
  if path.len == 0 or '\0' in path:
    raise newException(EddyError, "Enter a valid file name.")
  if not text.validText():
    raise newException(EddyError, "Cannot save invalid UTF-8 or binary text.")
  let normalized = normalizeLineEndings(text)
  var bytes =
    case doc.ending
    of LF: normalized
    of CRLF: normalized.replace("\n", "\r\n")
    of CR: normalized.replace('\n', '\r')
  if doc.bom:
    bytes.insert(BomBytes)
  try:
    writeDocument(path, bytes)
  except IOError, OSError:
    let message = "Cannot save " & path & ": " & getCurrentExceptionMsg()
    raise newException(EddyError, message)
  doc.path = path
  doc.text = normalized
