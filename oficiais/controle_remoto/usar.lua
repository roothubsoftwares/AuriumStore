-- O controle em uso: as teclas de cada aparelho, a lista de botões e o ar-condicionado.
local A = ...
local cortar, escrever, seta, titulo, tecla, rolagem = A.cortar, A.escrever, A.seta, A.titulo, A.tecla, A.rolagem
local topo, gravar, ir_para, andar, C, LINHA = A.topo, A.gravar, A.ir_para, A.andar, A.C, A.LINHA
local TRILHO = A.TRILHO
A.sinal = A.sinal or A.programa("sinal")
local S = A.sinal
local abrir, codigo, perto, modo_frio, enviar_codigo, apertar = S.abrir, S.codigo, S.perto, S.modo_frio, S.enviar_codigo, S.apertar
local primeiro = S.primeiro
local NADA = 0xFFFF

local function nome_botao(n)
  return L["b_" .. n] or n
end

-- ==== As teclas de cada tipo ===============================================================

-- k = a tecla, os botões que servem (o primeiro que o controle tiver) e o texto ao lado.
local function lado(x, lista)
  local r = {}
  for i, t in ipairs(lista) do
    r[i] = { k = t[1], s = t[1]:upper(), b = t[2], r = L["r_" .. t[3]], x = x, y = 2 + 19 * i, w = 16 }
  end
  return r
end

local LIGAR, MUDO, FONTE = { "l", { "power", "on", "off" }, "ligar" }, { "m", { "mute" }, "mudo" }, { "f", { "source" }, "fonte" }
local INICIO, VOLTAR, MENU = { "h", { "home", "menu" }, "inicio" }, { "v", { "back", "exit" }, "voltar" }, { "u", { "menu" }, "menu" }
local INFO = { "i", { "info" }, "info" }
local ESQUERDA = {
  tv = { LIGAR, MUDO, FONTE, INICIO, VOLTAR }, box = { LIGAR, MUDO, MENU, INICIO, VOLTAR },
  dvd = { LIGAR, { "e", { "eject" }, "abrir" }, MENU, INFO, VOLTAR },
  proj = { LIGAR, FONTE, MENU, { "b", { "blank" }, "apagar" }, VOLTAR },
}
local NETFLIX = { "n", { "netflix" }, "netflix" }
local DIREITA = {
  tv = { NETFLIX, INFO }, box = { NETFLIX, INFO },
  dvd = { { "p", { "play", "play_pause", "pause" }, "play" }, { "s", { "stop" }, "parar" } },
  proj = { MUDO, { "c", { "freeze" }, "congelar" } },
}

