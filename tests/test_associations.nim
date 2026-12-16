import
  std/[os, strutils, tables],
  ../src/eddy/[associations, languages]

const Data = currentSourcePath.parentDir.parentDir / "data"

block:
  echo "Testing language detection and alternative file associations"
  let index = loadLanguageIndex(Data / "languages" / "index.json")
  for extension, name in index.extensions:
    let matches = index.candidates("x." & extension.toUpperAscii(), "")
    doAssert matches[0] == name
    for i, id in matches:
      doAssert id in index.names or id in ExtraNames
      doAssert matches.find(id) == i
  doAssert index.candidates("file.M", "") ==
    @["matlab", "objective-c", "octave"]
  doAssert index.candidates("sample.sql", "") ==
    @["plsql", "mysql", "tsql", "teradata-sql"]
  doAssert index.candidates("app.conf", "")[0 .. 1] == @["apache-conf", "ini"]
  for path in ["app.config", ".config", "config"]:
    let matches = index.candidates(path, "")
    doAssert matches[0] == "ini"
    doAssert "xml" in matches and "toml" in matches and "yaml" in matches
  doAssert index.candidates("Makefile.PY", "#! /bin/bash") ==
    @["python", "bash", "makefile"]
  doAssert index.candidates("Makefile", "#!/usr/bin/env Python3") ==
    @["python", "makefile"]
  doAssert index.candidates("demo.py", "#! /usr/bin/python") == @["python"]
  doAssert index.candidates("test.nim" / "file", "").len == 0
  doAssert index.candidates("plain.txt", "").len == 0
  doAssert index.candidates("", "").len == 0
  doAssert displayName("cplusplus") == "C/C++"
  doAssert displayName("objective-c") == "Objective-C"

  echo "Testing additional Eddy language definitions"
  for id in ExtraNames:
    let definition = loadLanguage(Data / "extra" / id & ".json")
    doAssert definition.name == id and definition.keywords.len > 0
  doAssert index.candidates("input.tsx", "") == @["typescript"]
  doAssert index.candidates("build.yml", "") == @["yaml"]
  doAssert index.candidates("events.JSONL", "") == @["json"]
  doAssert index.candidates("settings.toml", "") == @["toml"]

  echo "Testing Nim scripts and configuration files"
  for path in ["main.nim", "config.nims", "build.NIMS", "project.nimble"]:
    doAssert index.candidates(path, "") == @["nim"]
  let formats = index.candidates("app.config", "")
  for path in ["nim.cfg", "app.nim.cfg", "local.CFG", ".cfg"]:
    doAssert index.candidates(path, "") == @["nim"] & formats
  doAssert index.candidates("project" / "nim.cfg", "--path:src")[0] == "nim"
