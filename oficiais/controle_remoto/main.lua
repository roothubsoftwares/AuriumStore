-- Controle remoto universal. Os códigos vêm de codigos/, gerados por ferramentas/codigos_ir.py,
-- que explica o formato dos arquivos. O app lê do cartão só o controle que está em uso.

local C = ui.cores
local ESCURO = sys.tema() == "escuro"
local FAIXA = ui.cor(ESCURO and "#1A1A1A" or "#E6E6E6")
local LINHA = ui.cor(ESCURO and "#7B7D7B" or "#999999")
local TRILHO = ui.cor(ESCURO and "#525252" or "#C0C0C0")
local TIPOS = { "tv", "ar", "vent", "box", "dvd", "proj" }
local NADA = 0xFFFF

-- O botão que cada teste aperta. Os mesmos de LIGADO e SEGUNDO em codigos_ir.py.
local DESLIGADO = { "power", "on" }
local LIGADO = { tv = { "vol+", "mute" }, ar = { "temp+", "temp-", "mode" }, vent = { "speed", "speed+", "osc" },
  box = { "menu", "home", "ok" }, dvd = { "eject", "play", "menu" }, proj = { "menu", "source" } }
local SEGUNDO = { tv = "mute", box = "ok", dvd = "play", proj = "up", vent = "timer", ar = "mode" }

local controles = {}         -- os cadastrados: {id, tipo, nome, modo, vento, osc, temp, ligado}
local E = { tela = "casa", foco = 1 }  -- a tela atual; só valores simples, porque vira JSON ao suspender
local R                      -- o controle em uso, já aberto por abrir()
local achadas = {}           -- na tela da marca: onde começa a linha de cada uma
local marcas                 -- o índice de marcas do tipo
local aceso, apaga_em        -- a tecla desenhada como apertada

-- ==== Leitura dos controles ================================================================

local function largura(n)
  for _, b in ipairs { 0, 1, 2, 3, 4 } do if n <= 1 << b then return b end end
  return 8
end

-- n números de b bits, a partir do byte p
local function numeros(s, p, n, b)
  local r = {}
  for i = 0, n - 1 do
    local k = i * b
    local q = p + (k >> 3)
    local v = b == 0 and 0 or s:byte(q) | (s:byte(q + 1) or 0) << 8
    r[i + 1] = v >> (k & 7) & (1 << b) - 1
  end
  return r, p + (n * b + 7) // 8
end

-- hz e os pares aceso/apagado, cada um nos 4 bytes que o ir.enviar espera
local function paleta(s, p)
  local hz, n = string.unpack("<I2B", s, p)
  local r = {}
  for i = 1, n do r[i] = s:sub(p + i * 4 - 1, p + i * 4 + 2) end
  return { hz = hz * 10, r = r }, p + 3 + n * 4
end

local function textos(s, p)
  local n, r = s:byte(p), {}
  p = p + 1
  for i = 1, n do r[i], p = string.unpack("s1", s, p) end
  return r, p
end

