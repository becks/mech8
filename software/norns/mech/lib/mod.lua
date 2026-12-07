-- mech: MIDI -> scheda MECH8 v1.1, sempre attivo, qualunque script giri.
--
-- le note MIDI di tutti i dispositivi che il norns vede (canale `ch`, 0 = tutti;
-- note base..base+7 = OUT1..8) e i CC 1-8 (livello delle uscite LAMP) vanno a
-- mechd (UDP 9000, ~/mechd.py, servizio mechd), che possiede la scheda e le
-- protezioni. CC 120 / 123 e un dispositivo scollegato spengono tutto.
--
-- menu: SYSTEM > MODS > MECH. E2 sceglie, E3 cambia, K3 su un OUT lo prova,
-- K2 esce. Le impostazioni sono in ~/dust/data/mech/mech.cfg (le legge anche mechd).

local mod = require 'core/mods'

local DIR = _path.data .. "mech/"
local CFG = DIR .. "mech.cfg"
local DEST = {"127.0.0.1", 9000}
local MODES = {"pulse", "hold", "lamp"}

local cfg = {ch = 16, base = 36, limit = 8, pulse_min = 5, pulse_max = 50, hold_max = 2000}
for i = 1, 8 do cfg["mode" .. i] = "lamp" end

local ROWS = {"ch", "base", "limit", "pulse_min", "pulse_max", "hold_max"}
for i = 1, 8 do ROWS[#ROWS + 1] = "mode" .. i end

local NAMES = {ch = "canale", base = "nota OUT1", limit = "limite accese",
  pulse_min = "impulso min", pulse_max = "impulso max", hold_max = "hold max"}

local RANGE = {ch = {0, 16, 1}, base = {0, 120, 1}, limit = {1, 8, 1},
  pulse_min = {5, 200, 1}, pulse_max = {5, 200, 1}, hold_max = {100, 5000, 100}}

local state = {sel = 1, top = 1, board = nil, on = 0, seen = nil, notes = 0, msg = nil, ping = nil}

local function send(path, args)
  osc.send(DEST, path, args or {})
end

local function load_cfg()
  local f = io.open(CFG)
  if not f then return end
  for line in f:lines() do
    local k, v = line:match("^(%w+)=(%w+)$")
    if k and cfg[k] ~= nil then
      if type(cfg[k]) == "number" then cfg[k] = tonumber(v) or cfg[k] else cfg[k] = v end
    end
  end
  f:close()
end

local function save_cfg()
  util.make_dir(DIR)
  local f = io.open(CFG, "w")
  if not f then return end
  for _, k in ipairs(ROWS) do f:write(k .. "=" .. tostring(cfg[k]) .. "\n") end
  f:close()
  send("/mech/reload")
end

local function note_name(n)
  local names = {"C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"}
  return names[n % 12 + 1] .. (n // 12 - 2)
end

------------------------------------------------------------------ MIDI

local function midi_in(data)
  local st = data[1]
  if not st or st < 0x80 or st >= 0xF0 then return end
  local kind, ch = st & 0xF0, (st & 0x0F) + 1
  if cfg.ch ~= 0 and ch ~= cfg.ch then return end
  if kind == 0x90 or kind == 0x80 then
    local out = (data[2] or 0) - cfg.base + 1
    if out >= 1 and out <= 8 then
      send("/mech/note", {out, kind == 0x90 and (data[3] or 0) or 0})
      state.notes = state.notes + 1
    end
  elseif kind == 0xB0 then
    local cc, val = data[2] or 0, data[3] or 0
    if cc >= 1 and cc <= 8 then
      send("/mech/cc", {cc, val})
    elseif cc == 120 or cc == 123 then
      send("/mech/off")
    end
  end
end

------------------------------------------------------------------ keepalive

-- mechd spegne tutto se i ping smettono (matron fermo). Script.clear cancella
-- tutti i clock (dopo script_post_cleanup, e anche senza script): il ping
-- riparte subito dopo clock.cleanup
local function start_ping()
  if state.ping then pcall(clock.cancel, state.ping) end
  state.ping = clock.run(function()
    while true do
      send("/mech/ping")
      clock.sleep(1)
    end
  end)
end

------------------------------------------------------------------ hooks

mod.hook.register("system_post_startup", "mech", function()
  load_cfg()

  local orig_event = _norns.midi.event
  _norns.midi.event = function(id, data)
    local ok, err = pcall(midi_in, data)
    if not ok then print("mech: " .. tostring(err)) end
    orig_event(id, data)
  end

  local orig_remove = _norns.midi.remove
  _norns.midi.remove = function(id)
    send("/mech/off")
    orig_remove(id)
  end

  local orig_osc = _norns.osc.event
  _norns.osc.event = function(path, args, from)
    if path == "/mech/status" then
      state.board, state.on, state.seen = args[1] == 1, args[2] or 0, util.time()
      return
    end
    orig_osc(path, args, from)
  end

  local orig_cleanup = clock.cleanup
  clock.cleanup = function()
    orig_cleanup()
    state.ping = nil
    start_ping()
  end

  start_ping()
  print("mech: MIDI ch " .. (cfg.ch == 0 and "tutti" or cfg.ch) .. ", " .. note_name(cfg.base) .. " = OUT1 -> mechd")
end)

-- cambio di script: tutto spento
mod.hook.register("script_post_cleanup", "mech", function() send("/mech/off") end)

------------------------------------------------------------------ menu

local m = {}

local function value_text(k)
  local v = cfg[k]
  if k == "ch" then return v == 0 and "tutti" or tostring(v) end
  if k == "base" then return note_name(v) .. " (" .. v .. ")" end
  if k == "pulse_min" or k == "pulse_max" or k == "hold_max" then return v .. " ms" end
  return tostring(v)
end

local function row_label(k)
  local n = k:match("^mode(%d)$")
  if n then return "OUT" .. n .. "  " .. note_name(cfg.base + n - 1) end
  return NAMES[k]
end

m.key = function(n, z)
  if z ~= 1 then return end
  if n == 2 then
    mod.menu.exit()
  elseif n == 3 then
    local out = tonumber(ROWS[state.sel]:match("^mode(%d)$") or "")
    if out then
      send("/mech/note", {out, 100})
      clock.run(function() clock.sleep(0.3); send("/mech/note", {out, 0}) end)
      state.msg = "prova OUT" .. out
    end
    m.redraw()
  end
end

m.enc = function(n, d)
  if n == 2 then
    state.sel = util.clamp(state.sel + (d > 0 and 1 or -1), 1, #ROWS)
    if state.sel < state.top then state.top = state.sel end
    if state.sel > state.top + 4 then state.top = state.sel - 4 end
  elseif n == 3 then
    local k = ROWS[state.sel]
    if RANGE[k] then
      local lo, hi, step = table.unpack(RANGE[k])
      cfg[k] = util.clamp(cfg[k] + d * step, lo, hi)
      if k == "pulse_min" and cfg.pulse_max < cfg.pulse_min then cfg.pulse_max = cfg.pulse_min end
      if k == "pulse_max" and cfg.pulse_min > cfg.pulse_max then cfg.pulse_min = cfg.pulse_max end
      state.msg = nil
    else
      local i = tab.key(MODES, cfg[k]) or 3
      cfg[k] = MODES[util.clamp(i + (d > 0 and 1 or -1), 1, #MODES)]
      -- solenoidi e valve assorbono molto: il limite scende a 2 la prima volta
      if cfg[k] ~= "lamp" and cfg.limit > 2 then
        cfg.limit = 2
        state.msg = "limite -> 2 (solenoidi)"
      else
        state.msg = nil
      end
    end
    save_cfg()
  end
  m.redraw()
end

m.redraw = function()
  screen.clear()
  screen.level(15)
  screen.move(0, 8)
  screen.text("MECH")
  local alive = state.seen and (util.time() - state.seen) < 3
  screen.move(128, 8)
  if not alive then
    screen.level(15); screen.text_right("mechd spento")
  elseif not state.board then
    screen.level(15); screen.text_right("scheda assente")
  else
    screen.level(4); screen.text_right("ok, accese " .. state.on)
  end
  for i = 0, 4 do
    local r = state.top + i
    local k = ROWS[r]
    if k then
      local y = 20 + i * 9
      screen.level(r == state.sel and 15 or 4)
      screen.move(0, y)
      screen.text(row_label(k))
      screen.move(128, y)
      screen.text_right(k:match("^mode") and cfg[k] or value_text(k))
    end
  end
  screen.level(4)
  screen.move(0, 63)
  screen.text(state.msg or ("note " .. state.notes .. "  K3 prova"))
  screen.update()
end

m.init = function()
  state.msg = nil
  state.redraw = clock.run(function()
    while true do clock.sleep(0.5); m.redraw() end
  end)
end

m.deinit = function()
  if state.redraw then pcall(clock.cancel, state.redraw); state.redraw = nil end
end

mod.menu.register(mod.this_name, m)

return {state = state, cfg = cfg}
