
-- the second screen of a handheld with two, like the RG DS. love makes one
-- window, this opens another through SDL2 and draws on it with love's own gl
-- context. callbacks are set on the screen the way they are on love:
--
--   second = SecondScreen desktop: true
--   second.draw = -> ...
--   second.touchpressed = (id, x, y) -> ...
--
--   love.load = ->
--     second\install!
--
-- whatever launches the game can set the LOVEKIT_SCREENS environment
-- variable: 2 opens the second screen as a window on a desktop, 1 keeps to
-- love's window anywhere

{graphics: g} = love

has_ffi, ffi = pcall require, "ffi"
bit = require "bit" if has_ffi

SDL_WINDOW_OPENGL = 0x2
SDL_WINDOW_FULLSCREEN_DESKTOP = 0x1001
SDL_WINDOW_ALLOW_HIGHDPI = 0x2000

local sdl

load_sdl = ->
  return sdl if sdl

  ffi.cdef [[
    typedef struct SDL_Window SDL_Window;
    typedef struct { int x, y, w, h; } SDL_Rect;
    const char *SDL_GetCurrentVideoDriver(void);
    const char *SDL_GetError(void);
    int SDL_GetNumVideoDisplays(void);
    int SDL_GetDisplayBounds(int display, SDL_Rect *rect);
    int SDL_GetWindowDisplayIndex(SDL_Window *window);
    uint32_t SDL_GetWindowFlags(SDL_Window *window);
    void SDL_GetWindowPosition(SDL_Window *window, int *x, int *y);
    void SDL_SetWindowPosition(SDL_Window *window, int x, int y);
    int SDL_GetDisplayUsableBounds(int display, SDL_Rect *rect);
    void SDL_GetWindowSize(SDL_Window *window, int *w, int *h);
    void SDL_SetWindowSize(SDL_Window *window, int w, int h);
    SDL_Window *SDL_CreateWindow(const char *title, int x, int y, int w, int h, uint32_t flags);
    void SDL_DestroyWindow(SDL_Window *window);
    SDL_Window *SDL_GetMouseFocus(void);
    SDL_Window *SDL_GL_GetCurrentWindow(void);
    void *SDL_GL_GetCurrentContext(void);
    int SDL_GL_MakeCurrent(SDL_Window *window, void *context);
    void SDL_GL_GetDrawableSize(SDL_Window *window, int *w, int *h);
    void SDL_GL_SwapWindow(SDL_Window *window);
  ]]

  sdl = if ffi.os == "Windows" then ffi.load "SDL2" else ffi.C
  sdl

sdl_error = -> ffi.string sdl.SDL_GetError!

pair = (fn, window) ->
  a, b = ffi.new("int[1]"), ffi.new("int[1]")
  fn window, a, b
  a[0], b[0]

-- where two desktop windows of a size go: one above the other like the
-- device when the display is tall enough, otherwise side by side. returns
-- the position of love's window, then the second one's
desktop_layout = (main, w, h) ->
  x, y = pair sdl.SDL_GetWindowPosition, main
  area = ffi.new "SDL_Rect"
  if sdl.SDL_GetDisplayUsableBounds(sdl.SDL_GetWindowDisplayIndex(main), area) != 0
    return x, y, x, y + h

  -- room left for the title bars
  gap = 40

  if h * 2 + gap <= area.h
    top = area.y + math.floor (area.h - h * 2 - gap) / 2
    x, top + gap / 2, x, top + h + gap
  elseif w * 2 <= area.w
    left = area.x + math.floor (area.w - w * 2) / 2
    left, y, left + w, y
  else
    x, y, x, y + h

