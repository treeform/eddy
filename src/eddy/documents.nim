import
  std/[memfiles, os, strutils, tempfiles, unicode],
  searches, slices

when defined(posix):
  from std/posix import access, F_OK, W_OK

const
  LargeFileThreshold* {.intdefine.} = 2 * 1024 * 1024
  BomBytes = "\xEF\xBB\xBF"

type
  EddyError* = object of CatchableError

  LineEnding = enum
    LF, CRLF, CR

  Mapping = object
    file: MemFile

  Document* = object
    ## Owns either a saved UTF-8 snapshot or a shared read-only mapping.
    mapping: ref Mapping
    path*, text*: string
    bom*: bool
    ending: LineEnding

proc `=destroy`(mapping: Mapping) {.raises: [].} =
  ## Unmaps the file when the last copy of its document is released.
  if mapping.file.mem != nil:
    var file = mapping.file
    try:
      file.close()
    except OSError as error:
      debugEcho "Could not close mapped file: ", error.msg

proc large*(doc: Document): bool {.inline, raises: [].} =
  ## Identifies a mapped document without consulting the file system.
  doc.mapping != nil

proc byteSize*(doc: Document): int {.inline, raises: [].} =
  ## Returns the original mapped size or the normalized snapshot length.
  if doc.large: doc.mapping.file.size else: doc.text.len

template mappedBytes(doc: Document): untyped =
  ## Borrows the mapping without converting the whole file to a string.
  cast[ptr UncheckedArray[char]](doc.mapping.file.mem).toOpenArray(
    0, doc.byteSize - 1
  )

proc checkSize(doc: Document) {.raises: [EddyError].} =
  ## A file truncated in place can have unmapped pages past the new EOF.
  doAssert doc.large
  try:
    if getFileSize(doc.path) < doc.byteSize:
      raise newException(EddyError, "The file shrank. Reopen " & doc.path)
  except OSError as error:
    raise newException(EddyError, "Cannot check " & doc.path & ": " & error.msg)

proc readWindow*(doc: Document, offset: int): SliceText =
  ## Decodes a small neighborhood of the requested raw file offset.
  doc.checkSize()
  decode(doc.mappedBytes, offset)

proc scan*(doc: Document, search: var Search) =
  ## Advances a bounded search while the mapping stays alive.
  doc.checkSize()
  search.step(doc.mappedBytes)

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
  ## Checks the size before deciding whether to load or map the file.
  if '\0' in path or not fileExists(path):
    raise newException(EddyError, "Cannot open file: " & path)
  try:
    let size = getFileSize(path)
    if size > LargeFileThreshold:
      if size > int.high:
        raise newException(EddyError, "File exceeds the address space.")
      let mapping = new(Mapping)
      mapping.file = memfiles.open(path, mode = fmRead)
      if mapping.file.size != size:
        raise newException(EddyError, "File changed while opening: " & path)
      result.path = path
      result.mapping = mapping
      result.bom = size >= BomBytes.len and
        equalMem(result.mapping.file.mem, BomBytes.cstring, BomBytes.len)
      return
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
  if doc.large:
    raise newException(EddyError, "Large files are read-only.")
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
