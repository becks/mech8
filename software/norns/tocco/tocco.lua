-- tocco
-- due looper di colpi,
-- due solenoidi
--
-- K2 colpisce il solenoide 1
-- K3 colpisce il solenoide 2
-- i colpi vengono registrati
-- dal primo in poi
--
-- K2 / K3 tenuto 1 s:
--   in registrazione chiude
--   il loop (il colpo tenuto
--   e' l'"uno" del giro dopo)
--   mentre suona: lo cancella
-- toccando mentre suona:
--   sovraincide
--
-- K1 + K2 / K3:
--   chiude subito (senza
--   attendere), ferma,
--   fa ripartire
--
-- E1 forza
-- E2 / E3 velocita' 1 / 2
-- K1 + E2 / E3 sposta il loop

engine.name = "Gocce"

local MusicUtil = require "musicutil"

local FPS = 30
local RATE = 250              -- giri al secondo del motore dei loop
local MAXSEC = 60             -- un loop non e' piu' lungo di cosi'
local MAXEV = 128             -- ne' ha piu' colpi di cosi'
local MINLEN = 0.15
local MECH = {"127.0.0.1", 9000}
local MECH_CFG = _path.data .. "mech/mech.cfg"
local SAVE = _path.data .. "tocco/loops.txt"
local TIMBRES = {"plink", "legno", "kalimba", "vetro"}

-- un loop: stato "vuoto", "rec", "suona", "fermo"
-- ev: tempi dei colpi in secondi del loop (0 .. len)
local loops = {}
for i = 1, 2 do
  loops[i] = {state = "vuoto", ev = {}, len = 0, start = 0, phase = 0, env = 0, flash = 0}
end
local press = {}              -- il tasto premuto, per loop
local modes = {}
for i = 1, 8 do modes[i] = "lamp" end
local last_hit, sent = {}, {}
for i = 1, 8 do last_hit[i] = -9; sent[i] = -1 end
local alt = false
local overlay = {text = nil, t = 0}
local frame = 0
local last_t = 0

------------------------------------------------------------------ MECH

local function mech(path, args)
  if params:get("mech") == 2 then osc.send(MECH, path, args or {}) end
end

local function read_modes()
  local f = io.open(MECH_CFG)
  if not f then return end
  for line in f:lines() do
    local n, v = line:match("^mode(%d)=(%a+)$")
    if n then modes[tonumber(n)] = v end
  end
  f:close()
end

local function is_solenoid(o)
  return modes[o] == "pulse" or modes[o] == "hold"
end

-- solo sulle uscite pulse / hold, mai piu' fitto della pausa minima
local function strike(o, vel)
  if not is_solenoid(o) then return end
  local now = util.time()
  if now - last_hit[o] < params:get("sol_gap") / 1000 then return end
  last_hit[o] = now
  mech("/mech/note", {o, math.floor(util.clamp(vel, 0, 1) * 126) + 1})
  if modes[o] == "hold" then
    clock.run(function() clock.sleep(0.05); mech("/mech/note", {o, 0}) end)
  end
end

