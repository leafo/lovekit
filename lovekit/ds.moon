
-- the second screen of a handheld with two, like the RG DS. callbacks are set
-- on the screen the way they are on love:
--
--   second = SecondScreen default: "one"
--   second.draw = -> ...
--   second.touchpressed = (id, x, y) -> ...
--
--   love.load = ->
--     second\install!
--
-- the screens can be arranged a few ways, and the game draws and takes
-- touches the same in all of them:
--
--   one        love's window alone, the second screen never opens
--   split      both in love's window, the second below the first, or beside
--              it when the display is too short. split:below and split:right
--              pick one
--   window     a desktop window of its own, the mouse over it is the finger
--   display:2  fullscreen on that display, a real panel with its own touch.
--              love makes one window, this opens another through SDL2 and
--              draws on it with love's own gl context
--
-- whatever launches the game names the arrangement in the LOVEKIT_SCREENS
-- environment variable. without it a handheld's second panel is used when
-- one is found, otherwise the game's default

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

-- BananaOS RG DS compatibility: ensure the second panel's backlight is on when we start the game
BANANAOS_PANEL_OFF = "/run/banana/panel-off"
bananaos_light_panel = ->
  file = io.open BANANAOS_PANEL_OFF
  return unless file
  backlight = file\read "*l"
  file\close!
  return unless backlight and backlight != ""

  os.remove BANANAOS_PANEL_OFF
  if power = io.open "#{backlight}/bl_power", "w"
    power\write "0"
    power\close!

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

-- the arrangement and its argument out of a string like "display:2"
parse_arrangement = (str) ->
  mode, arg = str\match "^(%a+):?(%w*)$"
  arg = nil if arg == ""

  valid = switch mode
    when "one", "window"
      not arg
    when "split"
      not arg or arg == "below" or arg == "right"
    when "display"
      arg = tonumber arg
      arg and arg >= 1

  error "bad screen arrangement: #{str}" unless valid
  mode, arg

