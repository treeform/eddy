import
  std/[os, strutils, tables],
  languages

const
  ConfigFormats = @[
    "ini", "apache-conf", "xml", "toml", "yaml", "json", "tidy-conf"
  ]

proc displayName*(id: string): string {.raises: [].} =
  ## Formats the language ID without changing its data filename.
  case id
  of "actionscript": "ActionScript"
  of "apache-conf": "Apache config"
  of "autolisp": "AutoLISP"
  of "cmake": "CMake"
  of "coldfusion": "ColdFusion"
  of "cplusplus": "C/C++"
  of "csharp": "C#"
  of "directx-fx": "DirectX FX"
  of "directx-mesh": "DirectX Mesh"
  of "fortran77": "Fortran 77"
  of "fortran90": "Fortran 90"
  of "graphql": "GraphQL"
  of "javascript": "JavaScript"
  of "ks": "Kickstart"
  of "latex": "LaTeX"
  of "markdown-mdx": "MDX (Markdown)"
  of "matlab": "MATLAB"
  of "mdx": "MDX (database)"
  of "mirc": "mIRC"
  of "mysql": "MySQL"
  of "objective-c": "Objective-C"
  of "ocaml": "OCaml"
  of "php3-4": "PHP 3/4"
  of "plsql": "PL/SQL"
  of "postscript": "PostScript"
  of "powershell": "PowerShell"
  of "protobuf": "Protocol Buffers"
  of "restructuredtext": "reStructuredText"
  of "tcltk": "Tcl/Tk"
  of "teradata-sql": "Teradata SQL"
  of "tidy-conf": "Tidy config"
  of "tsql": "T-SQL"
  of "typescript": "TypeScript"
  of "vbscript": "VBScript"
  of "visualbasic": "Visual Basic"
  of "abap", "admb", "ansys-apdl", "asp", "basic", "cobol", "css", "dtml",
    "glsl", "hlsl", "html", "ini", "json", "jsp", "mxml", "nsis", "php",
    "php5", "rsi-idl", "sas", "scss", "spss", "toml", "vhdl", "vrml", "vxml",
    "wgsl", "wml", "xml", "xsd", "xsl", "xslt", "xul", "yaml":
      id.toUpperAscii()
  else:
    if id.endsWith("-asm"):
      id[0 ..< ^4].toUpperAscii() & " assembly"
    else:
      id.replace('-', ' ').capitalizeAscii()