local function abrir(s)
  local r = { s = s, ar = s:byte(1) == 65 }
  if r.ar then
    local p
    r.t0, r.t1 = s:byte(2, 3)
    r.modos, p = textos(s, 4)
    r.ventos, p = textos(s, p)
    r.osc, r.desliga, r.liga, r.tab = string.unpack("<BI2I2", s, p)
    r.grupos = r.tab + 2 * #r.modos * #r.ventos * r.osc * (r.t1 - r.t0 + 1)
    return r
  end
  local n, p = s:byte(2), 3
  r.pal, r.sinal, r.botoes, r.por = {}, {}, {}, {}
  for i = 1, n do r.pal[i], p = paleta(s, p) end
  n, p = string.unpack("<I2", s, p)
  for i = 1, n do
    r.sinal[i] = p
    local k, q = string.unpack("<BI2", s, p)
    p = p + 3 + (q * largura(#r.pal[k + 1].r) + 7) // 8
  end
  n, p = s:byte(p), p + 1
  for i = 1, n do
    local nome, a, b
    nome, a, b, p = string.unpack("<s1I2I2", s, p)
    r.botoes[i] = nome
    r.por[nome] = { a, b }
  end
  return r
end

local function enviar(pal, ind)
  for i = 1, #ind do ind[i] = pal.r[ind[i] + 1] end
  return ir.enviar(pal.hz, table.concat(ind))
end

-- Um código de ar-condicionado, contado através dos grupos
local function enviar_codigo(r, c)
  local s, p = r.s, r.grupos
  local n = s:byte(p)
  p = p + 1
  for _ = 1, n do
    local pal, tam, nv, nc, var, base
    pal, p = paleta(s, p)
    tam, nv, nc, p = string.unpack("<I2I2I2", s, p)
    local b = largura(#pal.r)
    local pos, um = p, (nv * b + 7) // 8
    p = p + nv * 2
    if c < nc then
      base, p = numeros(s, p, tam, b)
      var = numeros(s, p + c * um, nv, b)
      for i = 1, nv do base[string.unpack("<I2", s, pos + i * 2 - 2) + 1] = var[i] end
      return enviar(pal, base)
    end
    c = c - nc
    p = p + (tam * b + 7) // 8 + nc * um
  end
end

-- O código de um estado do ar, com m, v, o e t a partir de 0; nil se não existe
local function codigo(r, m, v, o, t)
  if t < r.t0 or t > r.t1 then return end
  local i = ((m * #r.ventos + v) * r.osc + o) * (r.t1 - r.t0 + 1) + t - r.t0
  local c = string.unpack("<I2", r.s, r.tab + i * 2)
  return c ~= NADA and c or nil
end

-- O estado que existe mais perto do pedido
local function perto(r, m, v, o, t)
  for d = 0, r.t1 - r.t0 do
    for _, x in ipairs { t + d, t - d } do
      if codigo(r, m, v, o, x) then return m, v, o, x end
    end
  end
  for x = 0, #r.ventos * r.osc * (r.t1 - r.t0 + 1) - 1 do
    local g = r.t1 - r.t0 + 1
    local vv, oo, tt = x // g // r.osc, x // g % r.osc, r.t0 + x % g
    if codigo(r, m, vv, oo, tt) then return m, vv, oo, tt end
  end
end

local function modo_frio(r)
  for m, x in ipairs(r.modos) do if x == "cool" then return m - 1 end end
  return 0
end

local function apertar(r, nome, repetida)
  local b = r.por[nome]
  if not b then return false end
  -- RC5 e RC6 trocam um bit a cada aperto; segurando a tecla, ele fica igual
  if b[2] ~= NADA and not repetida then r.alterna = not r.alterna end
  local p = r.sinal[(b[2] ~= NADA and r.alterna and b[2] or b[1]) + 1]
  local k, n = string.unpack("<BI2", r.s, p)
  local pal = r.pal[k + 1]
  return enviar(pal, (numeros(r.s, p + 3, n, largura(#pal.r))))
end

local function primeiro(r, nomes)
  for _, n in ipairs(nomes) do if r.por[n] then return n end end
end

-- ==== Desenho ==============================================================================

local function cortar(s, max, tam, neg)
  if ui.largura_texto(s, tam, neg) <= max then return s end
  while #s > 0 and ui.largura_texto(s .. "…", tam, neg) > max do
    s = s:sub(1, (utf8.offset(s, -1) or 1) - 1)
  end
  return s .. "…"
end

local function escrever(s, x, y, neg, cor, alinha)
  return ui.texto(x, y, s, { tamanho = 12, negrito = neg, cor = cor, alinha = alinha })
end

-- Com a letra de atalho sublinhada
local function com_atalho(s, x, y, neg, cor, letra)
  escrever(s, x, y, neg, cor)
  local i = s:lower():find(letra:lower(), 1, true)
  if not i then return end
  local a = x + ui.largura_texto(s:sub(1, i - 1), 12, neg)
  ui.retangulo(a, y + 13, ui.largura_texto(s:sub(i, i), 12, neg) - 1, 1, cor or C.texto, true)
end

-- A seta de seleção do sistema, 4 px antes do que está em foco
local function seta(x, cy)
  for i, w in ipairs { 1, 2, 3, 4, 4, 3, 2, 1 } do ui.retangulo(x - 8, cy - 5 + i, w, 1, C.texto, true) end
end

local function imagem(nome, cx, cy, tam, y0, y1)
  if cy + tam // 2 < y0 or cy - tam // 2 > y1 then return end
  ui.imagem(cx - tam // 2, cy - tam // 2, "img/" .. nome .. tam .. ".bin")
end

local function titulo(s)
  escrever(cortar(s, 228, 12, true), 4, 0, true)
  ui.linha(0, 15, 239, 15, LINHA)
end

local function tecla(t)
  local on = aceso == t.k
  ui.retangulo(t.x, t.y, t.w, t.h or 15, on and C.destaque or FAIXA, true, 3)
  if not on then ui.retangulo(t.x, t.y, t.w, t.h or 15, LINHA, false, 3) end
  local cor = on and C.branco or t.apagada and TRILHO or C.texto
  local cx, cy = t.x + t.w // 2, t.y + (t.h or 15) // 2
  if t.k == "cima" then ui.triangulo(cx - 3, cy + 2, cx + 3, cy + 2, cx, cy - 2, cor)
  elseif t.k == "baixo" then ui.triangulo(cx - 3, cy - 2, cx + 3, cy - 2, cx, cy + 2, cor)
  elseif t.k == "esquerda" then ui.triangulo(cx + 2, cy - 3, cx + 2, cy + 3, cx - 2, cy, cor)
  elseif t.k == "direita" then ui.triangulo(cx - 2, cy - 3, cx - 2, cy + 3, cx + 2, cy, cor)
  else
    ui.texto(cx, cy - 7, t.s, { tamanho = 12, negrito = true, cor = cor, alinha = "centro",
      fundo = on and C.destaque or FAIXA })
  end
end

local function rolagem(y, h, total, cabem, topo)
  if total <= cabem then return end
  local a = math.max(8, h * cabem // total)
  ui.retangulo(233, y, 3, h, TRILHO, true, 1)
  ui.retangulo(233, y + (h - a) * topo // (total - cabem), 3, a, C.texto, true, 1)
end

-- O primeiro item na tela, para o foco aparecer
local function topo(n, cabem)
  local t = E.topo or 0
  if E.foco <= t then t = E.foco - 1 elseif E.foco > t + cabem then t = E.foco - cabem end
  E.topo = math.max(0, math.min(t, n - cabem))
  return E.topo
end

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
    v.b = v.b and primeiro(R, v.b)
    v.apagada = not v.b and v.k ~= "tab"
  end
  -- Ligar e desligar em botões separados: a tecla L alterna entre os dois.
  if t[1].b == "on" and R.por.off then t[1].outro = "off" end
  R.teclas = t
end

-- ==== Controles cadastrados ================================================================

local function gravar()
  return dados.gravar("controles.json", json.codificar(controles))
end

local function abrir_controle(i)
  local c = controles[i]
  local s = dados.ler("c" .. c.id .. ".bin")
  if not s or #s < 10 then
    R = nil
    return false
  end
  R = abrir(s)
  if R.ar then
    local m, v, o, t = perto(R, c.modo or modo_frio(R), c.vento or 0, c.osc or 0, c.temp or (R.t0 > 45 and 73 or 23))
    if not m then return false end
    c.modo, c.vento, c.osc, c.temp = m, v, o, t
  elseif ESQUERDA[c.tipo] then
    montar_teclas(c.tipo)
  end
  return true
end

-- ==== Telas ================================================================================

local T = {}

local function ir_para(tela, foco)
  E.tela, E.foco, E.topo, aceso = tela, foco or 1, 0, nil
  ui.digitar(tela == "marca" or tela == "nome")
  if T[tela].abrir then T[tela].abrir() end
  on_draw()
end

local function andar(t, n, passo)
  passo = passo or 1
  if t.tecla == "cima" and E.foco > passo then E.foco = E.foco - passo
  elseif t.tecla == "baixo" and E.foco + passo <= n then E.foco = E.foco + passo
  elseif t.tecla == "baixo" then return true
  else return false end
  on_draw()
  return true
end

local function avisar(cat, tit, msg)
  return ui.popup { categoria = cat, titulo = tit, mensagem = msg }
end

-- Início: os controles cadastrados e o Adicionar no fim
T.casa = {
  abrir = function() R, marcas, achadas = nil, nil, {} end,
  desenhar = function(y0, y1)
    titulo(L.controles)
    local n = #controles + 1
    local t = topo(n, 5)
    for l = 1, math.min(5, n) do
      local i, cy = t + l, 7 + 20 * l
      local c, f = controles[i], t + l == E.foco
      if c then
        imagem(c.tipo, 22, cy, 16, y0, y1)
        escrever(cortar(c.nome, 190, 12, f), 36, cy - 7, f)
      else
        ui.circulo(22, cy, 7, C.destaque, true)
        ui.retangulo(19, cy - 1, 7, 2, C.branco, true)
        ui.retangulo(21, cy - 3, 2, 7, C.branco, true)
        com_atalho(L.adicionar, 36, cy - 7, f, nil, L.at_adicionar)
      end
      if f then seta(14, cy) end
    end
    rolagem(19, 97, n, 5, t)
  end,
  tecla = function(t)
    local n = #controles + 1
    if t.tecla == "esc" or t.tecla == "del" then return sys.fechar() end
    if t.tecla == "char" and t.char:lower() == L.at_adicionar then E.foco, t.tecla = n, "enter" end
    if t.tecla == "enter" and E.foco == n then
      if #controles >= 40 then return avisar("info", L.adicionar, L.cheio) end
      if not gravar() then return avisar("erro", L.sem_cartao_t, L.sem_cartao) end
      E.tipo = nil
      return ir_para("tipo")
    elseif t.tecla == "enter" then
      E.qual = E.foco
      if not abrir_controle(E.qual) then return avisar("erro", controles[E.qual].nome, L.estragado) end
      return ir_para("controle")
    elseif t.tecla == "opcoes" and E.foco < n then
      E.qual = E.foco
      return ir_para("opcoes")
    end
    return andar(t, n)
  end,
}

-- Segurar o Enter num controle
T.opcoes = {
  desenhar = function(y0, y1)
    local c = controles[E.qual]
    titulo(c.nome)
    imagem(c.tipo, 48, 63, 60, y0, y1)
    for i, s in ipairs { L.renomear, L.excluir } do
      local y = 38 + 24 * (i - 1)
      com_atalho(s, 98, y, i == E.foco, i == 2 and ui.cor(ESCURO and "#FF7D7D" or "#BA0000") or nil, i == 1 and L.at_renomear or L.at_excluir)
      if i == E.foco then seta(98, y + 8) end
    end
  end,
  tecla = function(t)
    local ch = t.tecla == "char" and t.char:lower()
    if t.tecla == "esc" or t.tecla == "del" then return ir_para("casa", E.qual) end
    if ch == L.at_renomear or ch == L.at_excluir then E.foco, t.tecla = ch == L.at_renomear and 1 or 2, "enter" end
    if t.tecla ~= "enter" then return andar(t, 2) end
    local c = controles[E.qual]
    if E.foco == 1 then
      E.nome, E.novo = c.nome, false
      return ir_para("nome")
    end
    if ui.popup { categoria = "decisao", titulo = L.excluir, mensagem = L.excluir_q:gsub("%%s", (c.nome:gsub("%%", "%%%%"))), nao_vermelho = true } == "sim" then
      table.remove(controles, E.qual)
      gravar()
      dados.apagar("c" .. c.id .. ".bin")
      ir_para("casa", math.max(1, math.min(E.qual, #controles)))
    end
  end,
}

T.tipo = {
  abrir = function()
    for i, t in ipairs(TIPOS) do if t == E.tipo then E.foco = i end end
  end,
  desenhar = function(y0, y1)
    titulo(L.que_aparelho)
    for i, t in ipairs(TIPOS) do
      local cx, cy = 44 + 76 * ((i - 1) % 3), 39 + 42 * ((i - 1) // 3)
      imagem(t, cx, cy, 30, y0, y1)
      if i == E.foco then
        seta(cx - 15, cy)
        escrever(L["t_" .. t], 120, 102, true, nil, "centro")
      end
    end
  end,
  tecla = function(t)
    if t.tecla == "esc" or t.tecla == "del" then return ir_para("casa", #controles + 1) end
    if t.tecla == "enter" then
      E.tipo, E.busca = TIPOS[E.foco], ""
      return ir_para("marca")
    end
    local d = t.tecla == "direita" and 1 or t.tecla == "esquerda" and -1
    if d and E.foco + d >= 1 and E.foco + d <= 6 then
      E.foco = E.foco + d
      return on_draw()
    end
    return andar(t, 6, 3)
  end,
}

-- As marcas que combinam com o texto: primeiro as que começam por ele
local function filtrar()
  local b = E.busca:lower()
  achadas = {}
  for passo = 1, 2 do
    local p = marcas:find("\n", 1, true) + 1  -- pula a "*"
    while p <= #marcas do
      local tab = marcas:find("\t", p, true)
      local onde = marcas:sub(p, tab - 1):lower():find(b, 1, true)
      if onde and (onde == 1) == (passo == 1) then achadas[#achadas + 1] = p end
      p = marcas:find("\n", tab, true) + 1
    end
  end
end

T.marca = {
  abrir = function()
    marcas = pacote.ler("codigos/" .. E.tipo .. ".txt") or "*\t0\t0\n"
    filtrar()
  end,
  desenhar = function()
    titulo(L["t_" .. E.tipo] .. ": " .. L.qual_marca)
    ui.circulo(15, 26, 4, C.texto, false)
    ui.linha(18, 29, 21, 32, C.texto)
    ui.retangulo(30, 19, 198, 18, C.branco, true)
    ui.retangulo(30, 19, 198, 18, C.destaque, false)
    local w = escrever(E.busca, 35, 20, false, C.preto)
    ui.retangulo(36 + w, 22, 1, 12, C.preto, true)
    if E.busca == "" then escrever(L.digite, 41, 20, false, LINHA) end
    local n = #achadas
    local t = 0
    if E.foco <= n then t = topo(n, 4) else t = math.min(E.topo or 0, math.max(0, n - 4)) end
    for l = 1, math.min(4, n) do
      local y, f = 25 + 16 * l, t + l == E.foco
      escrever(cortar(marcas:match("[^\t]+", achadas[t + l]), 190, 12, f), 30, y, f)
      if f then seta(30, y + 8) end
    end
    if n == 0 then escrever(L.nao_achei, 30, 41, false, C.secundario) end
    rolagem(41, 60, n, 4, t)
    ui.linha(0, 104, 239, 104, LINHA)
    escrever(L.nao_sei, 30, 105, E.foco == n + 1)
    if E.foco == n + 1 then seta(30, 113) end
  end,
  tecla = function(t)
    local n = #achadas
    if t.tecla == "esc" then return ir_para("tipo") end
    if t.tecla == "tab" then
      E.foco = E.foco > n and 1 or n + 1
      on_draw()
      return true
    end
    if t.tecla == "enter" then
      E.marca, E.moff, E.mtam = marcas:match("([^\t]+)\t(%d+)\t(%d+)", E.foco > n and 1 or achadas[E.foco])
      return ir_para("ligada")
    end
    local b = E.busca
    if t.tecla == "del" then
      if b == "" then return ir_para("tipo") end
      b = b:sub(1, -2)
    elseif t.tecla == "espaco" then b = b .. " "
    elseif t.tecla == "char" and t.char:byte() < 128 and #b < 20 then b = b .. t.char
    else return andar(t, n + 1) end
    E.busca, E.foco, E.topo = b, 1, 0
    filtrar()
    on_draw()
  end,
}

local function nome_aparelho()
  return E.marca == "*" and L["t_" .. E.tipo] or L["t_" .. E.tipo] .. " " .. E.marca
end

-- O teste i da lista (k = "d" desligado, "l" ligado) e quantos há
local function teste(k, i)
  local bloco = pacote.ler("codigos/" .. E.tipo .. ".bin", tonumber(E.moff), tonumber(E.mtam)) or "\n\n"
  local linha = bloco:match(k == "d" and "^([^\n]*)" or "^[^\n]*\n([^\n]*)")
  local n, achado = 0, nil
  for g in linha:gmatch("[^;]+") do
    n = n + 1
    if n == i then achado = g end
  end
  return achado, n
end

T.ligada = {
  desenhar = function(y0, y1)
    titulo(nome_aparelho())
    imagem(E.tipo, 48, 63, 60, y0, y1)
    escrever(L["ligado_" .. E.tipo], 98, 24, true)
    for i, k in ipairs { "desligada", "ligada" } do
      local y, f = 15 + 32 * i, i == E.foco
      com_atalho(L[k .. "_" .. E.tipo] or L[k], 98, y, f, nil, L["at_" .. k])
      escrever(i == 1 and L.vou_ligar or L["vou_" .. E.tipo], 98, y + 13, false, C.secundario)
      if f then seta(98, y + 8) end
    end
  end,
  tecla = function(t)
    if t.tecla == "esc" or t.tecla == "del" then return ir_para("marca") end
    local ch = t.tecla == "char" and t.char:lower()
    if ch == L.at_desligada or ch == L.at_ligada then E.foco, t.tecla = ch == L.at_desligada and 1 or 2, "enter" end
    if t.tecla ~= "enter" then return andar(t, 2) end
    E.k = E.foco == 1 and "d" or "l"
    local _, n = teste(E.k, 1)
    if n == 0 then return avisar("info", nome_aparelho(), E.k == "d" and L.so_ligado or L.so_desligado) end
    E.n, E.i, E.rodada, E.grupo, E.botao = n, 0, 1, nil, nil
    return ir_para("teste")
  end,
}

-- Manda o código do teste i e guarda qual controle foi
local function testar(i)
  local g
  if E.rodada == 1 then
    g = teste(E.k, i)
    E.atual = g
  else
    local n = 0
    for a, b in E.grupo:gmatch("(%d+),(%d+)") do
      n = n + 1
      if n == i then g = a .. "," .. b end
    end
  end
  local a, b = g:match("^(%d+),(%d+)")
  E.pos, E.tam, E.i = tonumber(a), tonumber(b), i
  R = nil  -- solta o anterior antes de ler o próximo
  R = abrir(pacote.ler("codigos/" .. E.tipo .. ".bin", E.pos, E.tam))
  if R.ar then
    local quer = E.k == "d" and 23 or 18
    if R.t0 > 45 then quer = E.k == "d" and 73 or 64 end
    local m, v, o, t = perto(R, modo_frio(R), 0, 0, quer)
    E.botao = E.k == "d" and L.b_power or t .. " °" .. (R.t0 > 45 and "F" or "C")
    on_draw()
    enviar_codigo(R, E.k == "d" and R.liga ~= NADA and R.liga or codigo(R, m, v, o, t))
  else
    local lig = LIGADO[E.tipo]
    local b1 = primeiro(R, E.k == "d" and DESLIGADO or lig)
    local b2 = E.k == "d" and primeiro(R, lig) or R.por[SEGUNDO[E.tipo]] and SEGUNDO[E.tipo]
    local b3 = E.rodada == 1 and b1 or b2 or b1
    E.botao = nome_botao(b3)
    on_draw()
    apertar(R, b3)
  end
  aceso, apaga_em = "ondas", sys.millis() + 250
  on_draw()
end

local function funcionou()
  if E.i == 0 then return end
  if E.rodada == 1 then
    local _, n = E.atual:gsub("%d+,%d+", "")
    if n > 1 then  -- vários controles têm esse código: outro botão separa um do outro
      E.rodada, E.grupo, E.n, E.i, E.botao = 2, E.atual, n, 0, nil
      return ir_para("teste")
    end
  end
  E.nome, E.novo = nome_aparelho(), true
  if ui.largura_texto(E.nome, 12) > 118 then E.nome = E.marca end
  return ir_para("nome")
end

T.teste = {
  desenhar = function(y0, y1)
    titulo(E.rodada == 1 and L["aponte_" .. E.tipo] or L.mais_um)
    imagem("ctl", 26, 49, 46, y0, y1)
    for r = 1, 3 do  -- as ondas do infravermelho
      local x, h, cor = 41 + 8 * r, 2 + 4 * r, aceso == "ondas" and C.destaque or TRILHO
      for k = 0, 2 do
        ui.linha(x + k, 49 - h, x + 4 + k, 49, cor)
        ui.linha(x + 4 + k, 49, x + k, 49 + h, cor)
      end
    end
    imagem(E.tipo, 106, 49, 60, y0, y1)
    local w = ui.texto(164, 24, tostring(E.i), { tamanho = 18 })
    escrever(L.de .. " " .. E.n, 168 + w, 30, false, C.secundario)
    ui.retangulo(164, 53, 64, 4, TRILHO, true, 2)
    if E.i > 0 then ui.retangulo(164, 53, math.max(4, 64 * E.i // E.n), 4, C.destaque, true, 2) end
    if E.botao then escrever(cortar(E.botao, 70, 12), 164, 61) end
    ui.linha(0, 79, 239, 79, LINHA)
    tecla { k = "enter", s = "Enter", x = 8, y = 84, w = 38 }
    escrever(E.i == 0 and L.mandar or L.proximo, 52, 85)
    if E.i > 1 then
      tecla { k = "esquerda", x = 8, y = 101, w = 38 }
      escrever(L.anterior, 52, 102)
    end
    if E.i > 0 then
      local lw = ui.largura_texto(L.funcionou, 12, true)
      ui.retangulo(222 - lw, 89, lw + 10, 20, C.destaque, true, 3)
      com_atalho(L.funcionou, 227 - lw, 92, true, C.branco, L.at_funcionou)
    end
  end,
  tecla = function(t)
    if t.tecla == "esc" or t.tecla == "del" then
      if E.rodada == 2 then
        E.rodada, E.i, E.botao = 1, 0, nil
        _, E.n = teste(E.k, 1)
        return ir_para("teste")
      end
      return ir_para("ligada", E.k == "d" and 1 or 2)
    elseif t.tecla == "enter" then
      if E.i < E.n then return testar(E.i + 1) end
      if E.rodada == 2 then
        if ui.popup { categoria = "decisao", titulo = L.acabou_t, mensagem = L.usar_primeiro } == "sim" then
          E.pos, E.tam = E.grupo:match("^(%d+),(%d+)")
          E.pos, E.tam = tonumber(E.pos), tonumber(E.tam)
          return funcionou()
        end
      else
        avisar("info", L.acabou_t, E.marca == "*" and L.acabou_todas or L.acabou)
      end
      E.i, E.botao = 0, nil
      return on_draw()
    elseif t.tecla == "esquerda" and E.i > 1 then
      return testar(E.i - 1)
    elseif t.tecla == "char" and t.char:lower() == L.at_funcionou then
      return funcionou()
    end
  end,
}

local function voltar_do_nome()
  if E.novo then return ir_para("teste") end
  return ir_para("opcoes")
end

local function salvar()
  local nome = E.nome:match("^%s*(.-)%s*$")
  if nome == "" then return end
  if not E.novo then
    controles[E.qual].nome = nome
    if not gravar() then avisar("erro", L.sem_cartao_t, L.sem_cartao) end
    return ir_para("casa", E.qual)
  end
  local id = 1
  for _, c in ipairs(controles) do id = math.max(id, c.id + 1) end
  R = nil
  local s = pacote.ler("codigos/" .. E.tipo .. ".bin", E.pos, E.tam)
  if not s or not dados.gravar("c" .. id .. ".bin", s) then return avisar("erro", L.sem_cartao_t, L.sem_cartao) end
  -- O aparelho acabou de responder ao teste: está ligado
  controles[#controles + 1] = { id = id, tipo = E.tipo, nome = nome, ligado = true }
  if not gravar() then
    controles[#controles] = nil
    dados.apagar("c" .. id .. ".bin")
    return avisar("erro", L.sem_cartao_t, L.sem_cartao)
  end
  return ir_para("casa", #controles)
end

T.nome = {
  desenhar = function(y0, y1)
    titulo(E.novo and L.pronto or L.renomear)
    imagem(E.novo and E.tipo or controles[E.qual].tipo, 48, 63, 60, y0, y1)
    escrever(L.nome_controle, 98, 31)
    ui.retangulo(98, 49, 130, 22, C.branco, true)
    ui.retangulo(98, 49, 130, 22, C.destaque, false)
    local w = escrever(E.nome, 103, 53, false, C.preto)
    if E.foco == 1 then ui.retangulo(104 + w, 54, 1, 12, C.preto, true) end
    local lw = ui.largura_texto(L.salvar, 12, true)
    local vx = 230 - lw - 18 - ui.largura_texto(L.voltar, 12, true)
    escrever(L.salvar, 230 - lw, 97, true, C.destaque)
    escrever(L.voltar, vx, 97, true)
    if E.foco == 1 then seta(98, 60) else seta(E.foco == 2 and 230 - lw or vx, 105) end
  end,
  tecla = function(t)
    if t.tecla == "esc" then return voltar_do_nome() end
    if t.tecla == "enter" then
      if E.foco == 3 then return voltar_do_nome() end
      return salvar()
    end
    if t.tecla == "tab" then E.foco = E.foco % 3 + 1
    elseif t.tecla == "baixo" then E.foco = E.foco == 1 and 2 or E.foco
    elseif t.tecla == "cima" and E.foco > 1 then E.foco = 1
    elseif t.tecla == "esquerda" and E.foco == 2 then E.foco = 3
    elseif t.tecla == "direita" and E.foco == 3 then E.foco = 2
    elseif t.tecla == "del" then
      E.foco = 1
      if E.nome ~= "" then E.nome = E.nome:sub(1, utf8.offset(E.nome, -1) - 1) end
    elseif t.tecla == "char" or t.tecla == "espaco" then
      E.foco = 1
      local s = E.nome .. (t.tecla == "espaco" and " " or t.char)
      if ui.largura_texto(s, 12) <= 118 then E.nome = s end
    else return end
    on_draw()
    return true
  end,
}

-- ==== O controle em uso ====================================================================

local function piscar(k)
  aceso, apaga_em = k, sys.millis() + 150
end

local function so_tecla(k)
  for _, v in ipairs(R.teclas) do
    if v.k == k then return tecla(v) end
  end
end

local function sair_do_controle()
  gravar()
  return ir_para("casa", E.qual)
end

-- Todos os botões, em lista: ventilador, ar sem temperaturas e o Tab dos outros
local function desenhar_lista()
  local n = #R.botoes
  local t = topo(n, 5)
  for l = 1, math.min(5, n) do
    local cy, f = 7 + 20 * l, t + l == E.foco
    ui.retangulo(18, cy - 3, 7, 7, f and aceso == "lista" and C.destaque or TRILHO, true, 3)
    escrever(cortar(nome_botao(R.botoes[t + l]), 190, 12, f), 36, cy - 7, f)
    if f then seta(14, cy) end
  end
  rolagem(19, 97, n, 5, t)
end

local function tecla_lista(t)
  if t.tecla == "enter" or t.tecla == "espaco" then
    piscar("lista")
    on_draw()
    apertar(R, R.botoes[E.foco])
    apaga_em = sys.millis() + 150
    return
  end
  if t.tecla == "char" and R.por[t.char] then return apertar(R, t.char, t.repetida) end
  return andar(t, #R.botoes)
end

T.todos = {
  desenhar = function()
    titulo(controles[E.qual].nome .. " · " .. L.todos)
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
  ui.texto(19 + w, 27, R.t0 > 45 and "°F" or "°C", { tamanho = 14, negrito = true, cor = cor })
  escrever(c.ligado and L.ligado or L.desligado, 16, 67, false, C.secundario)
  local y = 23
  for _, v in ipairs { { "m", L.modo, L["m_" .. R.modos[c.modo + 1]], #R.modos }, { "v", L.vento, L["v_" .. R.ventos[c.vento + 1]] or R.ventos[c.vento + 1], #R.ventos },
    { "o", L.oscilar, nil, R.osc } } do
    if v[1] ~= "o" or R.osc > 1 then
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
    while x >= R.t0 and x <= R.t1 and not codigo(R, c.modo, c.vento, c.osc, x) do x = x + d end
    if x < R.t0 or x > R.t1 then return true end
    c.temp = x
  elseif MODO_LIGA[k] then
    local q = k == "m" and #R.modos or k == "v" and #R.ventos or R.osc
    if q < 2 then return end
    -- Pula as combinações que este ar não tem
    local de = c[MODO_LIGA[k]]
    for i = 1, q - 1 do
      local e = { m = c.modo, v = c.vento, o = c.osc }
      e[k] = (de + i) % q
      local m, v, o, temp = perto(R, e.m, e.v, e.o, c.temp)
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
    enviar_codigo(R, R.desliga)
  elseif c.ligado then  -- desligado, só prepara o próximo ligar
    if k == "enter" and R.liga ~= NADA then enviar_codigo(R, R.liga) end
    enviar_codigo(R, codigo(R, c.modo, c.vento, c.osc, c.temp))
  end
  apaga_em = sys.millis() + 150
  return true
end

T.controle = {
  desenhar = function()
    local c = controles[E.qual]
    titulo(c.nome)
    if R.ar then return desenhar_ar(c) end
    if not R.teclas then return desenhar_lista() end
    for _, v in ipairs(R.teclas) do
      tecla(v)
      if v.r then escrever(v.r, v.x + v.w + 4, v.y + 1, false, v.apagada and TRILHO or nil) end
    end
    if R.por["1"] and (c.tipo == "tv" or c.tipo == "box") then
      escrever(L.zero_a_nove, 120, 87, true, nil, "centro")
      escrever(L.canais, 120, 100, false, C.secundario, "centro")
    end
  end,
  tecla = function(t)
    if t.tecla == "esc" or t.tecla == "del" then return sair_do_controle() end
    local c = controles[E.qual]
    if R.ar then return tecla_ar(t, c) end
    if not R.teclas then return tecla_lista(t) end
    if t.tecla == "tab" then
      ir_para("todos")
      return true
    end
    local k = t.tecla == "char" and t.char:lower() or t.tecla
    k = k == "=" and "+" or k == "_" and "-" or k == "{" and "[" or k == "}" and "]" or k
    if #k == 1 and k:match("%d") then
      apertar(R, k, t.repetida)
      return
    end
    for _, v in ipairs(R.teclas) do
      if v.k == k and v.b then
        local b = v.b
        if v.outro and c.ligado then b = v.outro end
        if v.outro then c.ligado = not c.ligado end
        if aceso and aceso ~= k then
          local antes = aceso
          aceso = nil
          so_tecla(antes)
        end
        aceso = k
        so_tecla(k)
        apertar(R, b, t.repetida)
        piscar(k)
        return true
      end
    end
    return k == "cima"
  end,
}

-- ==== Sistema ==============================================================================

function on_draw()
  local d = T[E.tela].desenhar
  ui.quadro(function(y0, y1)
    ui.limpar()
    d(y0, y1)
  end)
end

local function carregar()
  local s = dados.ler("controles.json")
  controles = s and json.decodificar(s) or {}
end

function on_start()
  carregar()
end

function on_key(t)
  return T[E.tela].tecla(t)
end

function on_tick()
  if aceso and sys.millis() >= apaga_em then
    local k = aceso
    aceso = nil
    if E.tela == "controle" and R and R.teclas then so_tecla(k) else on_draw() end
  end
end

function on_suspend()
  gravar()
  aceso = nil
  local c = (E.tela == "controle" or E.tela == "todos") and controles[E.qual]
  return E, c and c.nome or nil
end

function on_resume(estado)
  carregar()
  E = estado and T[estado.tela] and estado or E
  local usa = E.tela == "controle" or E.tela == "todos"
  if (usa or E.tela == "opcoes" or E.tela == "nome" and not E.novo) and not controles[E.qual or 0]
    or usa and not abrir_controle(E.qual) then
    E = { tela = "casa", foco = 1 }
  end
  if E.tela == "marca" then T.marca.abrir() end
  ui.digitar(E.tela == "marca" or E.tela == "nome")
end

function on_close()
  if #controles > 0 then gravar() end
end
