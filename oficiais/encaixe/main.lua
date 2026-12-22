-- Encaixe: peças de vidro caem num vitral; linha cheia some. Jogo original do Aurium OS (MIT).
-- O vitral tem 11 x 16 casas, e além das peças de 4 pedaços há duas de 3.

local COLS, LINS, T = 11, 16, 7
local X0, Y0 = 82, 4
local floor, max, min = math.floor, math.max, math.min
local function c(h) return ui.cor(h) end
local FUNDO, MOLDURA, VAZIO, GRADE = c("#1E1A2B"), c("#8C7A54"), c("#0F0D18"), c("#191626")
local BRANCO, CINZA, OURO, PRETO = c("#FFFFFF"), c("#9A93AD"), c("#FFD54A"), c("#101018")

-- tamanho da matriz, casas (coluna, linha), cor, brilho e sombra
local PECAS = {
  { 4, { 0,1, 1,1, 2,1, 3,1 }, c("#2EC4B6"), c("#9FF0E8"), c("#17806F") },
  { 2, { 0,0, 1,0, 0,1, 1,1 }, c("#F4A259"), c("#FFD9B0"), c("#A8622A") },
  { 3, { 1,0, 0,1, 1,1, 2,1 }, c("#E05780"), c("#FFB3C9"), c("#93304C") },
  { 3, { 0,0, 0,1, 1,1, 2,1 }, c("#5B8DEF"), c("#BDD3FF"), c("#2F559E") },
  { 3, { 2,0, 0,1, 1,1, 2,1 }, c("#F2E94E"), c("#FFFBC0"), c("#A39B1F") },
  { 3, { 1,0, 2,0, 0,1, 1,1 }, c("#7AC74F"), c("#CDF2B4"), c("#457A28") },
  { 3, { 0,0, 1,0, 1,1, 2,1 }, c("#B07BE0"), c("#E3CCFA"), c("#6B4391") },
  { 3, { 0,1, 1,1, 2,1 }, c("#E8EDF2"), c("#FFFFFF"), c("#8D98A5") },
  { 2, { 0,0, 0,1, 1,1 }, c("#D9534F"), c("#FFB6B3"), c("#8C2A27") },
}

local estado = "titulo"    -- titulo, jogo, sumindo, pausa, fim
local campo = {}           -- campo[linha][coluna] = número da peça ou 0
local pontos, feitas, nivel, recorde = 0, 0, 1, 0
local saco, atual, prox = {}, nil, 1
local queda, parado, espera, ultimo = 0, 0, 0, nil
local cheias, segura = {}, {}
local mudou = true

local function limpar()
  campo = {}
  for l = 1, LINS do
    campo[l] = {}
    for k = 1, COLS do campo[l][k] = 0 end
  end
end

