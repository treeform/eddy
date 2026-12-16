import
  opengl, pixie, vmath,
  documents

proc integer(name: GLenum): GLint {.raises: [GLerror].} =
  ## Reads one setting from the current OpenGL context.
  glGetIntegerv(name, result.addr)

proc readFrame(size: IVec2): Image {.raises: [GLerror, PixieError].} =
  ## Reads tightly packed RGBA pixels starting at the bottom of the frame.
  const Settings = [
    GL_PACK_ALIGNMENT, GL_PACK_ROW_LENGTH,
    GL_PACK_SKIP_ROWS, GL_PACK_SKIP_PIXELS
  ]
  let buffer = integer(GL_PIXEL_PACK_BUFFER_BINDING)
  var previous: array[Settings.len, GLint]
  for i, setting in Settings:
    previous[i] = integer(setting)
  defer:
    glBindBuffer(GL_PIXEL_PACK_BUFFER, buffer.GLuint)
    for i, setting in Settings:
      glPixelStorei(setting, previous[i])
  glBindBuffer(GL_PIXEL_PACK_BUFFER, 0)
  glPixelStorei(GL_PACK_ALIGNMENT, 4)
  glPixelStorei(GL_PACK_ROW_LENGTH, 0)
  glPixelStorei(GL_PACK_SKIP_ROWS, 0)
  glPixelStorei(GL_PACK_SKIP_PIXELS, 0)
  result = newImage(size.x, size.y)
  glReadPixels(
    0,
    0,
    size.x,
    size.y,
    GL_RGBA,
    GL_UNSIGNED_BYTE,
    result.data[0].addr
  )
  result.flipVertical()

proc capture*(size: IVec2, path: string, draw: proc()) =
  ## Draws one frame into a private OpenGL target and writes it as a PNG.
  if path.len == 0 or '\0' in path:
    raise newException(EddyError, "Enter a valid screenshot path.")
  try:
    let limit = min(integer(GL_MAX_RENDERBUFFER_SIZE), 8192)
    if size.x <= 0 or size.y <= 0 or size.x > limit or size.y > limit or
      size.x.int64 * size.y.int64 > 32 * 1024 * 1024:
        raise newException(EddyError, "Unsupported screenshot dimensions.")
    let
      drawing = integer(GL_DRAW_FRAMEBUFFER_BINDING)
      reading = integer(GL_READ_FRAMEBUFFER_BINDING)
      buffer = integer(GL_RENDERBUFFER_BINDING)
    var
      viewport: array[4, GLint]
      frame, color: GLuint
    glGetIntegerv(GL_VIEWPORT, viewport[0].addr)
    defer:
      glBindFramebuffer(GL_DRAW_FRAMEBUFFER, drawing.GLuint)
      glBindFramebuffer(GL_READ_FRAMEBUFFER, reading.GLuint)
      glBindRenderbuffer(GL_RENDERBUFFER, buffer.GLuint)
      glViewport(viewport[0], viewport[1], viewport[2], viewport[3])
      glDeleteFramebuffers(1, frame.addr)
      glDeleteRenderbuffers(1, color.addr)
    glGenFramebuffers(1, frame.addr)
    glBindFramebuffer(GL_FRAMEBUFFER, frame)
    glGenRenderbuffers(1, color.addr)
    glBindRenderbuffer(GL_RENDERBUFFER, color)
    glRenderbufferStorage(GL_RENDERBUFFER, GL_RGBA8, size.x, size.y)
    glFramebufferRenderbuffer(
      GL_FRAMEBUFFER,
      GL_COLOR_ATTACHMENT0,
      GL_RENDERBUFFER,
      color
    )
    if glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE:
      raise newException(EddyError, "Cannot create the screenshot framebuffer.")
    glViewport(0, 0, size.x, size.y)
    draw()
    glBindFramebuffer(GL_READ_FRAMEBUFFER, frame)
    glReadBuffer(GL_COLOR_ATTACHMENT0)
    writeFile(path, readFrame(size).encodeImage(PngFormat))
  except GLerror, PixieError, IOError:
    let message = "Cannot capture Eddy. " & getCurrentExceptionMsg()
    raise newException(EddyError, message)
