-- euclide
-- otto ritmi euclidei,
-- otto uscite della MECH
--
-- ogni traccia distribuisce
-- K colpi il piu' uguali
-- possibile in L passi; le
-- lunghezze sono diverse,
-- cosi' le tracce si
-- incrociano e si ritrovano
--
-- uscite PULSE / HOLD:
--   solenoidi (il colpo e'
--   il suono)
-- uscite LAMP:
--   luce + nota
--
-- E1 traccia
-- E2 colpi
-- E3 lunghezza
-- K2 play / stop
-- K3 muta la traccia
--
-- K1 tenuto:
-- E2 rotazione
-- E3 nota
-- K3 traccia a caso

engine.name = "Gocce"

local MusicUtil = require "musicutil"

local N = 8
local MAXLEN = 16
local FPS = 30
local MECH = {"127.0.0.1", 9000}
local MECH_CFG = _path.data .. "mech/mech.cfg"
local TIMBRES = {"plink", "legno", "kalimba", "vetro"}
local DIVS = {1/2, 1/3, 1/4, 1/6, 1/8}
local DIV_NAMES = {"1/8", "1/8T", "1/16", "1/16T", "1/32"}

-- partenza: due solenoidi che si rincorrono (16/4 e 12/5),
-- sei luci su lunghezze dispari, che tornano insieme di rado
local DEF = {
  {len = 16, k = 4, rot = 0, note = 1},
  {len = 5,  k = 2, rot = 0, note = 5},
  {len = 7,  k = 3, rot = 0, note = 3},
  {len = 9,  k = 4, rot = 1, note = 6},
  {len = 11, k = 5, rot = 0, note = 8},
  {len = 13, k = 4, rot = 2, note = 10},
  {len = 15, k = 6, rot = 0, note = 12},
  {len = 12, k = 5, rot = 3, note = 1},
}

local modes, pos, env, sent, last_hit, flash = {}, {}, {}, {}, {}, {}
for i = 1, N do
  modes[i] = "lamp"; pos[i] = 0; env[i] = 0; sent[i] = -1; last_hit[i] = -9; flash[i] = 0
end
local notes = {}
local scale_names = {}
local playing = true
local sel = 1
local alt = false
local overlay = {text = nil, t = 0}
local frame = 0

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

local function is_solenoid(t)
  return params:get("mech") == 2 and (modes[t] == "pulse" or modes[t] == "hold")
end

-- un colpo di solenoide, mai piu' fitto della pausa minima
local function strike(t, vel)
  local now = util.time()
  if now - last_hit[t] < params:get("sol_gap") / 1000 then return end
  last_hit[t] = now
  mech("/mech/note", {t, math.floor(util.clamp(vel, 0, 1) * 126) + 1})
  if modes[t] == "hold" then
    clock.run(function() clock.sleep(0.05); mech("/mech/note", {t, 0}) end)
  end
end

local function update_lights(force)
  for t = 1, N do
    if modes[t] == "lamp" then
      local x = math.floor(util.clamp(env[t], 0, 1) * 255 + 0.5) / 255
      if force or math.abs(x - sent[t]) > 0.003 then
        mech("/mech/level", {t, x})
        sent[t] = x
      end
    end
  end
end

------------------------------------------------------------------ ritmo

local function build_scale()
  notes = MusicUtil.generate_scale_of_length(params:get("root"), params:get("scale"), MAXLEN)
end