local function sortear()  -- um saco com as 9 peças, em ordem aleatória, antes de repetir
  if #saco == 0 then for i = 1, #PECAS do saco[i] = i end end
  return table.remove(saco, math.random(#saco))
end

local function cabe(casas, x, y)
  for i = 1, #casas, 2 do
    local k, l = x + casas[i], y + casas[i + 1]
    if k < 1 or k > COLS or l > LINS or (l >= 1 and campo[l][k] ~= 0) then return false end
  end
  return true
end

local function guardar_recorde()
  if pontos > recorde then
    recorde = pontos
    dados.gravar("recorde.txt", tostring(recorde))
  end
end

local function nova_peca()
  local p = PECAS[prox]
  atual = { n = prox, casas = { table.unpack(p[2]) }, x = floor((COLS - p[1]) / 2) + 1, y = 1 }
  prox = sortear()
  queda, parado = 0, 0
  segura.baixo = "solte"  -- a peça nova só desce rápido depois de soltar a tecla
  if not cabe(atual.casas, atual.x, atual.y) then
    estado = "fim"
    guardar_recorde()
    sys.tom(150, 500)
  end
end

local function novo_jogo()
  limpar()
  pontos, feitas, nivel, saco = 0, 0, 1, {}
  prox = sortear()
  estado = "jogo"
  nova_peca()
end

local function mover(dx)
  if cabe(atual.casas, atual.x + dx, atual.y) then
    atual.x, parado, mudou = atual.x + dx, 0, true
    return true
  end
end

local function girar(volta)
  local n, g, a = PECAS[atual.n][1], {}, atual.casas
  for i = 1, #a, 2 do
    if volta then g[i], g[i + 1] = a[i + 1], n - 1 - a[i]
    else g[i], g[i + 1] = n - 1 - a[i + 1], a[i] end
  end
  -- Perto da parede ou de outra peça, tenta empurrar um pouco: (dx, dy).
  for _, d in ipairs({ { 0, 0 }, { -1, 0 }, { 1, 0 }, { 0, -1 }, { -2, 0 }, { 2, 0 } }) do
    if cabe(g, atual.x + d[1], atual.y + d[2]) then
      atual.casas, atual.x, atual.y = g, atual.x + d[1], atual.y + d[2]
      parado, mudou = 0, true
      sys.tom(900, 15)
      return
    end
  end
end

local function pousar()
  local a = atual
  for i = 1, #a.casas, 2 do
    local l = a.y + a.casas[i + 1]
    if l >= 1 then campo[l][a.x + a.casas[i]] = a.n end
  end
  cheias = {}
  for l = 1, LINS do
    local cheia = true
    for k = 1, COLS do if campo[l][k] == 0 then cheia = false; break end end
    if cheia then cheias[#cheias + 1] = l end
  end
  mudou = true
  if #cheias > 0 then
    estado, espera, atual = "sumindo", 0.28, nil
    sys.tom(700 + 250 * #cheias, 120)
  else
    pontos = pontos + 2
    sys.tom(260, 20)
    nova_peca()
  end
end

local function tirar_cheias()
  for _, l in ipairs(cheias) do
    table.remove(campo, l)
    local nova = {}
    for k = 1, COLS do nova[k] = 0 end
    table.insert(campo, 1, nova)
  end
  pontos = pontos + ({ 50, 150, 350, 700 })[#cheias] * nivel
  feitas = feitas + #cheias
  local n = floor(feitas / 8) + 1
  if n > nivel then nivel = n; sys.tom(1600, 180) end
  cheias, estado = {}, "jogo"
  nova_peca()
end

local function cair()
  if cabe(atual.casas, atual.x, atual.y + 1) then
    atual.y, parado, mudou = atual.y + 1, 0, true
    return true
  end
end

local function soltar()
  local n = 0
  while cair() do n = n + 1 end
  pontos = pontos + n
  pousar()
end

-- --- Desenho ---------------------------------------------------------------------------
local function casa(x, y, n)
  local p = PECAS[n]
  ui.retangulo(x, y, T - 1, T - 1, p[5], true)
  ui.retangulo(x, y, T - 2, T - 2, p[3], true)
  ui.retangulo(x, y, T - 2, 1, p[4], true)
end

local function desenhar_campo(y0, y1)
  ui.retangulo(X0 - 4, Y0 - 3, COLS * T + 7, LINS * T + 6, MOLDURA, true, 2)
  ui.retangulo(X0 - 1, Y0 - 1, COLS * T + 1, LINS * T + 1, VAZIO, true)
  for k = 1, COLS, 2 do ui.retangulo(X0 + (k - 1) * T, Y0, T - 1, LINS * T - 1, GRADE, true) end
  for l = 1, LINS do
    local y = Y0 + (l - 1) * T
    if y <= y1 and y + T > y0 then
      local some = false
      for _, q in ipairs(cheias) do if q == l then some = true end end
      if some then
        local w = floor(COLS * T * espera / 0.28)
        ui.retangulo(X0 + floor((COLS * T - w) / 2), y, w, T - 1, BRANCO, true)
      else
        for k = 1, COLS do
          local n = campo[l][k]
          if n ~= 0 then casa(X0 + (k - 1) * T, y, n) end
        end
      end
    end
  end
  if atual then
    local fim = atual.y
    while cabe(atual.casas, atual.x, fim + 1) do fim = fim + 1 end
    for i = 1, #atual.casas, 2 do
      local x, l = X0 + (atual.x + atual.casas[i] - 1) * T, atual.casas[i + 1] - 1
      if fim > atual.y then ui.retangulo(x + 2, Y0 + (fim + l) * T + 2, 2, 2, PECAS[atual.n][3], true) end
    end
    for i = 1, #atual.casas, 2 do
      local l = atual.y + atual.casas[i + 1]
      if l >= 1 then casa(X0 + (atual.x + atual.casas[i] - 1) * T, Y0 + (l - 1) * T, atual.n) end
    end
  end
end

local function numero(y, nome, v)
  ui.texto(8, y, nome, { tamanho = 12, cor = CINZA })
  ui.texto(8, y + 12, tostring(v), { tamanho = 14, cor = BRANCO })
end

local function aviso(titulo, l1, l2)
  ui.retangulo(30, 28, 180, 60, PRETO, true, 4)
  ui.texto(120, 32, titulo, { tamanho = 18, cor = OURO, alinha = "centro" })
  ui.texto(120, 54, l1, { tamanho = 12, cor = BRANCO, alinha = "centro" })
  ui.texto(120, 69, l2, { tamanho = 12, cor = CINZA, alinha = "centro" })
end

local LETRAS = "XXXXX.X...X..XXXX..XXX..XXXXX.X...X.XXXXX" ..
               "X.....XX..X.X.....X...X...X....X.X..X...." ..
               "XXXX..X.X.X.X.....XXXXX...X.....X...XXXX." ..
               "X.....X..XX.X.....X...X...X....X.X..X...." ..
               "XXXXX.X...X..XXXX.X...X.XXXXX.X...X.XXXXX"

local function desenhar(y0, y1)
  ui.limpar(FUNDO)
  if estado == "titulo" then
    for i = 0, 33 do casa(i * 7 + 1, 106 + i * 5 % 2 * 7, i * 7 % 9 + 1) end
    for i = 0, 33 do if i * 3 % 5 ~= 0 then casa(i * 7 + 1, 113, i * 5 % 9 + 1) end end
    local n = 0
    for ch in LETRAS:gmatch(".") do
      if ch == "X" then casa(18 + n % 41 * 5, 16 + n // 41 * 7, floor(n % 41 / 6) + 1) end
      n = n + 1
    end
    ui.texto(120, 58, L.comecar, { tamanho = 14, cor = BRANCO, alinha = "centro" })
    ui.texto(120, 76, L.teclas, { tamanho = 12, cor = CINZA, alinha = "centro" })
    ui.texto(120, 90, L.recorde .. ": " .. recorde, { tamanho = 12, cor = OURO, alinha = "centro" })
    return
  end
  desenhar_campo(y0, y1)
  numero(4, L.pontos, pontos)
  numero(36, L.linhas, feitas)
  numero(68, L.nivel, nivel)
  ui.texto(172, 4, L.proxima, { tamanho = 12, cor = CINZA })
  local p = PECAS[prox]
  for i = 1, #p[2], 2 do casa(174 + p[2][i] * T, 24 + p[2][i + 1] * T, prox) end
  ui.texto(172, 68, L.recorde, { tamanho = 12, cor = CINZA })
  ui.texto(172, 80, tostring(max(recorde, pontos)), { tamanho = 14, cor = OURO })
  if estado == "pausa" then aviso(L.pausa, L.continuar, L.sair)
  elseif estado == "fim" then
    aviso(L.fim, pontos .. " " .. L.pontos:lower(), pontos >= recorde and pontos > 0 and L.novo_recorde or L.de_novo)
  end
end

local function mostrar() mudou = false; ui.quadro(desenhar) end

-- --- Ciclo de vida ---------------------------------------------------------------------
local function pausar()
  if estado == "sumindo" then tirar_cheias() end
  if estado == "jogo" then estado = "pausa" end
end

function on_start()
  sys.ritmo(25)
  math.randomseed(sys.millis())
  recorde = tonumber(dados.ler("recorde.txt") or "0") or 0
  limpar()
end

function on_suspend()
  pausar()
  if estado ~= "pausa" then return {}, L.recorde .. ": " .. recorde end
  local linhas = {}
  for l = 1, LINS do linhas[l] = table.concat(campo[l]) end
  return { campo = linhas, atual = atual, prox = prox, saco = saco, pontos = pontos, feitas = feitas, nivel = nivel },
    L.nivel .. " " .. nivel .. ", " .. pontos .. " " .. L.pontos:lower()
end

function on_resume(e)
  on_start()
  if e.campo then
    for l = 1, LINS do for k = 1, COLS do campo[l][k] = tonumber(e.campo[l]:sub(k, k)) end end
    atual, prox, saco, pontos, feitas, nivel = e.atual, e.prox, e.saco, e.pontos, e.feitas, e.nivel
    estado = "pausa"
  end
end

function on_draw()
  pausar()
  mostrar()
end

function on_key(t)
  local k = t.tecla
  mudou = true
  if estado == "titulo" then
    if k == "enter" or k == "espaco" then novo_jogo() end
  elseif estado == "fim" then
    if k == "enter" then novo_jogo() elseif k == "esc" then estado = "titulo" end
  elseif estado == "pausa" then
    if k == "enter" then estado, ultimo = "jogo", nil
    elseif k == "esc" then guardar_recorde(); estado = "titulo" end
  elseif k == "esc" or k == "tab" or t.char == "p" or t.char == "P" then
    pausar()
  elseif estado == "jogo" then
    -- A tecla segurada repete no on_tick; daqui só vale o primeiro toque.
    if k == "esquerda" or k == "direita" then
      if not segura[k] then segura[k] = 0; mover(k == "direita" and 1 or -1) end
    elseif k == "cima" or k == "espaco" or t.char == "z" or t.char == "Z" then
      local q = k == "cima" and "cima" or k == "espaco" and "espaco" or "z"
      if not segura[q] then
        segura[q] = 0
        if q == "espaco" then soltar() else girar(q == "z") end
      end
    end
  end
  return k == "cima" and (estado == "jogo" or estado == "sumindo")
end

local function repetir(k, dx, dt)
  if not sys.apertada(k) then segura[k] = nil; return end
  segura[k] = (segura[k] or 0) + dt
  while segura[k] >= 0.2 do segura[k] = segura[k] - 0.05; if not mover(dx) then break end end
end

function on_tick(ms)
  local dt = min((ms - (ultimo or ms)) / 1000, 0.1)
  ultimo = ms
  for _, k in ipairs({ "cima", "espaco", "z" }) do if not sys.apertada(k) then segura[k] = nil end end
  if not sys.apertada("baixo") then segura.baixo = nil end
  if estado == "jogo" then
    repetir("esquerda", -1, dt)
    repetir("direita", 1, dt)
    local rapido = sys.apertada("baixo") and segura.baixo ~= "solte"
    local passo = max(0.07, 0.8 * 0.82 ^ (nivel - 1))
    if rapido then passo = min(passo, 0.05) end
    queda = queda + dt
    if queda >= passo then
      queda = 0
      if cair() and rapido then pontos = pontos + 1 end
    end
    if not cabe(atual.casas, atual.x, atual.y + 1) then
      parado = parado + dt
      if parado >= 0.45 then pousar() end
    end
  elseif estado == "sumindo" then
    espera, mudou = espera - dt, true
    if espera <= 0 then tirar_cheias() end
  end
  if mudou then mostrar() end
end