-- le luci: le prime tre uscite lamp al loop 1, le altre tre al loop 2
local function lamps_of(i)
  local list = {}
  for o = 1, 8 do
    if modes[o] == "lamp" then list[#list + 1] = o end
  end
  local half = math.ceil(#list / 2)
  local mine = {}
  for k = 1, #list do
    if (i == 1 and k <= half) or (i == 2 and k > half) then mine[#mine + 1] = list[k] end
  end
  return mine
end

local function update_lights(force)
  local level = {}
  for i = 1, 2 do
    local l = loops[i]
    local mine = lamps_of(i)
    -- il colpo accende tutte le sue luci; mentre suona, una luce
    -- debole cammina sul giro (inizio, meta', fine)
    local walk = 0
    if l.state == "suona" and l.len > 0 and #mine > 0 then
      walk = math.floor(l.phase / l.len * #mine) % #mine + 1
    end
    for k, o in ipairs(mine) do
      local x = l.env * params:get("lights") / 100
      if k == walk then x = math.max(x, 0.12 * params:get("lights") / 100) end
      level[o] = x
    end
  end
  for o = 1, 8 do
    if modes[o] == "lamp" then
      local x = math.floor(util.clamp(level[o] or 0, 0, 1) * 255 + 0.5) / 255
      if force or math.abs(x - sent[o]) > 0.003 then
        mech("/mech/level", {o, x})
        sent[o] = x
      end
    end
  end
end

------------------------------------------------------------------ colpi

local function hit(i)
  local l = loops[i]
  local u = params:get("human") / 100
  local vel = params:get("force") / 100 * (1 - u * 0.4 * math.random())
  strike(params:get("out" .. i), vel)
  l.env, l.flash = math.max(l.env, vel), 1
  if params:get("sound") == 2 then
    local n = params:get("note" .. i)
    engine.hit(MusicUtil.note_num_to_freq(n), 0.1 + 0.7 * vel, i == 1 and -0.4 or 0.4, 1)
  end
end

local function show(text)
  overlay.text, overlay.t = text, 1.2
end

local function clear(i)
  local l = loops[i]
  l.state, l.ev, l.len, l.phase = "vuoto", {}, 0, 0
end

-- chiude il loop in registrazione alla fine "at"; il loop suona da "since"
local function close(i, at, since)
  local l = loops[i]
  local len = at - l.start
  if len < MINLEN or #l.ev == 0 then clear(i); return end
  l.len, l.state = len, "suona"
  -- il colpo a 0 e' gia' suonato nel momento della chiusura: si riparte
  -- da quanto e' passato da allora
  -- (misurato fino all'ultimo giro del motore: il prossimo aggiunge il resto)
  l.phase = (math.max(last_t - since, 0) * params:get("speed" .. i)) % len
  show(i .. " loop " .. string.format("%.2f s, %d colpi", len, #l.ev))
end

local function add_event(i, t)
  local l = loops[i]
  if #l.ev >= MAXEV then show(i .. " pieno"); return nil end
  local e = {t = t}
  l.ev[#l.ev + 1] = e
  return e
end

local function remove_event(i, e)
  local l = loops[i]
  for k = #l.ev, 1, -1 do
    if l.ev[k] == e then table.remove(l.ev, k); return end
  end
end

-- il tasto tenuto abbastanza a lungo
local function long_press(i, p)
  local l = loops[i]
  p.used = true
  if p.ev then remove_event(i, p.ev) end
  if l.state == "rec" then
    close(i, p.t, p.t)
  elseif l.state == "suona" or l.state == "fermo" then
    clear(i)
    show(i .. " cancellato")
  end
end

local function tap(i, now)
  local l = loops[i]
  hit(i)
  if l.state == "vuoto" then
    l.state, l.start, l.ev = "rec", now, {}
    return add_event(i, 0)
  elseif l.state == "rec" then
    return add_event(i, now - l.start)
  elseif l.state == "suona" then
    -- sovraincisione: alla fase dell'ultimo giro del motore, cosi' il
    -- colpo appena suonato non ritorna subito
    return add_event(i, l.phase)
  end
  return nil
end

-- K1 + K2 / K3
local function alt_press(i, now)
  local l = loops[i]
  if l.state == "rec" then
    hit(i)
    close(i, now, now)
  elseif l.state == "suona" then
    l.state = "fermo"
    show(i .. " fermo")
  elseif l.state == "fermo" and l.len > 0 then
    l.state, l.phase = "suona", -1e-4
    show(i .. " riparte")
  end
end

------------------------------------------------------------------ motore

local function run_loops(now)
  local dt = math.min(now - last_t, 0.1)
  last_t = now
  for i = 1, 2 do
    local l = loops[i]
    if l.state == "rec" and now - l.start > MAXSEC then
      if #l.ev < 2 then
        -- un colpo solo e poi niente: non e' un loop
        clear(i)
        show(i .. " annullato")
      else
        close(i, now, now)
        l.phase = -1e-4
      end
    end
    if l.state == "suona" and l.len > 0 then
      local p0 = l.phase
      local p1 = p0 + dt * params:get("speed" .. i)
      local fire = false
      for _, e in ipairs(l.ev) do
        local t = e.t
        if (t > p0 and t <= p1) or (t + l.len > p0 and t + l.len <= p1) then fire = true end
      end
      if fire then hit(i) end
      if p1 >= l.len then p1 = p1 - l.len end
      l.phase = p1
    end
  end
end

------------------------------------------------------------------ salvataggio

local function save()
  util.make_dir(_path.data .. "tocco")
  local f = io.open(SAVE, "w")
  if not f then return end
  for i = 1, 2 do
    local l = loops[i]
    if l.state == "suona" or l.state == "fermo" then
      f:write(string.format("loop %d %.5f\n", i, l.len))
      for _, e in ipairs(l.ev) do f:write(string.format("ev %d %.5f\n", i, e.t)) end
    end
  end
  f:close()
end

local function load()
  local f = io.open(SAVE)
  if not f then return end
  for line in f:lines() do
    local i, len = line:match("^loop (%d) ([%d%.]+)$")
    if i then
      i = tonumber(i)
      loops[i].len, loops[i].state = tonumber(len), "fermo"
    end
    local j, t = line:match("^ev (%d) ([%d%.]+)$")
    if j then
      j = tonumber(j)
      if #loops[j].ev < MAXEV then loops[j].ev[#loops[j].ev + 1] = {t = tonumber(t)} end
    end
  end
  f:close()
  for i = 1, 2 do
    if loops[i].len < MINLEN or #loops[i].ev == 0 then clear(i) end
  end
end

------------------------------------------------------------------ init

function init()
  params:add_separator("TOCCO")
  params:add_group("tocco", 10)
  params:add_number("out1", "loop 1: uscita", 1, 8, 1)
  params:add_number("out2", "loop 2: uscita", 1, 8, 8)
  params:add_control("speed1", "loop 1: velocita'", controlspec.new(0.25, 4, "exp", 0, 1, "x"))
  params:add_control("speed2", "loop 2: velocita'", controlspec.new(0.25, 4, "exp", 0, 1, "x"))
  params:add_number("force", "forza %", 10, 100, 80)
  params:add_number("human", "umano %", 0, 100, 0)
  params:add_control("hold", "tenuto", controlspec.new(0.3, 2, "lin", 0.1, 1, "s"))
  params:add_number("sol_gap", "pausa minima", 40, 500, 80, function(p) return p:get() .. " ms" end)
  params:add_number("lights", "luci %", 0, 100, 80)
  params:add_option("mech", "mech out", {"off", "on"}, 2)

  params:add_group("suono", 6)
  params:add_option("sound", "anche nota", {"no", "si"}, 1)
  params:add_number("note1", "loop 1: nota", 24, 96, 50, function(p) return MusicUtil.note_num_to_name(p:get(), true) end)
  params:add_number("note2", "loop 2: nota", 24, 96, 62, function(p) return MusicUtil.note_num_to_name(p:get(), true) end)
  params:add_option("timbre", "timbro", TIMBRES, 2)
  params:set_action("timbre", function(x) engine.splash(x - 1) end)
  params:add_number("rev_mix", "riverbero", 0, 100, 25)
  params:set_action("rev_mix", function(x) engine.mix(x / 100) end)
  params:add_number("volume", "volume", 0, 100, 100)
  params:set_action("volume", function(x) engine.amp(x / 100) end)

  params:bang()
  read_modes()
  load()
  engine.bed(0)
  engine.rain(0)
  engine.echo(0)
  engine.decay(0.6)

  last_t = util.time()
  clock.run(function()
    while true do
      clock.sleep(1 / RATE)
      run_loops(util.time())
    end
  end)

  clock.run(function()
    while true do
      clock.sleep(1 / FPS)
      frame = frame + 1
      local k = math.exp(-1 / FPS / 0.25)
      for i = 1, 2 do
        local l = loops[i]
        l.env = l.env * k
        if l.env < 0.002 then l.env = 0 end
        l.flash = math.max(0, l.flash - 4 / FPS)
      end
      if overlay.t > 0 then overlay.t = overlay.t - 1 / FPS end
      local force = frame % (FPS * 2) == 0
      if force then read_modes() end
      update_lights(force)
      redraw()
    end
  end)
end

------------------------------------------------------------------ controlli

function enc(n, d)
  if n == 1 then
    params:delta("force", d)
    show("forza " .. params:get("force") .. "%")
  elseif alt then
    -- sposta il loop di 10 ms per scatto rispetto all'altro
    local l = loops[n - 1]
    if l.len > 0 then
      for _, e in ipairs(l.ev) do e.t = (e.t + d * 0.01) % l.len end
      show((n - 1) .. string.format(" sposta %+d ms", d * 10))
    end
  else
    params:delta("speed" .. (n - 1), d)
    show((n - 1) .. string.format(" velocita' x%.2f", params:get("speed" .. (n - 1))))
  end
end

function key(n, z)
  if n == 1 then
    alt = z == 1
    return
  end
  local i = n - 1
  local now = util.time()
  if z == 1 then
    if alt then
      alt_press(i, now)
      press[i] = nil
      return
    end
    local p = {t = now, used = false}
    p.ev = tap(i, now)
    press[i] = p
    clock.run(function()
      clock.sleep(params:get("hold"))
      if press[i] == p and not p.used then long_press(i, p) end
    end)
  else
    press[i] = nil
  end
end

------------------------------------------------------------------ schermo

local function draw_loop(i, cx, cy, r)
  local l = loops[i]
  local p = press[i]
  -- quanto manca alla pressione lunga: un arco che si chiude
  if p and not p.used then
    local f = util.clamp((util.time() - p.t) / params:get("hold"), 0, 1)
    if f > 0.15 then
      screen.level(3)
      screen.move(cx, cy - r - 3)
      screen.arc(cx, cy, r + 3, -math.pi / 2, -math.pi / 2 + f * 2 * math.pi)
      screen.stroke()
    end
  end

  local len = l.len
  if l.state == "rec" then len = math.max(util.time() - l.start, 0.01) end
  screen.level(l.state == "vuoto" and 2 or (l.state == "fermo" and 3 or 5))
  screen.move(cx + r, cy)
  screen.circle(cx, cy, r)
  screen.stroke()

  for _, e in ipairs(l.ev) do
    local a = -math.pi / 2 + e.t / len * 2 * math.pi
    screen.level(l.state == "fermo" and 6 or 12)
    local x, y = cx + math.cos(a) * r, cy + math.sin(a) * r
    screen.move(x + 1.5, y)
    screen.circle(x, y, 1.5)
    screen.fill()
  end

  if l.state == "suona" or l.state == "rec" then
    local f = l.state == "rec" and 1 or l.phase / len
    local a = -math.pi / 2 + f * 2 * math.pi
    screen.level(l.state == "rec" and 15 or 8)
    screen.move(cx, cy)
    screen.line(cx + math.cos(a) * (r - 3), cy + math.sin(a) * (r - 3))
    screen.stroke()
  end

  -- il colpo: un disco al centro
  if l.flash > 0.05 then
    screen.level(math.floor(2 + l.flash * 13))
    screen.move(cx + 2 + l.flash * 4, cy)
    screen.circle(cx, cy, 2 + l.flash * 4)
    screen.fill()
  end

  screen.level(l.state == "rec" and 15 or 4)
  screen.move(cx, 62)
  local txt
  if l.state == "vuoto" then txt = "K" .. (i + 1)
  elseif l.state == "rec" then txt = string.format("rec %.1f", util.time() - l.start)
  elseif l.state == "fermo" then txt = "fermo"
  else txt = string.format("%.2fs x%.2f", l.len, params:get("speed" .. i)) end
  screen.text_center(txt)
  screen.stroke()

  local o = params:get("out" .. i)
  if not is_solenoid(o) then
    screen.level(15)
    screen.move(cx, 6)
    screen.text_center("out " .. o .. " no sol.")
    screen.stroke()
  end
end

function redraw()
  screen.clear()
  screen.aa(1)
  screen.font_face(1)
  screen.font_size(8)
  screen.line_width(1)
  draw_loop(1, 32, 29, 20)
  draw_loop(2, 96, 29, 20)
  if overlay.t > 0 and overlay.text then
    screen.level(0)
    screen.rect(0, 54, 128, 10)
    screen.fill()
    screen.level(15)
    screen.move(64, 62)
    screen.text_center(overlay.text)
  end
  screen.update()
end

function cleanup()
  save()
  osc.send(MECH, "/mech/off", {})
end
