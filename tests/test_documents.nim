import
  std/[os, tempfiles],
  ../src/eddy/documents

block:
  let
    directory = createTempDir("eddy-", "", currentSourcePath.parentDir)
    path = directory / "note.txt"
    copy = directory / "copy.txt"
  defer:
    removeDir(directory)

  echo "Testing new documents and empty files"
  var doc: Document
  doAssert doc.lineEndingLabel() == "LF"
  doc.save(path, "")
  doAssert doc.path == path
  doAssert doc == loadDocument(path)
  doc.save(path, "π\n🍎\t終")
  doAssert readFile(path) == "π\n🍎\t終"
  doAssert doc == loadDocument(path)

  echo "Testing UTF-8 byte order marks, line endings and Save As"
  for (ending, label) in [("\n", "LF"), ("\r\n", "CRLF"), ("\r", "CR")]:
    for prefix in ["", "\xEF\xBB\xBF"]:
      let original = prefix & "one" & ending & ending & "two"
      writeFile(path, original)
      doc = loadDocument(path)
      doAssert doc.text == "one\n\ntwo"
      doAssert doc.bom == (prefix.len > 0)
      doAssert doc.lineEndingLabel() == label
      doc.save(copy, doc.text & "\n")
      doAssert readFile(copy) == original & ending
      doAssert readFile(path) == original
      doAssert doc == loadDocument(copy)
  doc.save(copy, "a\rb\nc\r\nd")
  doAssert doc.text == "a\nb\nc\nd"

  echo "Testing invalid text and failed saves"
  let
    before = doc
    previous = readFile(copy)
  for bad in ["\0", "\xFF", "\xC3", "\xE0\x80\x80", "\xED\xA0\x80"]:
    writeFile(path, bad)
    doAssertRaises(EddyError):
      discard loadDocument(path)
    doAssertRaises(EddyError):
      doc.save(copy, bad)
  for missing in ["", directory, directory / "missing" / "note.txt"]:
    doAssertRaises(EddyError):
      discard loadDocument(missing)
    doAssertRaises(EddyError):
      doc.save(missing, "changed")
  doAssert doc == before
  doAssert readFile(copy) == previous

  when defined(posix):
    echo "Testing symlinks and permissions"
    let
      link = directory / "link"
      permissions = {fpUserRead, fpUserWrite, fpUserExec}
    writeFile(path, "original")
    createSymlink(path, link)
    setFilePermissions(path, permissions)
    doc = loadDocument(link)
    doc.save(link, "updated")
    doAssert symlinkExists(link)
    doAssert readFile(path) == "updated"
    doAssert getFilePermissions(path) == permissions