class SecondScreen
  -- whether the screen is open and its callbacks are being called
  installed: false

  -- callbacks, called without self like love's:
  --   draw: this screen's frame, once for each of love's
  --   touchpressed, touchmoved, touchreleased: the touch panel, with love's
  --     arguments. left unset, love's own callback gets the touch

  -- opts:
  --   desktop: open a plain window where there's no second panel, without
  --     being asked by LOVEKIT_SCREENS. the mouse over it is the finger, with
  --     "mouse" as the touch id
  --   display: the panel to take, counted from 1 like love's displays
  --   title: the desktop window's title
  new: (@opts={}) =>

  -- how many screens LOVEKIT_SCREENS asks for
  asked_screens: =>
    count = os.getenv "LOVEKIT_SCREENS"
    return unless count and count != ""
    error "bad LOVEKIT_SCREENS, expected 1 or 2: #{count}" unless count == "1" or count == "2"
    tonumber count

  -- opens the screen, once love's window is open. false and the reason when
  -- there's no second screen. close before calling love.window.setMode again
  install: =>
    return true if @installed

    asked = @asked_screens!
    return false, "one screen asked for" if asked == 1
    desktop = @opts.desktop or asked == 2

    return false, "luajit's ffi is missing" unless has_ffi
    return false, "love 11 is needed" unless love.getVersion! == 11

    ok, err = pcall load_sdl
    return false, "SDL2 can't be reached: #{err}" unless ok

    main = sdl.SDL_GL_GetCurrentWindow!
    context = sdl.SDL_GL_GetCurrentContext!
    return false, "love's window isn't open" if main == nil or context == nil

    w, h = pair sdl.SDL_GetWindowSize, main
    title = @opts.title or "second screen"
    handheld = ffi.string(sdl.SDL_GetCurrentVideoDriver!) == "KMSDRM"

    window = if handheld
      count = sdl.SDL_GetNumVideoDisplays!
      return false, "one screen" if count < 2

      ours = sdl.SDL_GetWindowDisplayIndex main
      display = if @opts.display
        @opts.display - 1
      elseif ours == 0
        1
      else
        0

      return false, "love's window is on that screen" if display == ours

      bounds = ffi.new "SDL_Rect"
      if sdl.SDL_GetDisplayBounds(display, bounds) != 0
        return false, sdl_error!

      -- love sizes everything it draws for its own window
      unless bounds.w == w and bounds.h == h
        return false, "the screens aren't the same size"

      sdl.SDL_CreateWindow title, bounds.x, bounds.y, bounds.w, bounds.h,
        SDL_WINDOW_OPENGL + SDL_WINDOW_FULLSCREEN_DESKTOP
    elseif desktop and love._os != "Android" and love._os != "iOS"
      x, y, x2, y2 = desktop_layout main, w, h
      sdl.SDL_SetWindowPosition main, x, y
      highdpi = bit.band sdl.SDL_GetWindowFlags(main), SDL_WINDOW_ALLOW_HIGHDPI
      sdl.SDL_CreateWindow title, x2, y2, w, h, SDL_WINDOW_OPENGL + highdpi
    else
      return false, "one screen"

    return false, sdl_error! if window == nil

    @main, @window, @context, @handheld = main, window, context, handheld
    @w, @h = g.getDimensions!
    @restore = {}

    -- this screen's frame goes out right after love's own. switching
    -- windows part way through a frame loses what love has drawn so far
    present = g.present
    table.insert @restore, -> g.present = present
    g.present = (...) ->
      present ...
      @hook_quit!
      @present!

    if handheld
      @hook_touches!
    else
      @hook_mouse!

    @installed = true
    true

  -- replaces one of love's event handlers until the screen closes
  hook: (event, fn) =>
    original = love.handlers[event]
    table.insert @restore, -> love.handlers[event] = original
    love.handlers[event] = (...) -> fn original, ...

  -- our callback for a touch, or love's when it isn't set
  touch: (event, ...) =>
    handler = @[event] or love[event]
    handler ... if handler

  -- a handheld's touch panel is this screen
  hook_touches: =>
    for event in *{"touchpressed", "touchmoved", "touchreleased"}
      @hook event, (original, ...) ->
        if @[event]
          @[event] ...
        else
          original ...

  -- the mouse over a desktop window is the finger. love reports clicks on
  -- either window the same way, so the ones over this one are taken out
  hook_mouse: =>
    held = false

    @hook "mousepressed", (original, x, y, ...) ->
      held = sdl.SDL_GetMouseFocus! == @window
      if held
        @touch "touchpressed", "mouse", x, y, 0, 0, 1
      else
        original x, y, ...

    @hook "mousemoved", (original, x, y, dx, dy, ...) ->
      if held
        @touch "touchmoved", "mouse", x, y, dx, dy, 1
      elseif sdl.SDL_GetMouseFocus! != @window
        original x, y, dx, dy, ...

    @hook "mousereleased", (original, x, y, ...) ->
      if held
        held = false
        @touch "touchreleased", "mouse", x, y, 0, 0, 1
      else
        original x, y, ...

  -- closes this window when the game quits, so both screens go dark
  -- together. love only closes its own. checked every frame since a game can
  -- set love.quit at any time
  hook_quit: =>
    return if @quit and love.quit == @quit

    game_quit = love.quit
    @quit = (...) ->
      return true if game_quit and game_quit ...
      @close!
      false

    @restore_quit = ->
      love.quit = game_quit if love.quit == @quit

    love.quit = @quit

  present: =>
    fn = @draw
    return unless fn and @window

    @match_size! unless @handheld

    if sdl.SDL_GL_MakeCurrent(@window, @context) != 0
      print "second screen: #{sdl_error!}"
      @close!
      return

    g.push "all"
    g.origin!
    g.clear g.getBackgroundColor!

    ok, err = xpcall fn, debug.traceback

    g.pop!
    g.flushBatch!
    sdl.SDL_GL_SwapWindow @window
    sdl.SDL_GL_MakeCurrent @main, @context

    error err, 0 unless ok

    @pace! unless @handheld

  -- a desktop stops waiting for the display once the windows take turns, so
  -- the frame is held to the refresh rate here. a handheld's panels each
  -- wait for their own frame
  pace: =>
    _, _, flags = love.window.getMode!
    return if flags.vsync == 0

    rate = flags.refreshrate
    rate = 60 unless rate and rate > 0

    now = love.timer.getTime!
    next_frame = (@last_frame or now) + 1 / rate
    love.timer.sleep next_frame - now if next_frame > now
    @last_frame = math.max next_frame, now

  -- keeps a desktop window the size of love's, which everything is drawn for
  match_size: =>
    w, h = g.getDimensions!
    return if w == @w and h == @h
    @w, @h = w, h
    sdl.SDL_SetWindowSize @window, pair sdl.SDL_GetWindowSize, @main

  close: =>
    return unless @installed
    @installed = false

    fn! for fn in *@restore
    @restore_quit! if @restore_quit
    @quit = nil

    sdl.SDL_GL_MakeCurrent @main, @context
    sdl.SDL_DestroyWindow @window
    @window = nil

{ :SecondScreen }
