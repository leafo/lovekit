# Lovekit

![test](https://github.com/leafo/lovekit/workflows/test/badge.svg)

Lovekit is a collection of tools written in [MoonScript](http://moonscript.org)
that I use to build games. I've made (or started) the following games:

* https://github.com/leafo/ludum-dare-22
* https://github.com/leafo/ludum-dare-23
* https://github.com/leafo/ludum-dare-24
* https://github.com/leafo/ludum-dare-25
* https://github.com/leafo/ludum-dare-26
* https://github.com/leafo/ludum-dare-27
* https://github.com/leafo/ludum-dare-28
* https://github.com/leafo/game-1
* https://github.com/leafo/game-2


It does a couple interesting things. It has tools for rendering tile maps,
doing box/box collision detection, uniform spatial grid hashing, lists for
managing entities while reusing objects, particle emitters, a DSL for neatly
writing time based sequences, a system for hotswapping images and classes while
game is running for live previewing, screen recording for making GIFs, image
spriting, game state management, viewports, and a handful of utility functions
for doing assorted but useful things.

In the end I hope Lovekit will provide everything you need to quickly make all
kinds of 2D games while still being organized. There currently is no
documentation, and I don't plan on writing any until I solidify the APIs and
extract more code from some of my previous games. 

## Dual screen

The `lovekit.ds` module has tools to allow you to make Dual Screen games,
suitable for dual screen handheld consoles like the Anbernic RG DS. You
instantiate a `SecondScreen` object and add callbacks on it like you would with
the `love` object.

```moonscript
import SecondScreen from require "lovekit.ds"

second = SecondScreen!

love.load = ->
  ok, reason = second\install!

love.draw = ->
  love.graphics.print "first screen", 10, 10

second.draw = ->
  love.graphics.print "second screen", 10, 10

second.touchpressed = (id, x, y) ->
second.touchmoved = (id, x, y) ->
second.touchreleased = (id, x, y) ->
```

* `second.draw` draws the second screen's frame, once for each of LÖVE's
* the touch callbacks take LÖVE's arguments, with the position on the second
  screen. One left unset passes the touch to the matching `love` callback,
  such as `love.touchpressed`
* `second\install!` returns `true`, or `false` and the reason when there is
  one screen. `second.installed` and `second.mode` say what happened
* `second.w` and `second.h` are the second screen's size once installed
* `second\close!` closes it. Quitting does this, call it yourself before
  `love.window.setMode`

You can use the result of the install method to determine if the screens were
able to be successfully configured, allowing you to create hybrid games that
can work both in single-screen and dual-screen mode.

### Screen Arrangements

By default, a second screen arrangement is automatically detected on a
dual-screen device, and any other device gets one screen, but you can override
it for testing when developing your game on regular PC by setting the
`LOVEKIT_SCREENS` environment variable:

| `LOVEKIT_SCREENS` | |
|---|---|
| `split` | Simulate two screens in a single window. Defaults to second below the first, or beside it on a short display. `split:below` and `split:right` pick one |
| `window` | the second screen is opened as a second window on the desktop |
| `display:2` | second screen is fullscreen on the specified display number, eg. a handheld's other panel |
| `one` | Forces single screen mode, second screen is not created and install always returns `false` |

Additionally, you can pass a `default` value to the second screen constructor
to change how the screens are rendered when the game is launched on a computer
that does not have a detected dual-screen setup. Any value from
`LOVEKIT_SCREENS` defined above can be used. The value of `LOVEKIT_SCREENS`
takes precedence over the default value.

In this example, `install` will succeed on a regular computer and will
render both screens stacked in the same window on your desktop:

```moonscript
import SecondScreen from require "lovekit.ds"

second = SecondScreen default: "split"

love.load = ->
  ok, reason = second\install!
```

### Touch emulation

Typically, dual-screen devices use a touchscreen for their bottom display. In
order to make testing easier, when using the `split` and `window` arrangements,
mouse events are automatically mapped to touch events with the correct
coordinates.

| mouse, over the second screen | callback |
|---|---|
| button pressed | `second.touchpressed "mouse", x, y, 0, 0, 1` |
| moved with the button held | `second.touchmoved "mouse", x, y, dx, dy, 1` |
| button released | `second.touchreleased "mouse", x, y, 0, 0, 1` |

* `x` and `y` are the position on the second screen
* the touch id is the string `"mouse"`
* a drag that started on the second screen stays a touch until the button is
  released, wherever the mouse goes
* mouse events on the second screen that turn into emulated touch events are
  consumed and not passed to the standard handlers: `love.mousepressed`,
  `love.mousemoved` and `love.mousereleased`
* a touch callback left unset on `second` falls through to the matching `love`
  callback, the same as a real touch

In `split` a real touch on the second screen's part of the window goes to the
same callbacks. In `display` the mouse is left alone and every touch belongs
to the second screen.