proc extraMatches(extension: string): seq[string] {.raises: [].} =
  ## Supplements the original links without replacing their preferred language.
  case extension
  of "nim", "nims", "nimble": @["nim"]
  of "nifty": @["nifty"]
  of "json", "jsonl", "ndjson", "geojson": @["json"]
  of "jsonc", "json5": @["json", "javascript"]
  of "toml": @["toml"]
  of "ts", "tsx", "mts", "cts": @["typescript"]
  of "yaml", "yml": @["yaml"]
  of "md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "rmd", "qmd":
    @["markdown"]
  of "mdx": @["markdown-mdx", "markdown"]
  of "rst", "rest": @["restructuredtext"]
  of "diff", "patch": @["diff"]
  of "rs": @["rust"]
  of "go", "swift", "dart", "vue", "svelte", "scss", "less", "cmake",
    "nix", "wgsl":
      @[extension]
  of "zig", "zon": @["zig"]
  of "kt", "kts": @["kotlin"]
  of "jl": @["julia"]
  of "scala", "sc": @["scala"]
  of "groovy", "gradle", "gvy", "gy", "gsh": @["groovy"]
  of "ps1", "psm1", "psd1": @["powershell"]
  of "ex", "exs": @["elixir"]
  of "dockerfile", "containerfile": @["dockerfile"]
  of "tf", "tfvars": @["terraform"]
  of "graphql", "graphqls", "gql": @["graphql"]
  of "proto": @["protobuf"]
  of "glsl", "vert", "frag", "geom", "comp", "tesc", "tese": @["glsl"]
  of "hlsli": @["hlsl"]
  of "cfg": @["nim"] & ConfigFormats
  of "config", "conf": ConfigFormats
  of "editorconfig", "gitconfig", "gitmodules", "properties": @["ini"]
  of "env", "bashrc", "bash_profile", "zshrc", "profile", "command": @["bash"]
  of "m": @["objective-c", "octave"]
  of "mm": @["objective-c", "cplusplus"]
  of "h": @["objective-c"]
  of "inl", "ipp", "tpp", "ixx": @["cplusplus"]
  of "cjs", "mjs", "jsx": @["javascript"]
  of "pyi", "pyw": @["python"]
  of "plist", "svg", "csproj", "fsproj", "xaml", "rss", "atom": @["xml"]
  of "xhtml": @["html", "xml"]
  of "mk": @["makefile"]
  of "sql": @["mysql", "tsql", "teradata-sql"]
  of "mysql", "tsql", "plsql": @[extension]
  of "r", "rscript": @["r"]
  of "php": @["php5", "php3-4"]
  of "php3", "php4": @["php3-4"]
  of "php5": @["php5", "php"]
  of "asm":
    @["gnu-asm", "netwide-asm", "flat-asm", "68000-asm", "69r000-asm",
      "8051-asm", "dsp-asm", "dspic-asm", "lc2-asm", "mit-asm", "pic-asm",
      "tms320c6x-asm", "z80-asm"]
  of "apdl", "ans": @["ansys-apdl"]
  of "b": @["pickbasic"]
  of "bas": @["basic", "rapidq-basic", "pickbasic", "yabasic"]
  of "e": @["eiffel"]
  of "fx", "fxh": @["directx-fx"]
  of "ks": @["ks"]
  of "lsp": @["autolisp"]
  of "mac": @["osdd"]
  of "mrc": @["mirc"]
  of "pl": @["prolog"]
  of "prg": @["fivewin"]
  of "pro": @["prolog", "rsi-idl"]
  of "rtpi": @["rtpi"]
  of "scm": @["siod"]
  of "t": @["tads"]
  of "tpl": @["admb"]
  of "x": @["directx-mesh"]
  of "yab": @["yabasic"]
  else: @[]

proc candidates*(index: LanguageIndex, path, firstLine: string): seq[string]
    {.raises: [].} =
  ## Ranks extension, first line and path matches, keeping each language once.
  let
    lowerPath = path.toLowerAscii()
    filename = lowerPath.extractFilename()
    dot = filename.rfind('.')
    line = firstLine.toLowerAscii()

  template suggest(id: string) =
    ## Preserves the first occurrence of a language.
    let name = id
    if name.len > 0 and name notin result:
      result.add(name)

  if dot >= 0:
    let extension = filename[dot + 1 .. ^1]
    suggest(index.extensions.getOrDefault(extension))
    for id in extraMatches(extension):
      suggest(id)
  elif filename == "config":
    for id in extraMatches("config"):
      suggest(id)
  if filename in ["dockerfile", "containerfile"] or
    filename.startsWith("dockerfile.") or
    filename.startsWith("containerfile."):
      suggest("dockerfile")
  elif filename == "cmakelists.txt" or filename.endsWith(".cmake.in"):
    suggest("cmake")
  elif filename == "jenkinsfile":
    suggest("groovy")
  elif filename in ["gemfile", "rakefile", "vagrantfile"]:
    suggest("ruby")
  elif filename in ["cargo.lock", "poetry.lock", "uv.lock"]:
    suggest("toml")

  if line.startsWith("#!"):
    for word in line[2 .. ^1].splitWhitespace():
      let command = word.extractFilename()
      if command == "env" or command.startsWith("-"):
        continue
      case command
      of "node", "nodejs", "bun", "deno": suggest("javascript")
      of "sh", "zsh", "dash": suggest("bash")
      of "pwsh": suggest("powershell")
      of "elixir", "julia", "groovy", "kotlin", "ruby", "swift":
        suggest(command)
      else:
        discard
      break
  for pattern, id in index.firstLines:
    if pattern.toLowerAscii() in line:
      suggest(id)
  for pattern, id in index.pathNames:
    if pattern.toLowerAscii() in lowerPath:
      suggest(id)
