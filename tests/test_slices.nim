import
  std/[strutils, unicode],
  ../src/eddy/slices

block:
  echo "Testing file offsets through a BOM, multibyte runes and CRLF"
  let
    empty = decode("", 0)
    view = decode("\xEF\xBB\xBFé\r\n🍎\rZ\n", 0)
  doAssert empty.text == "" and empty.offsets == @[0]
  doAssert view.text == "é\n🍎\nZ\n"
  doAssert view.offsets == @[3, 5, 7, 11, 12, 13, 14]
  doAssert view.runeIndex(-1) == 0
  doAssert view.runeIndex(4) == 0
  doAssert view.runeIndex(6) == 1
  doAssert view.runeIndex(10) == 2
  doAssert view.runeIndex(11) == 3
  doAssert view.runeIndex(50) == 6

block:
  echo "Testing malformed bytes without losing byte positions"
  for bad in [
    "\0", "\xC0\xAF", "\xED\xA0\x80", "\xE0\x80\x80",
    "\xF4\x90\x80\x80", "\xF0\x80\x80\x80", "\xF0\x9F", "\xFF"
  ]:
    let view = decode("a" & bad & "b", 0)
    doAssert view.text == "a" & "�".repeat(bad.len) & "b"
    doAssert view.offsets.len == bad.len + 3
    for i, offset in view.offsets:
      doAssert offset == i
  doAssert decode("a\xF0", 0).text == "a�"

block:
  echo "Testing bounded windows across long lines and split delimiters"
  const Middle = WindowBytes + WindowBytes div 2
  for delimiter in ["\r\n", "π", "猫", "🍎"]:
    let
      input = "x".repeat(WindowBytes - 1) & delimiter &
        "z".repeat(WindowBytes * 2)
      first = decode(input, 0)
      middle = decode(input, Middle)
      last = decode(input, input.len)
    doAssert first.offsets[^1] == WindowBytes - 1
    doAssert first.text.len == WindowBytes - 1
    doAssert middle.offsets[0] == WindowBytes - 1 + delimiter.len
    doAssert middle.text == "z".repeat(WindowBytes)
    doAssert last.offsets[^1] == input.len
    doAssert last.text.len == WindowBytes

block:
  echo "Testing line alignment and clamped jumps"
  let input = "aπb\r\n🍎c\n".repeat(WindowBytes)
  for target in [int.low, 0, 55555, 100000, input.len, int.high]:
    let
      view = decode(input, target)
      first = view.offsets[0]
      stop = view.offsets[^1]
    doAssert stop - first <= WindowBytes
    doAssert first == 0 or input[first - 1] == '\n'
    doAssert clamp(target, 0, input.len) in first .. stop
    doAssert view.text == input[first ..< stop].replace("\r\n", "\n")
    doAssert view.text.validateUtf8() == -1
    doAssert view.text.runeLen + 1 == view.offsets.len
