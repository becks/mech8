-- pioggia
-- otto colonne di pioggia,
-- otto luci della MECH
--
-- una goccia che tocca terra
-- suona la nota della sua
-- colonna e accende la sua
-- luce; gli spruzzi suonano
-- piano; le pozzanghere
-- tengono la luce accesa
-- finche' non evaporano
--
-- E1 coda della luce
-- E2 vento
-- E3 pioggia
-- K2 pausa
-- K3 tuono
--
-- K1 tenuto:
-- E2 scala
-- E3 nota base
--
-- uscite LAMP: luce che sfuma
-- uscite PULSE / HOLD: solenoidi
-- (SYSTEM > MODS > MECH)
--
-- solenoidi (PARAMS > solenoidi):
-- grondaia: la colonna riempie
-- una grondaia, che trabocca
-- in un colpo; ogni goccia: un
-- colpo per goccia grossa

engine.name = "Gocce"

local MusicUtil = require "musicutil"

local W, H, COLS = 128, 64, 8
local CW = W / COLS
local GROUND = 62
local FPS = 30
local MAX_DROPS = 160
local MECH = {"127.0.0.1", 9000}
local MECH_CFG = _path.data .. "mech/mech.cfg"

local drops = {}
local ripples = {}
local puddle = {0, 0, 0, 0, 0, 0, 0, 0}
local env = {0, 0, 0, 0, 0, 0, 0, 0}
local sent = {-1, -1, -1, -1, -1, -1, -1, -1}
local modes = {"lamp", "lamp", "lamp", "lamp", "lamp", "lamp", "lamp", "lamp"}
local notes = {}
local scale_names = {}

local raining = true
local gust = 0          -- raffica attuale, si aggiunge al vento
local spawn_acc = 0     -- gocce da far nascere (frazioni accumulate)
local note_tokens = 0   -- quante note si possono ancora suonare (limite al secondo)
local flash = 0         -- lampo del tuono sullo schermo
local storm = 0         -- secondi di acquazzone dopo il tuono
local overlay = {text = nil, t = 0}
local frame = 0
local alt = false       -- K1 tenuto
local bed_rain = -1     -- la densita' mandata al fondo
local now = 0           -- secondi dall'avvio (il passo della fisica)
local gutter = {0, 0, 0, 0, 0, 0, 0, 0}  -- grondaie dei solenoidi, 0..1
local last_hit = {-9, -9, -9, -9, -9, -9, -9, -9}
local struck = {0, 0, 0, 0, 0, 0, 0, 0}  -- lampo sullo schermo di un colpo

------------------------------------------------------------------ MECH

local function mech(path, args)
  if params:get("mech") == 2 then osc.send(MECH, path, args or {}) end
end

-- le modalita' delle uscite le decide il menu della mod: solo le LAMP
-- ricevono livelli continui, le altre (solenoidi) solo colpi
local function read_modes()
  local f = io.open(MECH_CFG)
  if not f then return end
  for line in f:lines() do
    local n, v = line:match("^mode(%d)=(%a+)$")
    if n then modes[tonumber(n)] = v end
  end
  f:close()
end

local function lights_off()
  osc.send(MECH, "/mech/off", {})
  for c = 1, COLS do sent[c] = -1 end
end

local function is_solenoid(c)
  return modes[c] == "pulse" or modes[c] == "hold"
end

-- un colpo, mai piu' fitto di "pausa minima" (calore, e una mitraglia non suona)
local function strike(c, vel)
  if not is_solenoid(c) or params:get("sol_mode") == 3 then return false end
  if now - last_hit[c] < params:get("sol_gap") / 1000 then return false end
  last_hit[c] = now
  struck[c] = 1
  vel = util.clamp(vel * params:get("sol_force") / 100, 0, 1)
  mech("/mech/note", {c, math.floor(vel * 126) + 1})
  if modes[c] == "hold" then
    clock.run(function() clock.sleep(0.05); mech("/mech/note", {c, 0}) end)
  end
  return true
end

-- una goccia grossa nella colonna di un solenoide
local function solenoid_drop(c, vel)
  local m = params:get("sol_mode")
  if m == 1 then
    -- grondaia: si riempie, e quando e' piena trabocca in un colpo forte
    gutter[c] = gutter[c] + vel / params:get("sol_fill")
    if gutter[c] >= 1 and strike(c, 0.7 + 0.3 * math.random()) then gutter[c] = 0 end
  elseif m == 2 then
    if math.random(100) <= params:get("sol_prob") then strike(c, vel) end
  end
end

