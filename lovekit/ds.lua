local g
g = love.graphics
local has_ffi, ffi = pcall(require, "ffi")
local bit
if has_ffi then
  bit = require("bit")
end
local SDL_WINDOW_OPENGL = 0x2
local SDL_WINDOW_FULLSCREEN_DESKTOP = 0x1001
local SDL_WINDOW_ALLOW_HIGHDPI = 0x2000
local sdl
local load_sdl
load_sdl = function()
  if sdl then
    return sdl
  end
  ffi.cdef([[    typedef struct SDL_Window SDL_Window;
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
  ]])
  if ffi.os == "Windows" then
    sdl = ffi.load("SDL2")
  else
    sdl = ffi.C
  end
  return sdl
end
local sdl_error
sdl_error = function()
  return ffi.string(sdl.SDL_GetError())
end
local BANANAOS_PANEL_OFF = "/run/banana/panel-off"
local bananaos_light_panel
bananaos_light_panel = function()
  local file = io.open(BANANAOS_PANEL_OFF)
  if not (file) then
    return 
  end
  local backlight = file:read("*l")
  file:close()
  if not (backlight and backlight ~= "") then
    return 
  end
  os.remove(BANANAOS_PANEL_OFF)
  do
    local power = io.open(tostring(backlight) .. "/bl_power", "w")
    if power then
      power:write("0")
      return power:close()
    end
  end
end
local pair
pair = function(fn, window)
  local a, b = ffi.new("int[1]"), ffi.new("int[1]")
  fn(window, a, b)
  return a[0], b[0]
end
local desktop_layout
desktop_layout = function(main, w, h)
  local x, y = pair(sdl.SDL_GetWindowPosition, main)
  local area = ffi.new("SDL_Rect")
  if sdl.SDL_GetDisplayUsableBounds(sdl.SDL_GetWindowDisplayIndex(main), area) ~= 0 then
    return x, y, x, y + h
  end
  local gap = 40
  if h * 2 + gap <= area.h then
    local top = area.y + math.floor((area.h - h * 2 - gap) / 2)
    return x, top + gap / 2, x, top + h + gap
  elseif w * 2 <= area.w then
    local left = area.x + math.floor((area.w - w * 2) / 2)
    return left, y, left + w, y
  else
    return x, y, x, y + h
  end
end
local parse_arrangement
parse_arrangement = function(str)
  local mode, arg = str:match("^(%a+):?(%w*)$")
  if arg == "" then
    arg = nil
  end
  local valid
  local _exp_0 = mode
  if "one" == _exp_0 or "window" == _exp_0 then
    valid = not arg
  elseif "split" == _exp_0 then
    valid = not arg or arg == "below" or arg == "right"
  elseif "display" == _exp_0 then
    arg = tonumber(arg)
    valid = arg and arg >= 1
  end
  if not (valid) then
    error("bad screen arrangement: " .. tostring(str))
  end
  return mode, arg