local function montar_teclas(tipo)
  local t = lado(8, ESQUERDA[tipo])
  for i, v in ipairs(lado(168, DIREITA[tipo])) do
    v.y = v.y + 38
    t[#t + 1] = v
  end
  local cx, cy = 110, 51
  for _, d in ipairs { { "cima", "up", 0, -22 }, { "baixo", "down", 0, 22 }, { "esquerda", "left", -24, 0 }, { "direita", "right", 24, 0 }, { "enter", "ok", 0, 0 } } do
    t[#t + 1] = { k = d[1], s = "Ok", b = { d[2] }, x = cx + d[3], y = cy + d[4] - 9, w = 21, h = 19 }
  end
  local pares = tipo == "dvd"
    and { { "-", { "rewind" }, "+", { "forward" }, "avancar" }, { "[", { "prev" }, "]", { "next" }, "faixa" } }
    or { { "-", { "vol-" }, "+", { "vol+" }, "vol" }, { "[", { "ch-", "prev" }, "]", { "ch+", "next" }, "canal" } }
  if tipo == "proj" then pares[2] = { "[", { "Zoom -", "Zoom-", "zoom-" }, "]", { "Zoom +", "Zoom+", "zoom+" }, "zoom" } end
  for i, p in ipairs(pares) do
    local y = 2 + 19 * i
    t[#t + 1] = { k = p[1], s = p[1] == "-" and "−" or p[1], b = p[2], x = 168, y = y, w = 16 }
    t[#t + 1] = { k = p[3], s = p[3], b = p[4], x = 185, y = y, w = 16, r = L["r_" .. p[5]] }
  end
  t[#t + 1] = { k = "tab", s = "Tab", x = 168, y = 97, w = 26, r = L.r_mais }
  for _, v in ipairs(t) do
    v.b = v.b and primeiro(A.R, v.b)
    v.apagada = not v.b and v.k ~= "tab"
  end
  -- Ligar e desligar em botões separados: a tecla L alterna entre os dois.
  if t[1].b == "on" and A.R.por.off then t[1].outro = "off" end
  A.R.teclas = t
end

local function abrir_controle(i)
  local c = A.controles[i]
  A.R = abrir(function(p, n) return dados.ler("c" .. c.id .. ".bin", p - 1, n) end)
  if not A.R then return false end
  if A.R.ar then
    local m, v, o, t = perto(A.R, c.modo or modo_frio(A.R), c.vento or 0, c.osc or 0, c.temp or (A.R.t0 > 45 and 73 or 23))
    if not m then return false end
    c.modo, c.vento, c.osc, c.temp = m, v, o, t
  elseif ESQUERDA[c.tipo] then
    montar_teclas(c.tipo)
  end
  return true
end

-- ==== O controle em uso ====================================================================

local function piscar(k)
  A.aceso, A.apaga_em = k, sys.millis() + 150
end

local function so_tecla(k)
  for _, v in ipairs(A.R.teclas) do
    if v.k == k then return tecla(v) end
  end
end

local function sair_do_controle()
  gravar()
  return ir_para("casa", A.E.qual)
end

-- Todos os botões, em lista: ventilador, ar sem temperaturas e o Tab dos outros
local function desenhar_lista()
  local n = #A.R.botoes
  local t = topo(n, 5)
  for l = 1, math.min(5, n) do
    local cy, f = 7 + 20 * l, t + l == A.E.foco
    A.alvo(8, cy - 9, 222, 19, t + l)
    ui.retangulo(18, cy - 3, 7, 7, f and A.aceso == "lista" and C.destaque or TRILHO, true, 3)
    escrever(cortar(nome_botao(A.R.botoes[t + l]), 190, 12, f), 36, cy - 7, f)
    if f then seta(14, cy) end
  end
  rolagem(19, 97, n, 5, t)
end

local function tecla_lista(t)
  if t.tecla == "enter" or t.tecla == "espaco" then
    piscar("lista")
    on_draw()
    apertar(A.R, A.R.botoes[A.E.foco])
    A.apaga_em = sys.millis() + 150
    return
  end
  if t.tecla == "char" and A.R.por[t.char] then return apertar(A.R, t.char, t.repetida) end
  return andar(t, #A.R.botoes)
end

local T = {}

T.todos = {
  desenhar = function()
    titulo(A.controles[A.E.qual].nome .. " · " .. L.todos)
    desenhar_lista()
  end,
  tecla = function(t)
    if t.tecla == "esc" or t.tecla == "del" or t.tecla == "tab" then
      ir_para("controle")
      return true
    end
    return tecla_lista(t)
  end,
}

local MODO_LIGA = { m = "modo", v = "vento", o = "osc" }

local function desenhar_ar(c)
  local cor = c.ligado and C.texto or C.secundario
  local w = ui.texto(16, 23, tostring(c.temp), { tamanho = 34, cor = cor })
  ui.texto(19 + w, 27, A.R.t0 > 45 and "°F" or "°C", { tamanho = 14, negrito = true, cor = cor })
  escrever(c.ligado and L.ligado or L.desligado, 16, 67, false, C.secundario)
  local y = 23
  for _, v in ipairs { { "m", L.modo, L["m_" .. A.R.modos[c.modo + 1]], #A.R.modos }, { "v", L.vento, L["v_" .. A.R.ventos[c.vento + 1]] or A.R.ventos[c.vento + 1], #A.R.ventos },
    { "o", L.oscilar, nil, A.R.osc } } do
    if v[1] ~= "o" or A.R.osc > 1 then
      tecla { k = v[1], s = v[1]:upper(), x = 106, y = y, w = 16, apagada = v[4] < 2 }
      local lw = escrever(v[2], 128, y + 1)
      if v[3] then escrever(cortar(v[3], 96 - lw, 12, true), 228, y + 1, true, nil, "direita")
      else  -- a chave do sistema: 16x8
        local on = c.osc == 1
        ui.retangulo(212, y + 4, 16, 8, on and C.destaque or C.secundario, true, 4)
        ui.circulo(on and 223 or 215, y + 7, 2, C.branco, true)
      end
      y = y + 21
    end
  end
  ui.linha(0, 90, 239, 90, LINHA)
  tecla { k = "cima", x = 8, y = 97, w = 16 }
  tecla { k = "baixo", x = 26, y = 97, w = 16 }
  escrever(L.temperatura, 47, 98)
  tecla { k = "enter", s = "Enter", x = 136, y = 97, w = 38 }
  escrever(c.ligado and L.desligar or L.r_ligar, 180, 98)
end

local function tecla_ar(t, c)
  local k = t.tecla == "char" and t.char:lower() or t.tecla
  if k == "l" then k = "enter" end
  if k == "enter" then
    c.ligado = not c.ligado
  elseif k == "cima" or k == "baixo" then
    local d = k == "cima" and 1 or -1
    local x = c.temp + d
    while x >= A.R.t0 and x <= A.R.t1 and not codigo(A.R, c.modo, c.vento, c.osc, x) do x = x + d end
    if x < A.R.t0 or x > A.R.t1 then return true end
    c.temp = x
  elseif MODO_LIGA[k] then
    local q = k == "m" and #A.R.modos or k == "v" and #A.R.ventos or A.R.osc
    if q < 2 then return end
    -- Pula as combinações que este ar não tem
    local de = c[MODO_LIGA[k]]
    for i = 1, q - 1 do
      local e = { m = c.modo, v = c.vento, o = c.osc }
      e[k] = (de + i) % q
      local m, v, o, temp = perto(A.R, e.m, e.v, e.o, c.temp)
      if m and ({ m = m, v = v, o = o })[k] == e[k] then
        c.modo, c.vento, c.osc, c.temp = m, v, o, temp
        break
      end
    end
    if c[MODO_LIGA[k]] == de then return end
  else
    return
  end
  piscar(k)
  on_draw()
  if k == "enter" and not c.ligado then
    enviar_codigo(A.R, A.R.desliga)
  elseif c.ligado then  -- desligado, só prepara o próximo ligar
    if k == "enter" and A.R.liga ~= NADA then enviar_codigo(A.R, A.R.liga) end
    enviar_codigo(A.R, codigo(A.R, c.modo, c.vento, c.osc, c.temp))
  end
  A.apaga_em = sys.millis() + 150
  return true
end

T.controle = {
  preparar = abrir_controle,
  redesenhar = so_tecla,
  desenhar = function()
    local c = A.controles[A.E.qual]
    titulo(c.nome)
    if A.R.ar then return desenhar_ar(c) end
    if not A.R.teclas then return desenhar_lista() end
    for _, v in ipairs(A.R.teclas) do
      tecla(v)
      if v.r then escrever(v.r, v.x + v.w + 4, v.y + 1, false, v.apagada and TRILHO or nil) end
    end
    if A.R.por["1"] and (c.tipo == "tv" or c.tipo == "box") then
      escrever(L.zero_a_nove, 120, 87, true, nil, "centro")
      escrever(L.canais, 120, 100, false, C.secundario, "centro")
    end
  end,
  tecla = function(t)
    if t.tecla == "esc" or t.tecla == "del" then return sair_do_controle() end
    local c = A.controles[A.E.qual]
    if A.R.ar then return tecla_ar(t, c) end
    if not A.R.teclas then return tecla_lista(t) end
    if t.tecla == "tab" then
      ir_para("todos")
      return true
    end
    local k = t.tecla == "char" and t.char:lower() or t.tecla
    k = k == "=" and "+" or k == "_" and "-" or k == "{" and "[" or k == "}" and "]" or k
    if #k == 1 and k:match("%d") then
      apertar(A.R, k, t.repetida)
      return
    end
    for _, v in ipairs(A.R.teclas) do
      if v.k == k and v.b then
        local b = v.b
        if v.outro and c.ligado then b = v.outro end
        if v.outro then c.ligado = not c.ligado end
        if A.aceso and A.aceso ~= k then
          local antes = A.aceso
          A.aceso = nil
          so_tecla(antes)
        end
        A.aceso = k
        so_tecla(k)
        apertar(A.R, b, t.repetida)
        piscar(k)
        return true
      end
    end
    return k == "cima"
  end,
}

return T
