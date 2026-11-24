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
local SecondScreen
do
  local _class_0
  local _base_0 = {
    installed = false,
    asked_screens = function(self)
      local count = os.getenv("LOVEKIT_SCREENS")
      if not (count and count ~= "") then
        return 
      end
      if not (count == "1" or count == "2") then
        error("bad LOVEKIT_SCREENS, expected 1 or 2: " .. tostring(count))
      end
      return tonumber(count)
    end,
    install = function(self)
      if self.installed then
        return true
      end
      local asked = self:asked_screens()
      if asked == 1 then
        return false, "one screen asked for"
      end
      local desktop = self.opts.desktop or asked == 2
      if not (has_ffi) then
        return false, "luajit's ffi is missing"
      end
      if not (love.getVersion() == 11) then
        return false, "love 11 is needed"
      end
      local ok, err = pcall(load_sdl)
      if not (ok) then
        return false, "SDL2 can't be reached: " .. tostring(err)
      end
      local main = sdl.SDL_GL_GetCurrentWindow()
      local context = sdl.SDL_GL_GetCurrentContext()
      if main == nil or context == nil then
        return false, "love's window isn't open"
      end
      local w, h = pair(sdl.SDL_GetWindowSize, main)
      local title = self.opts.title or "second screen"
      local handheld = ffi.string(sdl.SDL_GetCurrentVideoDriver()) == "KMSDRM"
      local window
      if handheld then
        local count = sdl.SDL_GetNumVideoDisplays()
        if count < 2 then
          return false, "one screen"
        end
        local ours = sdl.SDL_GetWindowDisplayIndex(main)
        local display
        if self.opts.display then
          display = self.opts.display - 1
        elseif ours == 0 then
          display = 1
        else
          display = 0
        end
        if display == ours then
          return false, "love's window is on that screen"
        end
        local bounds = ffi.new("SDL_Rect")
        if sdl.SDL_GetDisplayBounds(display, bounds) ~= 0 then
          return false, sdl_error()
        end
        if not (bounds.w == w and bounds.h == h) then
          return false, "the screens aren't the same size"
        end
        window = sdl.SDL_CreateWindow(title, bounds.x, bounds.y, bounds.w, bounds.h, SDL_WINDOW_OPENGL + SDL_WINDOW_FULLSCREEN_DESKTOP)
      elseif desktop and love._os ~= "Android" and love._os ~= "iOS" then
        local x, y, x2, y2 = desktop_layout(main, w, h)
        sdl.SDL_SetWindowPosition(main, x, y)
        local highdpi = bit.band(sdl.SDL_GetWindowFlags(main), SDL_WINDOW_ALLOW_HIGHDPI)
        window = sdl.SDL_CreateWindow(title, x2, y2, w, h, SDL_WINDOW_OPENGL + highdpi)
      else
        return false, "one screen"
      end
      if window == nil then
        return false, sdl_error()
      end
      self.main, self.window, self.context, self.handheld = main, window, context, handheld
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
      if handheld then
        self:hook_touches()
      else
        self:hook_mouse()
      end
      self.installed = true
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
    hook_touches = function(self)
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
    end,
    hook_mouse = function(self)
      local held = false
      self:hook("mousepressed", function(original, x, y, ...)
        held = sdl.SDL_GetMouseFocus() == self.window
        if held then
          return self:touch("touchpressed", "mouse", x, y, 0, 0, 1)
        else
          return original(x, y, ...)
        end
      end)
      self:hook("mousemoved", function(original, x, y, dx, dy, ...)
        if held then
          return self:touch("touchmoved", "mouse", x, y, dx, dy, 1)
        elseif sdl.SDL_GetMouseFocus() ~= self.window then
          return original(x, y, dx, dy, ...)
        end
      end)
      return self:hook("mousereleased", function(original, x, y, ...)
        if held then
          held = false
          return self:touch("touchreleased", "mouse", x, y, 0, 0, 1)
        else
          return original(x, y, ...)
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
    present = function(self)
      local fn = self.draw
      if not (fn and self.window) then
        return 
      end
      if not (self.handheld) then
        self:match_size()
      end
      if sdl.SDL_GL_MakeCurrent(self.window, self.context) ~= 0 then
        print("second screen: " .. tostring(sdl_error()))
        self:close()
        return 
      end
      g.push("all")
      g.origin()
      g.clear(g.getBackgroundColor())
      local ok, err = xpcall(fn, debug.traceback)
      g.pop()
      g.flushBatch()
      sdl.SDL_GL_SwapWindow(self.window)
      sdl.SDL_GL_MakeCurrent(self.main, self.context)
      if not (ok) then
        error(err, 0)
      end
      if not (self.handheld) then
        return self:pace()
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
      local _list_0 = self.restore
      for _index_0 = 1, #_list_0 do
        local fn = _list_0[_index_0]
        fn()
      end
      if self.restore_quit then
        self:restore_quit()
      end
      self.quit = nil
      sdl.SDL_GL_MakeCurrent(self.main, self.context)
      sdl.SDL_DestroyWindow(self.window)
      self.window = nil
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
  SecondScreen = SecondScreen
}
