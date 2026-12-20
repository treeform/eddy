when defined(windows):
  import std/os

  if getCommand() in ["c", "cc", "cpp", "compile", "r"]:
    let
      assets = thisDir().parentDir / "data"
      script = assets / "eddy.rc"
    mkDir(nimcacheDir())
    when defined(vcc):
      let resource = nimcacheDir() / "eddy-icon.res"
      exec quoteShellCommand(["rc", "/nologo", "/i", assets, "/fo", resource, script])
    else:
      let resource = nimcacheDir() / "eddy-icon.o"
      exec quoteShellCommand(["windres", "-I", assets, "-i", script, "-O", "coff", "-o", resource])
    switch("link", resource)