local function update_lights(force)
  for c = 1, COLS do
    if modes[c] == "lamp" then
      local x = math.max(env[c], puddle[c] * params:get("glow") / 100)
      x = math.floor(util.clamp(x, 0, 1) * 255 + 0.5) / 255
      if force or math.abs(x - sent[c]) > 0.003 then
        mech("/mech/level", {c, x})
        sent[c] = x
      end
    end
  end
end

------------------------------------------------------------------ suono

local function build_scale()
  notes = MusicUtil.generate_scale_of_length(params:get("root"), params:get("scale"), COLS)
end

-- kind 0: una goccia (il timbro), 1: uno spruzzo (il timbro degli spruzzi)
local function play(c, vel, kind, low)
  if note_tokens < 1 then return false end
  note_tokens = note_tokens - 1
  local n = notes[c] or 60
  if low then
    n = notes[1] - 24
  elseif kind == 1 then
    n = n + 12          -- le gocce piccole suonano piu' acute
  elseif math.random(100) <= params:get("octaves") then
    n = n + (math.random() < 0.5 and -12 or 12)
  end
  local pan = (c - 4.5) / 4.5 * params:get("spread") / 100
  engine.hit(MusicUtil.note_num_to_freq(n), 0.15 + 0.75 * vel, pan, kind)
  return true
end

------------------------------------------------------------------ fisica

local function column(x)
  return util.clamp(math.floor(x / CW) + 1, 1, COLS)
end

local function ground_at(c)
  return GROUND - puddle[c] * 7
end

local function spawn(big)
  if #drops >= MAX_DROPS then return end
  table.insert(drops, {
    x = math.random() * W,
    y = -math.random() * 10,
    vx = 0,
    vy = 25 + math.random() * 25,
    size = big and (0.6 + math.random() * 0.4) or 1,
  })
end

local function splash(x, y, size)
  local n = math.random(1, 3)
  for _ = 1, n do
    if #drops < MAX_DROPS then
      table.insert(drops, {
        x = x, y = y - 1,
        vx = (math.random() - 0.5) * 60,
        vy = -(30 + math.random() * 50) * size,
        size = 0.15 + math.random() * 0.2,
      })
    end
  end
end

local function land(d, c)
  local vel = d.size * (0.75 + math.random() * 0.25)
  if d.size > 0.5 then
    env[c] = math.max(env[c], vel)
    puddle[c] = math.min(1, puddle[c] + 0.04 * d.size * params:get("puddles") / 50)
    if params:get("splash") > math.random() * 100 then splash(d.x, ground_at(c), d.size) end
    table.insert(ripples, {x = d.x, y = ground_at(c), age = 0, big = true})
    if is_solenoid(c) then solenoid_drop(c, vel) end
    play(c, vel, 0)
  else
    env[c] = math.max(env[c], vel * 0.6)
    table.insert(ripples, {x = d.x, y = ground_at(c), age = 0, big = false})
    play(c, vel, 1)
  end
end

local function step(dt)
  now = now + dt
  -- vento con raffiche: la raffica vaga lentamente intorno a zero
  local gusts = params:get("gusts") / 100
  gust = gust + (math.random() - 0.5) * gusts * 4 * dt - gust * 0.3 * dt
  gust = util.clamp(gust, -gusts, gusts)
  local wind = (params:get("wind") / 100 + gust) * 70

  -- nuove gocce
  local rate = raining and params:get("rain") or 0
  if storm > 0 then rate = rate + 20; storm = storm - dt end
  if math.abs(rate - bed_rain) > 0.25 then
    bed_rain = rate
    engine.rain(rate)
  end
  if raining then
    spawn_acc = spawn_acc + rate * dt
    while spawn_acc >= 1 do spawn_acc = spawn_acc - 1; spawn(true) end
  end

  -- limite di note al secondo
  note_tokens = math.min(params:get("max_notes") / 4, note_tokens + params:get("max_notes") * dt)

  local g = params:get("gravity") * 2
  local i = 1
  while i <= #drops do
    local d = drops[i]
    d.vy = d.vy + g * dt
    d.vx = d.vx + (wind - d.vx) * 1.5 * dt
    d.x = (d.x + d.vx * dt) % W
    d.y = d.y + d.vy * dt
    local c = column(d.x)
    if d.vy > 0 and d.y >= ground_at(c) then
      land(d, c)
      table.remove(drops, i)
    else
      i = i + 1
    end
  end

  -- luci: la coda e l'evaporazione
  local k = math.exp(-dt / params:get("decay"))
  local evap = params:get("evaporate") / 1000 * dt
  for c = 1, COLS do
    env[c] = env[c] * k
    if env[c] < 0.002 then env[c] = 0 end
    puddle[c] = math.max(0, puddle[c] - evap)
    struck[c] = math.max(0, struck[c] - dt * 4)
  end

  i = 1
  while i <= #ripples do
    local r = ripples[i]
    r.age = r.age + dt
    if r.age > (r.big and 0.7 or 0.35) then table.remove(ripples, i) else i = i + 1 end
  end
  if flash > 0 then flash = flash - 1 end
  if overlay.t > 0 and not alt then overlay.t = overlay.t - dt end