class SecondScreen
  -- whether the screen is open and its callbacks are being called
  installed: false

  -- the arrangement in use once installed: "split", "window" or "display"
  mode: nil

  -- callbacks, called without self like love's:
  --   draw: this screen's frame, once for each of love's
  --   touchpressed, touchmoved, touchreleased: the touch panel, with love's
  --     arguments and the position on this screen. left unset, love's own
  --     callback gets the touch

  -- opts:
  --   default: the arrangement when nothing else decides, "one" if left out
  --   title: the desktop window's title
  new: (@opts={}) =>

  -- opens the screen, once love's window is open. false and the reason when
  -- there's one screen. close before calling love.window.setMode again
  install: =>
    return true if @installed

    -- a mistyped arrangement stops the game with its message
    asked = os.getenv "LOVEKIT_SCREENS"
    asked = nil if asked == ""
    mode, arg = if asked then parse_arrangement asked
    default_mode, default_arg = parse_arrangement @opts.default or "one"

    -- anything that goes wrong past here leaves the game on one screen
    passed, ok, reason = pcall ->
      unless mode
        if display = @find_panel!
          mode, arg = "display", display
        else
          mode, arg = default_mode, default_arg

      switch mode
        when "one"
          false, "one screen"
        when "split"
          @install_split arg
        when "window"
          @install_window!
        when "display"
          @install_display arg

    return false, "second screen failed: #{ok}" unless passed
    return false, reason unless ok

    @mode = mode
    @installed = true
    true

  -- the display of a handheld's other panel, counted from 1. a handheld is
  -- where SDL draws straight to the panels, with no desktop
  find_panel: =>
    return unless @reach_sdl!
    return unless ffi.string(sdl.SDL_GetCurrentVideoDriver!) == "KMSDRM"
    return unless sdl.SDL_GetNumVideoDisplays! >= 2

    if sdl.SDL_GetWindowDisplayIndex(@main) == 0
      2
    else
      1

  -- love's window and gl context, for the arrangements that open a window.
  -- false and the reason when they can't be had
  reach_sdl: =>
    return true if @main

    return false, "luajit's ffi is missing" unless has_ffi
    return false, "love 11 is needed" unless love.getVersion! == 11

    -- a function is only looked up when it's first called, so the calls
    -- are part of finding out whether SDL is there
    ok, main, context = pcall ->
      load_sdl!
      sdl.SDL_GL_GetCurrentWindow!, sdl.SDL_GL_GetCurrentContext!
    return false, "SDL2 can't be reached: #{main}" unless ok

    return false, "love's window isn't open" if main == nil or context == nil

    @main, @context = main, context
    true

  -- hooks in once a window of ours is open
  opened: (@window) =>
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

    true

  install_display: (display) =>
    ok, reason = @reach_sdl!
    return false, reason unless ok

    if display - 1 == sdl.SDL_GetWindowDisplayIndex @main
      return false, "love's window is on that screen"

    bounds = ffi.new "SDL_Rect"
    if sdl.SDL_GetDisplayBounds(display - 1, bounds) != 0
      return false, sdl_error!

    -- love sizes everything it draws for its own window
    w, h = pair sdl.SDL_GetWindowSize, @main
    unless bounds.w == w and bounds.h == h
      return false, "the screens aren't the same size"

    window = sdl.SDL_CreateWindow @opts.title or "second screen",
      bounds.x, bounds.y, bounds.w, bounds.h,
      SDL_WINDOW_OPENGL + SDL_WINDOW_FULLSCREEN_DESKTOP

    return false, sdl_error! if window == nil

    @opened window
    bananaos_light_panel!

    -- the touch panel is this screen
    for event in *{"touchpressed", "touchmoved", "touchreleased"}
      @hook event, (original, ...) ->
        if @[event]
          @[event] ...
        else
          original ...

    true

  install_window: =>
    ok, reason = @reach_sdl!
    return false, reason unless ok

    if ffi.string(sdl.SDL_GetCurrentVideoDriver!) == "KMSDRM"
      return false, "no desktop to open a window on"

    w, h = pair sdl.SDL_GetWindowSize, @main
    x, y, x2, y2 = desktop_layout @main, w, h
    sdl.SDL_SetWindowPosition @main, x, y
    highdpi = bit.band sdl.SDL_GetWindowFlags(@main), SDL_WINDOW_ALLOW_HIGHDPI
    window = sdl.SDL_CreateWindow @opts.title or "second screen",
      x2, y2, w, h, SDL_WINDOW_OPENGL + highdpi

    return false, sdl_error! if window == nil

    @opened window

    -- love reports the mouse on either window the same way, so what's over
    -- this one is taken out and sent on as a finger
    @hook_mouse (x, y) ->
      return x, y if sdl.SDL_GetMouseFocus! == @window

    true

  -- both screens in love's window. a window grows to hold the second one,
  -- a fullscreen display is cut in half. every size love reports becomes one
  -- screen's, so the game lays out for a screen and not the window
  install_split: (side) =>
    w, h, flags = love.window.getMode!
    desktop_w, desktop_h = love.window.getDesktopDimensions flags.display

    -- a window that already covers its display has nowhere to grow
    fills = flags.fullscreen or w >= desktop_w and h >= desktop_h or
      love._os == "Android" or love._os == "iOS" or love._os == "Web"

    side or= if fills or h * 2 <= desktop_h or w * 2 > desktop_w
      "below"
    else
      "right"

    below = side == "below"

    if fills
      if below
        h = math.floor h / 2
      else
        w = math.floor w / 2
    else
      flags.x, flags.y = nil
      unless love.window.setMode below and w or w * 2, below and h * 2 or h, flags
        return false, "the window can't be made bigger"

    @w, @h = w, h
    @x, @y = if below then 0, h else w, 0
    @restore = {}

    sizes = {
      getWidth: -> @w
      getHeight: -> @h
      getDimensions: -> @w, @h
      getPixelWidth: -> @w * g.getDPIScale!
      getPixelHeight: -> @h * g.getDPIScale!
      getPixelDimensions: -> @w * g.getDPIScale!, @h * g.getDPIScale!
    }

    for name, fn in pairs sizes
      original = g[name]
      table.insert @restore, -> g[name] = original
      g[name] = fn

    -- this screen is drawn over its part of the frame before it goes out
    present = g.present
    table.insert @restore, -> g.present = present
    g.present = (...) ->
      @present_split!
      present ...

    inside = (x, y) ->
      x, y = x - @x, y - @y
      return x, y if x >= 0 and y >= 0 and x < @w and y < @h

    -- touch id to true for the fingers that came down on this screen
    fingers = {}

    @hook "touchpressed", (original, id, x, y, ...) ->
      sx, sy = inside x, y
      if sx
        fingers[id] = true
        @touch "touchpressed", id, sx, sy, ...
      else
        original id, x, y, ...

    @hook "touchmoved", (original, id, x, y, ...) ->
      if fingers[id]
        @touch "touchmoved", id, x - @x, y - @y, ...
      else
        original id, x, y, ...

    @hook "touchreleased", (original, id, x, y, ...) ->
      if fingers[id]
        fingers[id] = nil
        @touch "touchreleased", id, x - @x, y - @y, ...
      else
        original id, x, y, ...

    @hook_mouse inside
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

  -- the mouse on this screen is a finger, with "mouse" as the touch id.
  -- on_screen gives the position on this screen of a mouse that's over it
  hook_mouse: (on_screen) =>
    held = false
    offset_x, offset_y = 0, 0
    -- buttons whose press went to love, so their release does too
    passed = {}

    @hook "mousepressed", (original, x, y, button, is_touch, ...) ->
      sx, sy = on_screen x, y
      unless sx
        passed[button] = true
        return original x, y, button, is_touch, ...

      -- a real finger has already arrived as a touch
      return if is_touch
      held = true
      offset_x, offset_y = x - sx, y - sy
      @touch "touchpressed", "mouse", sx, sy, 0, 0, 1

    @hook "mousemoved", (original, x, y, dx, dy, is_touch, ...) ->
      if held
        @touch "touchmoved", "mouse", x - offset_x, y - offset_y, dx, dy, 1
      elseif not on_screen x, y
        original x, y, dx, dy, is_touch, ...

    @hook "mousereleased", (original, x, y, button, is_touch, ...) ->
      if passed[button]
        passed[button] = nil
        original x, y, button, is_touch, ...
      elseif held
        held = false
        @touch "touchreleased", "mouse", x - offset_x, y - offset_y, 0, 0, 1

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

  -- clean state, a cleared target, then the game's draw callback. the error
  -- is returned so the caller can put its target back first
  run_draw: =>
    g.push "all"
    g.origin!
    g.clear g.getBackgroundColor!
    ok, err = xpcall @draw, debug.traceback
    g.pop!
    ok, err

  present: =>
    return unless @draw and @window

    @match_size! if @mode == "window"

    if sdl.SDL_GL_MakeCurrent(@window, @context) != 0
      print "second screen: #{sdl_error!}"
      @close!
      return

    ok, err = @run_draw!

    g.flushBatch!
    sdl.SDL_GL_SwapWindow @window
    sdl.SDL_GL_MakeCurrent @main, @context

    error err, 0 unless ok

    @pace! if @mode == "window"

  -- drawn to a canvas so the game's own scissors, origin and canvases work
  -- as they do on a screen, then put over this screen's part of the window.
  -- that happens every frame, with the last frame when there's no draw
  -- callback, so nothing the first screen draws past its edge is ever seen
  present_split: =>
    unless @canvas
      @canvas = g.newCanvas @w, @h
      g.push "all"
      g.setCanvas @canvas
      g.clear g.getBackgroundColor!
      g.pop!

    ok, err = true

    g.push "all"
    if @draw
      g.setCanvas @canvas
      ok, err = @run_draw!
    g.setCanvas!
    g.origin!
    g.setScissor!
    g.setShader!
    g.setColor 1, 1, 1, 1
    g.setBlendMode "replace", "premultiplied"
    g.draw @canvas, @x, @y
    g.pop!

    error err, 0 unless ok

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
    @mode = nil

    fn! for fn in *@restore
    @restore_quit! if @restore_quit
    @quit = nil

    if @canvas
      @canvas\release!
      @canvas = nil

    if @window
      sdl.SDL_GL_MakeCurrent @main, @context
      sdl.SDL_DestroyWindow @window
      @window = nil

{ :SecondScreen, :parse_arrangement }
