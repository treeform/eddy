import
  std/[os, tempfiles],
  silky,
  ../src/eddy/editors

proc typeText(editor: Editor, field: Field, text: string) =
  ## Mirrors the text synchronization normally performed by a Silky frame.
  field.box.typeCharacters(text)
  editor.values[field] = field.box.getText()

block:
  echo "Testing save, discard and cancel during file changes"
  let
    editor = newEditor()
    directory = createTempDir("eddy-", "", currentSourcePath.parentDir)
    draft = directory / "draft.txt"
    other = directory / "other.txt"
  defer:
    editor.close()
    removeDir(directory)

  writeFile(other, "original")
  editor.typeText(Body, "draft")
  editor.execute(OpenFile, other)
  doAssert editor.pending == OpenFile
  editor.execute(Escape)
  doAssert editor.pending == Idle and editor.dirty
  doAssert editor.values[Body] == "draft"

  editor.execute(Quit)
  editor.execute(SaveFile)
  doAssert editor.dirty and not editor.done
  editor.execute(OpenFile, other)
  editor.execute(SaveFile, draft)
  doAssert readFile(draft) == "draft"
  doAssert editor.doc.path == other and not editor.dirty
  editor.execute(Undo)
  doAssert Body.box.getText() == "original"

  editor.typeText(Body, "changed ")
  editor.execute(NewFile)
  doAssert editor.pending == NewFile
  editor.execute(DiscardChanges)
  doAssert readFile(other) == "original"
  doAssert editor.doc.path == "" and editor.values[Body] == ""
  editor.execute(Undo)
  doAssert not editor.dirty

  echo "Testing failed saves and opens with unsaved text"
  editor.typeText(Body, "keep this")
  editor.execute(Quit)
  editor.execute(SaveFile, directory)
  doAssert editor.error.len > 0 and not editor.done
  doAssert editor.dirty and editor.doc.path == ""
  editor.execute(Escape)
  editor.execute(OpenFile, directory / "missing.txt")
  editor.execute(DiscardChanges)
  doAssert editor.error.len > 0 and editor.dirty
  doAssert Body.box.getText() == "keep this"
  editor.execute(Escape)
  editor.execute(SaveAs, other)
  doAssert editor.doc.path == other and not editor.dirty
  editor.typeText(Body, "!")
  editor.execute(Undo)
  doAssert not editor.dirty
  editor.execute(Redo)
  doAssert editor.dirty
  editor.execute(Quit)
  editor.execute(SaveFile)
  doAssert editor.done and readFile(other) == "keep this!"

block:
  echo "Testing Unicode search, wrapping and line positions"
  let editor = newEditor()
  defer:
    editor.close()
  editor.typeText(Body, "é🍎\n水é🍎")
  editor.execute(Find)
  editor.typeText(Query, "é🍎")
  editor.execute(FindPrevious)
  doAssert Body.box.selection == (4 .. 6)
  editor.execute(FindNext)
  doAssert Body.box.selection == (0 .. 2)
  doAssert Body.box.lineColumn() == (1, 3)
  editor.execute(FindPrevious)
  doAssert Body.box.selection == (4 .. 6)
  doAssert Body.box.lineColumn() == (2, 4)
  editor.execute(FindPrevious)
  doAssert Body.box.selection == (0 .. 2)
  editor.execute(FindNext)
  doAssert Body.box.selection == (4 .. 6)
  editor.execute(FindNext)
  doAssert Body.box.selection == (0 .. 2)
  editor.typeText(Query, "?")
  editor.execute(FindNext)
  doAssert editor.missed and Body.box.copyText() == "é🍎"

block:
  echo "Testing single and bulk replacements with undo and redo"
  let editor = newEditor()
  defer:
    editor.close()
  editor.typeText(Body, "猫 猫 猫")
  editor.execute(ShowReplace)
  editor.typeText(Query, "猫")
  editor.typeText(Replacement, "kitten")
  editor.execute(FindNext)
  editor.execute(Replace)
  doAssert editor.values[Body] == "kitten 猫 猫"
  doAssert Body.box.selection == (7 .. 8)
  editor.execute(ReplaceAll)
  doAssert editor.values[Body] == "kitten kitten kitten"
  editor.execute(Escape)
  editor.execute(Undo)
  doAssert editor.values[Body] == "kitten 猫 猫"
  editor.execute(Undo)
  doAssert editor.values[Body] == "猫 猫 猫"
  editor.execute(Redo)
  editor.execute(Redo)
  doAssert Body.box.getText() == "kitten kitten kitten"
