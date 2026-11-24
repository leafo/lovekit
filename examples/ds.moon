require "lovekit.all"

import SecondScreen from require "lovekit.ds"

{graphics: g} = love

->
  second = SecondScreen default: "split"

  touches = {}
  time = 0

  love.update = (dt) ->
    time += dt

  love.draw = ->
    g.print "first screen, #{love.timer.getFPS!} fps", 10, 10
    g.rectangle "fill", (time * 200) % g.getWidth!, 100, 40, 40

  second.draw = ->
    g.print "second screen, touch it", 10, 10
    g.rectangle "fill", (time * 200) % g.getWidth!, 100, 40, 40
    for _, {x, y} in pairs touches
      g.circle "line", x, y, 30

  second.touchpressed = (id, x, y) ->
    touches[id] = {x, y}

  second.touchmoved = (id, x, y) ->
    touches[id] = {x, y}

  second.touchreleased = (id) ->
    touches[id] = nil

  ok, reason = second\install!
  print "no second screen: #{reason}" unless ok