end

local function thunder()
  flash = 3
  storm = 4
  for c = 1, COLS do
    env[c] = 1
    strike(c, 1)
    gutter[c] = 0
  end
  engine.thunder(params:get("thunder") / 100)
  note_tokens = note_tokens + 1
  play(1, 1, 0, true)
end

------------------------------------------------------------------ init

function init()
  for i = 1, #MusicUtil.SCALES do table.insert(scale_names, string.lower(MusicUtil.SCALES[i].name)) end

  params:add_separator("PIOGGIA")
  params:add_group("pioggia", 8)
  params:add_number("rain", "pioggia (gocce/s)", 0, 30, 4)
  params:add_number("wind", "vento", -100, 100, 0)
  params:add_number("gusts", "raffiche", 0, 100, 30)
  params:add_number("gravity", "gravita'", 10, 200, 60)
  params:add_number("splash", "spruzzi %", 0, 100, 60)
  params:add_number("puddles", "pozzanghere", 0, 100, 50)
  params:add_number("evaporate", "evaporazione", 1, 200, 15)
  params:add_number("max_notes", "note al secondo max", 1, 40, 14)

  params:add_group("luci", 3)
  params:add_option("mech", "mech out", {"off", "on"}, 2)
  params:set_action("mech", function(v) if v == 1 then lights_off() else update_lights(true) end end)
  params:add_control("decay", "coda luce", controlspec.new(0.05, 4, "exp", 0, 0.6, "s"))
  params:add_number("glow", "luce pozzanghere %", 0, 100, 25)

  local TIMBRES = {"plink (goccia)", "legno", "kalimba", "vetro"}
  params:add_group("solenoidi", 5)
  params:add_option("sol_mode", "colpi", {"grondaia", "ogni goccia", "spenti"}, 1)
  params:add_number("sol_fill", "gocce per colpo", 1, 32, 3)
  params:add_number("sol_prob", "probabilita' %", 0, 100, 50)
  params:add_number("sol_gap", "pausa minima", 60, 2000, 180, function(p) return p:get() .. " ms" end)
  params:add_number("sol_force", "forza %", 10, 100, 100)

  params:add_group("suono", 17)
  params:add_option("scale", "scala", scale_names, tab.key(scale_names, "major pentatonic") or 1)
  params:set_action("scale", build_scale)
  params:add_number("root", "nota base", 24, 84, 57, function(p) return MusicUtil.note_num_to_name(p:get(), true) end)
  params:set_action("root", build_scale)
  params:add_number("octaves", "salti d'ottava %", 0, 100, 15)
  params:add_option("timbre", "timbro gocce", TIMBRES, 1)
  params:set_action("timbre", function(v) engine.timbre(v - 1) end)
  params:add_option("splash_timbre", "timbro spruzzi", TIMBRES, 1)
  params:set_action("splash_timbre", function(v) engine.splash(v - 1) end)
  params:add_control("snd_decay", "coda suono", controlspec.new(0.1, 4, "exp", 0, 0.8, "s"))
  params:set_action("snd_decay", function(x) engine.decay(x) end)
  params:add_number("bright", "brillantezza", 0, 100, 50)
  params:set_action("bright", function(x) engine.bright(x / 100) end)
  params:add_number("bed", "fondo di pioggia", 0, 100, 50)
  params:set_action("bed", function(x) engine.bed(x / 100) end)
  params:add_number("rev_mix", "riverbero", 0, 100, 35)
  params:set_action("rev_mix", function(x) engine.mix(x / 100) end)
  params:add_number("rev_room", "coda riverbero", 0, 100, 50)
  params:set_action("rev_room", function(x) engine.room(x / 100) end)
  params:add_number("rev_damp", "smorzamento", 0, 100, 50)
  params:set_action("rev_damp", function(x) engine.damp(x / 100) end)
  params:add_number("echo", "eco", 0, 100, 20)
  params:set_action("echo", function(x) engine.echo(x / 100) end)
  params:add_number("echo_time", "tempo eco", 50, 1500, 375, function(p) return p:get() .. " ms" end)
  params:set_action("echo_time", function(x) engine.echotime(x / 1000) end)
  params:add_number("echo_fb", "ripetizioni eco", 0, 90, 45)
  params:set_action("echo_fb", function(x) engine.echofb(x / 100) end)
  params:add_number("thunder", "tuono", 0, 100, 60)
  params:add_number("volume", "volume", 0, 100, 100)
  params:set_action("volume", function(x) engine.amp(x / 100) end)
  params:add_number("spread", "stereo %", 0, 100, 70)

  params:bang()
  build_scale()
  read_modes()

  clock.run(function()
    while true do
      clock.sleep(1 / FPS)
      step(1 / FPS)
      frame = frame + 1
      -- ogni 2 s: rilegge le modalita' e rimanda tutti i livelli
      -- (mechd spegne tutto se per un po' non sente la mod)
      local force = frame % (FPS * 2) == 0
      if force then read_modes() end
      update_lights(force)
      redraw()
    end
  end)
end

------------------------------------------------------------------ controlli

local function show(text)
  overlay.text, overlay.t = text, 1.2
end

function enc(n, d)
  if alt then
    if n == 2 then
      params:delta("scale", d)
      show(params:string("scale"))
    elseif n == 3 then
      params:delta("root", d)
      show("nota " .. params:string("root"))
    end
    return
  end
  if n == 1 then
    params:delta("decay", d)
    show("coda " .. params:string("decay"))
  elseif n == 2 then
    params:delta("wind", d * 2)
    show("vento " .. params:get("wind"))
  elseif n == 3 then
    params:delta("rain", d)
    show("pioggia " .. params:get("rain"))
  end
end

function key(n, z)
  if n == 1 then
    alt = z == 1
    if alt then show(params:string("scale") .. " " .. params:string("root")) end
    return
  end
  if z ~= 1 then return end
  if n == 2 then
    raining = not raining
    show(raining and "piove" or "smette")
  elseif n == 3 then
    thunder()
  end
end

------------------------------------------------------------------ schermo

function redraw()
  screen.clear()
  screen.aa(0)
  screen.line_width(1)

  if flash > 0 then
    screen.level(flash * 4)
    screen.rect(0, 0, W, H)
    screen.fill()
  end

  -- pozzanghere e luce di ogni colonna
  for c = 1, COLS do
    local x0 = (c - 1) * CW
    local top = ground_at(c)
    if puddle[c] > 0.01 then
      screen.level(math.floor(1 + puddle[c] * 3))
      screen.rect(x0 + 1, top, CW - 2, GROUND - top + 1)
      screen.fill()
    end
    if is_solenoid(c) then
      -- la grondaia in alto: si riempie, e lampeggia al colpo
      screen.level(2)
      screen.rect(x0 + 2, 0, CW - 4, 3)
      screen.stroke()
      local fill = params:get("sol_mode") == 1 and gutter[c] or 0
      if fill > 0.02 or struck[c] > 0 then
        screen.level(struck[c] > 0 and math.floor(4 + struck[c] * 11) or 6)
        local w = struck[c] > 0 and (CW - 4) or math.max(1, (CW - 4) * fill)
        screen.rect(x0 + 2, 0, w, 3)
        screen.fill()
      end
      screen.level(math.floor(1 + struck[c] * 14))
      screen.move(x0 + 1, H - 0.5)
      screen.line_rel(CW - 2, 0)
      screen.stroke()
    else
      local lit = math.max(env[c], puddle[c] * params:get("glow") / 100)
      screen.level(math.floor(1 + lit * 14))
      screen.move(x0 + 1, H - 0.5)
      screen.line_rel(CW - 2, 0)
      screen.stroke()
    end
  end

  -- cerchi nell'acqua
  for _, r in ipairs(ripples) do
    local life = r.big and 0.7 or 0.35
    local w = (r.big and 9 or 4) * r.age / life
    screen.level(math.max(1, math.floor((1 - r.age / life) * (r.big and 12 or 6))))
    screen.move(r.x - w, r.y + 0.5)
    screen.line(r.x - w + 2, r.y + 0.5)
    screen.move(r.x + w - 2, r.y + 0.5)
    screen.line(r.x + w, r.y + 0.5)
    screen.stroke()
  end

  -- gocce: le grosse come una scia, gli spruzzi come un punto
  for _, d in ipairs(drops) do
    if d.size > 0.5 then
      screen.level(math.floor(6 + d.size * 9))
      screen.move(d.x, d.y)
      screen.line(d.x - d.vx * 0.04, d.y - math.max(2, d.vy * 0.04))
      screen.stroke()
    else
      screen.level(5)
      screen.pixel(d.x, d.y)
      screen.fill()
    end
  end

  if overlay.t > 0 and overlay.text then
    screen.level(15)
    screen.move(2, 8)
    screen.text(overlay.text)
  elseif not raining then
    screen.level(3)
    screen.move(2, 8)
    screen.text("pausa")
  end

  screen.update()
end

function cleanup()
  lights_off()
end