end
local SecondScreen
do
  local _class_0
  local _base_0 = {
    installed = false,
    mode = nil,
    install = function(self)
      if self.installed then
        return true
      end
      local asked = os.getenv("LOVEKIT_SCREENS")
      if asked == "" then
        asked = nil
      end
      local mode, arg
      if asked then
        mode, arg = parse_arrangement(asked)
      end
      local default_mode, default_arg = parse_arrangement(self.opts.default or "one")
      local passed, ok, reason = pcall(function()
        if not (mode) then
          do
            local display = self:find_panel()
            if display then
              mode, arg = "display", display
            else
              mode, arg = default_mode, default_arg
            end
          end
        end
        local _exp_0 = mode
        if "one" == _exp_0 then
          return false, "one screen"
        elseif "split" == _exp_0 then
          return self:install_split(arg)
        elseif "window" == _exp_0 then
          return self:install_window()
        elseif "display" == _exp_0 then
          return self:install_display(arg)
        end
      end)
      if not (passed) then
        return false, "second screen failed: " .. tostring(ok)
      end
      if not (ok) then
        return false, reason
      end
      self.mode = mode
      self.installed = true
      return true
    end,
    find_panel = function(self)
      if not (self:reach_sdl()) then
        return 
      end
      if not (ffi.string(sdl.SDL_GetCurrentVideoDriver()) == "KMSDRM") then
        return 
      end
      if not (sdl.SDL_GetNumVideoDisplays() >= 2) then
        return 
      end
      if sdl.SDL_GetWindowDisplayIndex(self.main) == 0 then
        return 2
      else
        return 1
      end
    end,
    reach_sdl = function(self)
      if self.main then
        return true
      end
      if not (has_ffi) then
        return false, "luajit's ffi is missing"
      end
      if not (love.getVersion() == 11) then
        return false, "love 11 is needed"
      end
      local ok, main, context = pcall(function()
        load_sdl()
        return sdl.SDL_GL_GetCurrentWindow(), sdl.SDL_GL_GetCurrentContext()
      end)
      if not (ok) then
        return false, "SDL2 can't be reached: " .. tostring(main)
      end
      if main == nil or context == nil then
        return false, "love's window isn't open"
      end
      self.main, self.context = main, context
      return true
    end,
    opened = function(self, window)
      self.window = window
      self.w, self.h = g.getDimensions()
      self.restore = { }
      local present = g.present
      table.insert(self.restore, function()
        g.present = present
      end)
      g.present = function(...)
        present(...)
        self:hook_quit()
        return self:present()
      end
      return true
    end,
    install_display = function(self, display)
      local ok, reason = self:reach_sdl()
      if not (ok) then
        return false, reason
      end
      if display - 1 == sdl.SDL_GetWindowDisplayIndex(self.main) then
        return false, "love's window is on that screen"
      end
      local bounds = ffi.new("SDL_Rect")
      if sdl.SDL_GetDisplayBounds(display - 1, bounds) ~= 0 then
        return false, sdl_error()
      end
      local w, h = pair(sdl.SDL_GetWindowSize, self.main)
      if not (bounds.w == w and bounds.h == h) then
        return false, "the screens aren't the same size"
      end
      local window = sdl.SDL_CreateWindow(self.opts.title or "second screen", bounds.x, bounds.y, bounds.w, bounds.h, SDL_WINDOW_OPENGL + SDL_WINDOW_FULLSCREEN_DESKTOP)
      if window == nil then
        return false, sdl_error()
      end
      self:opened(window)
      bananaos_light_panel()
      local _list_0 = {
        "touchpressed",
        "touchmoved",
        "touchreleased"
      }
      for _index_0 = 1, #_list_0 do
        local event = _list_0[_index_0]
        self:hook(event, function(original, ...)
          if self[event] then
            return self[event](...)
          else
            return original(...)
          end
        end)
      end
      return true
    end,
    install_window = function(self)
      local ok, reason = self:reach_sdl()
      if not (ok) then
        return false, reason
      end
      if ffi.string(sdl.SDL_GetCurrentVideoDriver()) == "KMSDRM" then
        return false, "no desktop to open a window on"
      end
      local w, h = pair(sdl.SDL_GetWindowSize, self.main)
      local x, y, x2, y2 = desktop_layout(self.main, w, h)
      sdl.SDL_SetWindowPosition(self.main, x, y)
      local highdpi = bit.band(sdl.SDL_GetWindowFlags(self.main), SDL_WINDOW_ALLOW_HIGHDPI)
      local window = sdl.SDL_CreateWindow(self.opts.title or "second screen", x2, y2, w, h, SDL_WINDOW_OPENGL + highdpi)
      if window == nil then
        return false, sdl_error()
      end
      self:opened(window)
      self:hook_mouse(function(x, y)
        if sdl.SDL_GetMouseFocus() == self.window then
          return x, y
        end
      end)
      return true
    end,
    install_split = function(self, side)
      local w, h, flags = love.window.getMode()
      local desktop_w, desktop_h = love.window.getDesktopDimensions(flags.display)
      local fills = flags.fullscreen or w >= desktop_w and h >= desktop_h or love._os == "Android" or love._os == "iOS" or love._os == "Web"
      side = side or (function()
        if fills or h * 2 <= desktop_h or w * 2 > desktop_w then
          return "below"
        else
          return "right"
        end
      end)()
      local below = side == "below"
      if fills then
        if below then
          h = math.floor(h / 2)
        else
          w = math.floor(w / 2)
        end
      else
        flags.x, flags.y = nil
        if not (love.window.setMode(below and w or w * 2, below and h * 2 or h, flags)) then
          return false, "the window can't be made bigger"
        end
      end
      self.w, self.h = w, h
      if below then
        self.x, self.y = 0, h
      else
        self.x, self.y = w, 0
      end
      self.restore = { }
      local sizes = {
        getWidth = function()
          return self.w
        end,
        getHeight = function()
          return self.h
        end,
        getDimensions = function()
          return self.w, self.h
        end,
        getPixelWidth = function()
          return self.w * g.getDPIScale()
        end,
        getPixelHeight = function()
          return self.h * g.getDPIScale()
        end,
        getPixelDimensions = function()
          return self.w * g.getDPIScale(), self.h * g.getDPIScale()
        end
      }
      for name, fn in pairs(sizes) do
        local original = g[name]
        table.insert(self.restore, function()
          g[name] = original
        end)
        g[name] = fn
      end
      local present = g.present
      table.insert(self.restore, function()
        g.present = present
      end)
      g.present = function(...)
        self:present_split()
        return present(...)
      end
      local inside
      inside = function(x, y)
        x, y = x - self.x, y - self.y
        if x >= 0 and y >= 0 and x < self.w and y < self.h then
          return x, y
        end
      end
      local fingers = { }
      self:hook("touchpressed", function(original, id, x, y, ...)
        local sx, sy = inside(x, y)
        if sx then
          fingers[id] = true
          return self:touch("touchpressed", id, sx, sy, ...)
        else
          return original(id, x, y, ...)
        end
      end)
      self:hook("touchmoved", function(original, id, x, y, ...)
        if fingers[id] then
          return self:touch("touchmoved", id, x - self.x, y - self.y, ...)
        else
          return original(id, x, y, ...)
        end
      end)
      self:hook("touchreleased", function(original, id, x, y, ...)
        if fingers[id] then
          fingers[id] = nil
          return self:touch("touchreleased", id, x - self.x, y - self.y, ...)
        else
          return original(id, x, y, ...)
        end
      end)
      self:hook_mouse(inside)
      return true
    end,
    hook = function(self, event, fn)
      local original = love.handlers[event]
      table.insert(self.restore, function()
        love.handlers[event] = original
      end)
      love.handlers[event] = function(...)
        return fn(original, ...)
      end
    end,
    touch = function(self, event, ...)
      local handler = self[event] or love[event]
      if handler then
        return handler(...)
      end
    end,
    hook_mouse = function(self, on_screen)
      local held = false
      local offset_x, offset_y = 0, 0
      local passed = { }
      self:hook("mousepressed", function(original, x, y, button, is_touch, ...)
        local sx, sy = on_screen(x, y)
        if not (sx) then
          passed[button] = true
          return original(x, y, button, is_touch, ...)
        end
        if is_touch then
          return 
        end
        held = true
        offset_x, offset_y = x - sx, y - sy
        return self:touch("touchpressed", "mouse", sx, sy, 0, 0, 1)
      end)
      self:hook("mousemoved", function(original, x, y, dx, dy, is_touch, ...)
        if held then
          return self:touch("touchmoved", "mouse", x - offset_x, y - offset_y, dx, dy, 1)
        elseif not on_screen(x, y) then
          return original(x, y, dx, dy, is_touch, ...)
        end
      end)
      return self:hook("mousereleased", function(original, x, y, button, is_touch, ...)
        if passed[button] then
          passed[button] = nil
          return original(x, y, button, is_touch, ...)
        elseif held then
          held = false
          return self:touch("touchreleased", "mouse", x - offset_x, y - offset_y, 0, 0, 1)
        end
      end)
    end,
    hook_quit = function(self)
      if self.quit and love.quit == self.quit then
        return 
      end
      local game_quit = love.quit
      self.quit = function(...)
        if game_quit and game_quit(...) then
          return true
        end
        self:close()
        return false
      end
      self.restore_quit = function()
        if love.quit == self.quit then
          love.quit = game_quit
        end
      end
      love.quit = self.quit
    end,
    run_draw = function(self)
      g.push("all")
      g.origin()
      g.clear(g.getBackgroundColor())
      local ok, err = xpcall(self.draw, debug.traceback)
      g.pop()
      return ok, err
    end,
    present = function(self)
      if not (self.draw and self.window) then
        return 
      end
      if self.mode == "window" then
        self:match_size()
      end
      if sdl.SDL_GL_MakeCurrent(self.window, self.context) ~= 0 then
        print("second screen: " .. tostring(sdl_error()))
        self:close()
        return 
      end
      local ok, err = self:run_draw()
      g.flushBatch()
      sdl.SDL_GL_SwapWindow(self.window)
      sdl.SDL_GL_MakeCurrent(self.main, self.context)
      if not (ok) then
        error(err, 0)
      end
      if self.mode == "window" then
        return self:pace()
      end
    end,
    present_split = function(self)
      if not (self.canvas) then
        self.canvas = g.newCanvas(self.w, self.h)
        g.push("all")
        g.setCanvas(self.canvas)
        g.clear(g.getBackgroundColor())
        g.pop()
      end
      local ok, err = true
      g.push("all")
      if self.draw then
        g.setCanvas(self.canvas)
        ok, err = self:run_draw()
      end
      g.setCanvas()
      g.origin()
      g.setScissor()
      g.setShader()
      g.setColor(1, 1, 1, 1)
      g.setBlendMode("replace", "premultiplied")
      g.draw(self.canvas, self.x, self.y)
      g.pop()
      if not (ok) then
        return error(err, 0)
      end
    end,
    pace = function(self)
      local _, flags
      _, _, flags = love.window.getMode()
      if flags.vsync == 0 then
        return 
      end
      local rate = flags.refreshrate
      if not (rate and rate > 0) then
        rate = 60
      end
      local now = love.timer.getTime()
      local next_frame = (self.last_frame or now) + 1 / rate
      if next_frame > now then
        love.timer.sleep(next_frame - now)
      end
      self.last_frame = math.max(next_frame, now)
    end,
    match_size = function(self)
      local w, h = g.getDimensions()
      if w == self.w and h == self.h then
        return 
      end
      self.w, self.h = w, h
      return sdl.SDL_SetWindowSize(self.window, pair(sdl.SDL_GetWindowSize, self.main))
    end,
    close = function(self)
      if not (self.installed) then
        return 
      end
      self.installed = false
      self.mode = nil
      local _list_0 = self.restore
      for _index_0 = 1, #_list_0 do
        local fn = _list_0[_index_0]
        fn()
      end
      if self.restore_quit then
        self:restore_quit()
      end
      self.quit = nil
      if self.canvas then
        self.canvas:release()
        self.canvas = nil
      end
      if self.window then
        sdl.SDL_GL_MakeCurrent(self.main, self.context)
        sdl.SDL_DestroyWindow(self.window)
        self.window = nil
      end
    end
  }
  _base_0.__index = _base_0
  _class_0 = setmetatable({
    __init = function(self, opts)
      if opts == nil then
        opts = { }
      end
      self.opts = opts
    end,
    __base = _base_0,
    __name = "SecondScreen"
  }, {
    __index = _base_0,
    __call = function(cls, ...)
      local _self_0 = setmetatable({}, _base_0)
      cls.__init(_self_0, ...)
      return _self_0
    end
  })
  _base_0.__class = _class_0
  SecondScreen = _class_0
end
return {
  SecondScreen = SecondScreen,
  parse_arrangement = parse_arrangement
}
