-- mechtest
-- MECH8 v1.1 over OSC
-- (needs mechd on the Pi)
--
-- E2 output  E3 level
-- K2 pulse   K3 chase on/off
-- PARAMS > host (127.0.0.1 here)

local sel, levels, chase, step = 1, {0,0,0,0,0,0,0,0}, false, 0
local flash = {0,0,0,0,0,0,0,0}

local function dest() return {params:get("mech_host"), 9000} end

local function send_level(ch)
  osc.send(dest(), "/mech/level", {ch, levels[ch] / 100})
end

local function pulse(ch)
  osc.send(dest(), "/mech/pulse", {ch, params:get("mech_pulse")})
  flash[ch] = 6
end

function init()
  params:add_text("mech_host", "host", "127.0.0.1")
  params:add_number("mech_pulse", "pulse ms", 5, 200, 20)
  params:add_option("mech_div", "chase rate", {"1/4", "1/8", "1/16"}, 2)
  clock.run(function()
    while true do
      clock.sync(({1, 1/2, 1/4})[params:get("mech_div")])
      if chase then step = step % 8 + 1; pulse(step) end
    end
  end)
  clock.run(function()
    while true do
      clock.sleep(1/15)
      for i = 1, 8 do if flash[i] > 0 then flash[i] = flash[i] - 1 end end
      osc.send(dest(), "/mech/ping", {})   -- keeps the Pi's 10 s safety from switching off
      redraw()
    end
  end)
end

function enc(n, d)
  if n == 2 then sel = util.clamp(sel + d, 1, 8)
  elseif n == 3 then levels[sel] = util.clamp(levels[sel] + d, 0, 100); send_level(sel) end
end

function key(n, z)
  if z == 0 then return end
  if n == 2 then pulse(sel)
  elseif n == 3 then chase = not chase end
end

function redraw()
  screen.clear()
  screen.level(15); screen.move(0, 8); screen.text("MECH")
  screen.level(4); screen.move(128, 8); screen.text_right(params:get("mech_host"))
  for i = 1, 8 do
    local x = 4 + (i - 1) * 15
    local h = math.floor(levels[i] / 100 * 30)
    screen.level(i == sel and 15 or 3); screen.rect(x, 20, 11, 32); screen.stroke()
    if h > 0 then screen.level(8); screen.rect(x + 1, 52 - h, 10, h); screen.fill() end
    if flash[i] > 0 then screen.level(15); screen.rect(x + 1, 21, 10, 31); screen.fill() end
    screen.level(i == sel and 15 or 4); screen.move(x + 4, 62); screen.text(i)
  end
  screen.level(chase and 15 or 3); screen.move(128, 62); screen.text_right(chase and "chase" or "")
  screen.update()
end

function cleanup()
  osc.send(dest(), "/mech/off", {})
end