-- il passo s (1..L) della traccia t e' un colpo?
-- (Bresenham: K colpi spaziati il piu' uguale possibile in L passi)
local function hit_at(t, s)
  local n = params:get("len" .. t)
  local k = math.min(params:get("k" .. t), n)
  if k <= 0 then return false end
  local i = (s - 1 - params:get("rot" .. t)) % n
  return (i * k) % n < k
end

-- il primo colpo del giro (prima della rotazione): l'accento
local function is_downbeat(t, s)
  return (s - 1 - params:get("rot" .. t)) % params:get("len" .. t) == 0
end

local function play(t, vel, kind)
  local n = notes[params:get("note" .. t)] or 60
  local pan = util.clamp((t - 4.5) / 3.5, -1, 1) * params:get("spread") / 100
  engine.hit(MusicUtil.note_num_to_freq(n), 0.1 + 0.8 * vel, pan, kind)
end

local function trigger(t, s)
  local vel = params:get("vel" .. t) / 100
  if is_downbeat(t, s) then vel = math.min(1, vel + params:get("accent") / 100) end
  flash[t] = 1
  if is_solenoid(t) then
    strike(t, vel)
    if params:get("sol_sound") == 2 then play(t, vel, 1) end
  else
    env[t] = math.max(env[t], vel)
    play(t, vel, 0)
  end
end

local function tick()
  for t = 1, N do
    pos[t] = pos[t] % params:get("len" .. t) + 1
    if params:get("mute" .. t) == 1 and hit_at(t, pos[t])
        and math.random(100) <= params:get("prob" .. t) then
      trigger(t, pos[t])
    end
  end
end

local function reset()
  for t = 1, N do pos[t] = 0 end
end

------------------------------------------------------------------ init

function init()
  for i = 1, #MusicUtil.SCALES do scale_names[i] = string.lower(MusicUtil.SCALES[i].name) end

  params:add_separator("EUCLIDE")
  params:add_group("euclide", 8)
  params:add_option("div", "passo", DIV_NAMES, 3)
  params:add_number("accent", "accento %", 0, 100, 30)
  params:add_option("scale", "scala", scale_names, tab.key(scale_names, "minor pentatonic") or 1)
  params:set_action("scale", build_scale)
  params:add_number("root", "nota base", 24, 84, 50, function(p) return MusicUtil.note_num_to_name(p:get(), true) end)
  params:set_action("root", build_scale)
  params:add_option("mech", "mech out", {"off", "on"}, 2)
  params:add_control("decay", "coda luce", controlspec.new(0.03, 2, "exp", 0, 0.25, "s"))
  params:add_number("sol_gap", "solenoidi: pausa min", 40, 1000, 80, function(p) return p:get() .. " ms" end)
  params:add_option("sol_sound", "solenoidi: anche nota", {"no", "si"}, 1)

  params:add_group("suono", 8)
  params:add_option("timbre", "timbro", TIMBRES, 3)
  params:set_action("timbre", function(x) engine.timbre(x - 1) end)
  params:add_control("snd_decay", "coda suono", controlspec.new(0.1, 4, "exp", 0, 0.6, "s"))
  params:set_action("snd_decay", function(x) engine.decay(x) end)
  params:add_number("bright", "brillantezza", 0, 100, 50)
  params:set_action("bright", function(x) engine.bright(x / 100) end)
  params:add_number("rev_mix", "riverbero", 0, 100, 30)
  params:set_action("rev_mix", function(x) engine.mix(x / 100) end)
  params:add_number("rev_room", "coda riverbero", 0, 100, 40)
  params:set_action("rev_room", function(x) engine.room(x / 100) end)
  params:add_number("echo", "eco (3/16)", 0, 100, 15)
  params:set_action("echo", function(x) engine.echo(x / 100) end)
  params:add_number("volume", "volume", 0, 100, 100)
  params:set_action("volume", function(x) engine.amp(x / 100) end)
  params:add_number("spread", "stereo %", 0, 100, 70)

  for t = 1, N do
    local d = DEF[t]
    params:add_group("traccia " .. t, 7)
    params:add_number("len" .. t, t .. " lunghezza", 1, MAXLEN, d.len)
    params:add_number("k" .. t, t .. " colpi", 0, MAXLEN, d.k)
    params:add_number("rot" .. t, t .. " rotazione", 0, MAXLEN - 1, d.rot)
    params:add_number("note" .. t, t .. " nota", 1, MAXLEN, d.note,
      function(p) return MusicUtil.note_num_to_name(notes[p:get()] or 60, true) end)
    params:add_number("vel" .. t, t .. " forza %", 1, 100, 70)
    params:add_number("prob" .. t, t .. " probabilita' %", 0, 100, 100)
    params:add_option("mute" .. t, t .. " muta", {"no", "si"}, 1)
  end

  params:bang()
  build_scale()
  read_modes()
  engine.bed(0)
  engine.rain(0)
  engine.splash(1)    -- la nota dei solenoidi, se chiesta: legno
  engine.damp(0.5)
  engine.echofb(0.35)

  clock.transport.start = function() reset(); playing = true end
  clock.transport.stop = function() playing = false end

  clock.run(function()
    while true do
      clock.sync(DIVS[params:get("div")])
      if playing then tick() end
    end
  end)

  clock.run(function()
    while true do
      clock.sleep(1 / FPS)
      frame = frame + 1
      local k = math.exp(-1 / FPS / params:get("decay"))
      for t = 1, N do
        env[t] = env[t] * k
        if env[t] < 0.002 then env[t] = 0 end
        flash[t] = math.max(0, flash[t] - 4 / FPS)
      end
      if overlay.t > 0 and not alt then overlay.t = overlay.t - 1 / FPS end
      -- ogni 2 s: rilegge le modalita', rimanda i livelli (mechd spegne
      -- se non sente piu' nessuno) e mette l'eco a tempo
      local force = frame % (FPS * 2) == 0
      if force then
        read_modes()
        engine.echotime(clock.get_beat_sec() * 0.75)
      end
      update_lights(force)
      redraw()
    end
  end)
end

------------------------------------------------------------------ controlli

local function show(text)
  overlay.text, overlay.t = text, 1.2
end

local function describe(t)
  return t .. (is_solenoid(t) and " solenoide " or " luce ")
    .. math.min(params:get("k" .. t), params:get("len" .. t)) .. "/" .. params:get("len" .. t)
end

function enc(n, d)
  if n == 1 then
    sel = util.clamp(sel + d, 1, N)
    show(describe(sel))
  elseif alt then
    if n == 2 then
      params:delta("rot" .. sel, d)
      show(sel .. " rotazione " .. params:get("rot" .. sel))
    elseif n == 3 then
      params:delta("note" .. sel, d)
      show(sel .. " nota " .. params:string("note" .. sel))
    end
  elseif n == 2 then
    params:delta("k" .. sel, d)
    show(describe(sel))
  elseif n == 3 then
    params:delta("len" .. sel, d)
    show(describe(sel))
  end
end

function key(n, z)
  if n == 1 then
    alt = z == 1
    return
  end
  if z ~= 1 then return end
  if n == 2 then
    playing = not playing
    if playing then reset() end
    show(playing and "play" or "stop")
  elseif n == 3 and alt then
    local len = math.random(3, MAXLEN)
    params:set("len" .. sel, len)
    params:set("k" .. sel, math.random(1, math.max(1, math.floor(len / 2) + 1)))
    params:set("rot" .. sel, math.random(0, len - 1))
    show(describe(sel))
  elseif n == 3 then
    params:set("mute" .. sel, 3 - params:get("mute" .. sel))
    show(sel .. (params:get("mute" .. sel) == 2 and " muta" or " suona"))
  end
end

------------------------------------------------------------------ schermo

function redraw()
  screen.clear()
  screen.aa(0)
  screen.font_face(1)
  screen.font_size(8)
  for t = 1, N do
    local y = (t - 1) * 8
    local muted = params:get("mute" .. t) == 2
    local len = params:get("len" .. t)
    -- numero della traccia; i solenoidi hanno una barretta accanto
    screen.level(t == sel and 15 or 3)
    screen.move(0, y + 6)
    screen.text(t)
    if is_solenoid(t) then
      screen.rect(6, y + 1, 2, 5)
      screen.fill()
    end
    for s = 1, len do
      local x = 11 + (s - 1) * 7
      local hit = hit_at(t, s)
      local here = playing and s == pos[t]
      if hit then
        local lv = muted and 2 or (t == sel and 6 or 4)
        if here then lv = math.max(lv, math.floor(4 + flash[t] * 11)) end
        screen.level(lv)
        screen.rect(x, y + 1, 5, 5)
        screen.fill()
      else
        screen.level(here and 6 or 1)
        if here then
          screen.rect(x + 0.5, y + 1.5, 4, 4)
          screen.stroke()
        else
          screen.rect(x + 2, y + 3, 1, 1)
          screen.fill()
        end
      end
    end
    -- a destra: la luce (o il colpo) di quell'uscita
    local lit = is_solenoid(t) and flash[t] or env[t]
    if lit > 0.02 then
      screen.level(math.floor(1 + lit * 14))
      screen.rect(124, y + 1, 4, 5)
      screen.fill()
    end
  end

  local text = overlay.t > 0 and overlay.text or (not playing and "stop" or nil)
  if text then
    screen.level(0)
    screen.rect(0, 54, 128, 10)
    screen.fill()
    screen.level(15)
    screen.move(1, 62)
    screen.text(text)
  end
  screen.update()
end

function cleanup()
  osc.send(MECH, "/mech/off", {})
end
