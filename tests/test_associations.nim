import
  std/[os, strutils, tables],
  ../src/eddy/[associations, catalogs, languages]

const Data = currentSourcePath.parentDir.parentDir / "data"

block:
  echo "Testing language detection and alternative file associations"
  let
    index = loadLanguageIndex(Data / "languages" / "index.json")
    bundled = catalog()
  for extension, name in index.extensions:
    let matches = index.candidates("x." & extension.toUpperAscii(), "")
    doAssert matches[0] == name
    for i, id in matches:
      doAssert id in bundled.names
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
  var covered: seq[string]
  for (path, expected) in [
    ("input.tsx", "typescript"), ("build.yml", "yaml"), ("main.nim", "nim"),
    ("main.nifty", "nifty"), ("module.NIFTY", "nifty"),
    ("events.JSONL", "json"), ("settings.toml", "toml"), ("Cargo.lock", "toml"),
    ("README.md", "markdown"), ("intro.MARKDOWN", "markdown"),
    ("index.rst", "restructuredtext"), ("main.rs", "rust"), ("a.go", "go"),
    ("app.zig", "zig"), ("build.zig.zon", "zig"), ("App.swift", "swift"),
    ("Main.kt", "kotlin"), ("settings.gradle.kts", "kotlin"),
    ("main.dart", "dart"), ("program.jl", "julia"), ("build.ps1", "powershell"),
    ("script.psm1", "powershell"), ("mix.exs", "elixir"), ("a.scala", "scala"),
    ("app.groovy", "groovy"), ("build.gradle", "groovy"),
    ("Jenkinsfile", "groovy"), ("app.vue", "vue"), ("app.svelte", "svelte"),
    ("style.scss", "scss"), ("style.less", "less"),
    ("Dockerfile", "dockerfile"), ("Dockerfile.dev", "dockerfile"),
    ("test.Dockerfile", "dockerfile"),
    ("Containerfile", "dockerfile"), ("CMakeLists.txt", "cmake"),
    ("FindLib.cmake", "cmake"), ("config.cmake.in", "cmake"),
    ("flake.nix", "nix"), ("main.tf", "terraform"), ("dev.tfvars", "terraform"),
    ("schema.graphql", "graphql"), ("query.gql", "graphql"),
    ("api.proto", "protobuf"), ("code.patch", "diff"), ("git.diff", "diff"),
    ("shader.vert", "glsl"), ("a.frag", "glsl"), ("shader.wgsl", "wgsl")
  ]:
    doAssert bundled.candidates("src" / path, "") == @[expected], path
    doAssert expected in bundled.names
    covered.add(expected)
  doAssert bundled.candidates("file.ex", "") == @["euphoria", "elixir"]
  doAssert bundled.candidates("post.MDX", "") ==
    @["mdx", "markdown-mdx", "markdown"]
  doAssert displayName("mdx") != displayName("markdown-mdx")
  covered.add("markdown-mdx")
  for i, id in bundled.names:
    doAssert bundled.names.find(id) == i
    doAssert id in index.names or id in covered, id
  doAssert bundled.candidates("x", "#!/usr/bin/env pwsh") == @["powershell"]
  doAssert bundled.candidates("x", "#!/usr/bin/env -S julia") == @["julia"]
  doAssert bundled.candidates("x", "#!/bin/sh") == @["bash"]
  doAssert bundled.candidates("x.rs", "#!/usr/bin/node") ==
    @["rust", "javascript"]
  doAssert bundled.candidates("Dockerfile" / "notes.txt", "").len == 0

  echo "Testing Nim scripts and configuration files"
  for path in ["main.nim", "config.nims", "build.NIMS", "project.nimble"]:
    doAssert index.candidates(path, "") == @["nim"]
  let formats = index.candidates("app.config", "")
  for path in ["nim.cfg", "app.nim.cfg", "local.CFG", ".cfg"]:
    doAssert index.candidates(path, "") == @["nim"] & formats
  doAssert index.candidates("project" / "nim.cfg", "--path:src")[0] == "nim"
