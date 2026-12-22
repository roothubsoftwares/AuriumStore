-- Faxina: um robô aspirador limpa a casa enquanto os gatos correm atrás dele. A bateria deixa o
-- robô em turbo, e aí são os gatos que fogem. Jogo original do Aurium OS (licença MIT).
--
-- A casa é uma malha de 14 x 6 cruzamentos, a 16 px um do outro, sorteada a cada fase e
-- espelhada. O mapa em casas de 8 px tem 29 x 13: cruzamentos nas ímpares, paredes no resto.

local NX, NY, W, HM = 14, 6, 29, 13
local X0, Y0, PH = 4, 1, 106
local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local function c(h) return ui.cor(h) end
local PRETO, BRANCO, CINZA, OURO = c("#14161C"), c("#FFFFFF"), c("#9AA3B5"), c("#FFD54A")
local PAINEL, VERMELHO, VERDE = c("#1B2430"), c("#FF3B3B"), c("#39D353")
-- chão, parede, topo da parede, sombra, poeira
local CASAS = {
  { c("#C89B6A"), c("#5A3A28"), c("#7A5238"), c("#A87F52"), c("#FFF6E4") },
  { c("#7FB3B0"), c("#27474E"), c("#3A666F"), c("#639590"), c("#F4FFFE") },
  { c("#B7A4D4"), c("#46356B"), c("#634D91"), c("#9885B8"), c("#FFFFFF") },
  { c("#A5BF7E"), c("#3B5227"), c("#557339"), c("#88A264"), c("#FFFFF0") },
}
local COR_ROBO = { K = c("#22262E"), G = c("#59616F"), W = c("#E9EEF5"), C = c("#22C7E8"), R = VERMELHO }
local ROBO = "...KKKKK..." .. "..KWWWWWK.." .. ".KWWWWWWWK." .. "KWWWGGGWWWK" .. "KWWGCCCGWWK" .. "KWWGCCCGWWK" ..
             "KWWGCCCGWWK" .. "KWWWGGGWWWK" .. ".KWWWWWWWK." .. "..KWWWWWK.." .. "...KKKKK..."
local GATO = "KK.......KK" .. "KPK.....KPK" .. "KPPKKKKKPPK" .. "KPPPPPPPPPK" .. "KPOOPPPOOPK" .. "KPOKPPPKOPK" ..
             "KPPPPNPPPPK" .. "KPLPNLNPLPK" .. "KPPPPPPPPPK" .. ".KPPPPPPPK." .. "..KKKKKKK.."
local PELOS = { c("#F08A24"), c("#4A4F5C"), c("#F2F2F2"), c("#B5651D") }
local OLHOS = { c("#D8FF6B"), c("#FFE14A"), c("#6BD0FF"), c("#9BFF8A") }
local NOVELO = "..RRR.." .. ".RrRRR." .. "RrRRrRR" .. "RRRrRRR" .. "RRrRRrR" .. ".RRRRR." .. "..RRR.."
local COR_NOVELO = { R = c("#E0457B"), r = c("#FFA9C6") }

local DIRS = { { 0, -1, "cima" }, { -1, 0, "esquerda" }, { 0, 1, "baixo" }, { 1, 0, "direita" } }

local estado = "titulo"   -- titulo, pronto, jogo, pego, limpou, pausa, fim
local pontos, fase, vidas, recorde, vida_extra = 0, 1, 3, 0, 5000
local aberto, po, texto_po, baterias = {}, {}, {}, {}
local paredes = {}
local restam, total, robo, gatos = 0, 0, nil, {}
local turbo, serie, espera, relogio, novelo, semente = 0, 0, 0, 0, nil, 1
local quer, ultimo, voltar, som = nil, nil, "jogo", 0

-- --- A casa ----------------------------------------------------------------------------
local function sorteio(n)
  semente = (semente * 1103515245 + 12345) & 0x7FFFFFFF
  return (semente >> 8) % n + 1
end

local function livre(col, lin) return aberto[lin] and aberto[lin][col] end

-- Dá para sair do cruzamento (i, j) na direção d? As pontas da fileira do túnel se ligam.
local TUNEL = 3
local function passa(i, j, d)
  local col, lin = 2 * i - 1 + DIRS[d][1], 2 * j - 1 + DIRS[d][2]
  if col < 0 or col >= W then return false end
  return livre(col, lin)
end

local function abrir(i, j, d)
  -- Abre a passagem e a gêmea dela no outro lado da casa.
  local col, lin = 2 * i - 1 + DIRS[d][1], 2 * j - 1 + DIRS[d][2]
  aberto[lin][col], aberto[lin][W - 1 - col] = true, true
end

local function fazer_casa()
  semente = fase * 7919 + 101
  aberto = {}
  for lin = 0, HM - 1 do aberto[lin] = {} end
  -- Metade esquerda: um labirinto que chega a todos os cruzamentos.
  local visto, pilha = {}, { { 1, 1 } }
  visto[1 * 10 + 1] = true
  while #pilha > 0 do
    local p = pilha[#pilha]
    local op = {}
    for d = 1, 4 do
      local a, b = p[1] + DIRS[d][1], p[2] + DIRS[d][2]
      if a >= 1 and a <= NX // 2 and b >= 1 and b <= NY and not visto[a * 10 + b] then op[#op + 1] = d end
    end
    if #op == 0 then pilha[#pilha] = nil
    else
      local d = op[sorteio(#op)]
      abrir(p[1], p[2], d)
      pilha[#pilha + 1] = { p[1] + DIRS[d][1], p[2] + DIRS[d][2] }
      visto[pilha[#pilha][1] * 10 + pilha[#pilha][2]] = true
    end
  end
  for i = 1, NX do for j = 1, NY do aberto[2 * j - 1][2 * i - 1] = true end end
  -- O meio liga as duas metades em cima, embaixo e em mais uma fileira.
  for _, j in ipairs({ 1, NY, 1 + sorteio(NY - 2) }) do aberto[2 * j - 1][W // 2] = true end
  aberto[2 * TUNEL - 1][0], aberto[2 * TUNEL - 1][W - 1] = true, true
  -- Sem becos: cada cruzamento tem pelo menos duas saídas.
  for i = 1, NX // 2 do
    for j = 1, NY do
      local n, fechadas = 0, {}
      for d = 1, 4 do
        local a, b = i + DIRS[d][1], j + DIRS[d][2]
        if passa(i, j, d) then n = n + 1
        elseif a >= 1 and b >= 1 and b <= NY then fechadas[#fechadas + 1] = d end
      end
      if n < 2 or sorteio(6) == 1 and #fechadas > 1 then abrir(i, j, fechadas[sorteio(#fechadas)]) end
    end
  end
  -- O desenho das paredes, uma linha de casas por vez.
  for lin = 0, HM - 1 do
    local a = {}
    for col = 0, W - 1 do a[#a + 1] = livre(col, lin) and "." or "#" end
    paredes[lin] = table.concat(a)
  end
end

local function linha_de_po(lin)
  local t = {}
  for col = 0, W - 1 do t[#t + 1] = po[lin][col] and ".o.." or "...." end
  texto_po[lin] = table.concat(t)
end

local function espalhar_po()
  restam = 0
  baterias = {}
  for lin = 0, HM - 1 do
    po[lin] = {}
    for col = 1, W - 2 do
      if livre(col, lin) then po[lin][col] = true; restam = restam + 1 end
    end
    linha_de_po(lin)
  end
  for _, p in ipairs({ { 1, 1 }, { NX, 1 }, { 1, NY }, { NX, NY } }) do
    baterias[#baterias + 1] = { 2 * p[1] - 1, 2 * p[2] - 1 }
  end
  total, novelo = restam, nil
end

-- --- Quem anda -------------------------------------------------------------------------
-- i, j: o último cruzamento; d: direção (nil = parado); a: quanto já andou até o próximo (0 a 16).
local function onde(q)
  local x, y = X0 + (2 * q.i - 1) * 8 + 4, Y0 + (2 * q.j - 1) * 8 + 4
  if q.d then x, y = x + DIRS[q.d][1] * q.a, y + DIRS[q.d][2] * q.a end
  return x, y
end

local function posicionar()
  robo = { i = NX // 2, j = NY, a = 0, d = nil, olha = 4 }
  gatos = {}
  for n = 1, min(2 + fase // 2, 4) do
    gatos[n] = { n = n, i = ({ 7, 8, 6, 9 })[n], j = 1, a = 0, d = nil, volta = 0, sai = (n - 1) * 1.6 }
  end
  turbo, serie, quer = 0, 0, nil
  estado, espera, ultimo = "pronto", 1.6, nil
end

local function nova_fase()
  fazer_casa()
  espalhar_po()
  posicionar()
end

local function novo_jogo()
  pontos, fase, vidas, vida_extra = 0, 1, 3, 5000
  nova_fase()
end

local function somar(n)
  pontos = pontos + n
  if pontos >= vida_extra then
    vida_extra, vidas = vida_extra + 5000, min(vidas + 1, 5)
    sys.tom(1700, 200)
  end
end

local function chegar(q)  -- chegou ao próximo cruzamento (com a volta pelo túnel)
  q.i, q.j, q.a = q.i + DIRS[q.d][1], q.j + DIRS[q.d][2], 0
  if q.i < 1 then q.i = NX elseif q.i > NX then q.i = 1 end
end

local function mover_robo(dt)
  local r = robo
  local passo = (54 + min(fase, 6) * 2) * dt
  if quer and r.d and quer ~= r.d and (quer - r.d) % 2 == 0 and r.a > 0 then  -- meia-volta
    local a = r.a
    chegar(r)
    r.d, r.a = quer, 16 - a
  end
  while passo > 0 do
    if r.a == 0 then
      if quer and passa(r.i, r.j, quer) then r.d = quer end
      if not r.d or not passa(r.i, r.j, r.d) then r.d = nil; break end
      r.olha = r.d
    end
    local anda = min(passo, 16 - r.a)
    r.a, passo = r.a + anda, passo - anda
    if r.a >= 16 then chegar(r) end
  end
end

local function escolher(g)
  local volta_d = g.d and (g.d + 1) % 4 + 1
  local alvo_i, alvo_j, foge = robo.i, robo.j, false
  if g.volta > 0 then alvo_i, alvo_j = 7, 1
  elseif turbo > 0 then foge = true
  elseif g.n == 2 and robo.d then  -- tenta cercar: mira à frente do robô
    alvo_i, alvo_j = robo.i + 3 * DIRS[robo.d][1], robo.j + 3 * DIRS[robo.d][2]
  elseif g.n == 3 then alvo_i, alvo_j = NX + 1 - robo.i, robo.j
  end
  -- De tempos em tempos todos se distraem e andam à toa; nas primeiras fases, mais ainda.
  local tonto = g.volta <= 0 and (relogio % 18 < 5 or sorteio(100) <= (g.n == 4 and 55 or max(48 - 6 * fase, 10)))
  local melhor, custo = nil, 1e9
  for d = 1, 4 do
    if d ~= volta_d and passa(g.i, g.j, d) then
      local di, dj = g.i + DIRS[d][1] - alvo_i, g.j + DIRS[d][2] - alvo_j
      local k = di * di + dj * dj
      if foge then k = -k end
      if tonto then k = sorteio(1000) end
      if k < custo then melhor, custo = d, k end
    end
  end
  return melhor or volta_d
end

local function mover_gato(g, dt)
  if g.sai > 0 then g.sai = g.sai - dt; return end
  if g.volta > 0 and g.i == 7 and g.j == 1 and g.a == 0 then  -- na caminha: descansa e volta
    g.volta, g.sai, g.d = 0, 2.5, nil
    return
  end
  local v = g.volta > 0 and 110 or turbo > 0 and 30 or min(33 + 4 * fase, 60)
  local passo = v * dt
  while passo > 0 do
    if g.a == 0 then g.d = escolher(g) end
    if not g.d then return end
    local anda = min(passo, 16 - g.a)
    g.a, passo = g.a + anda, passo - anda
    if g.a >= 16 then
      chegar(g)
      if g.volta > 0 and g.i == 7 and g.j == 1 then return end
    end
  end
end

local function aspirar()
  local x, y = onde(robo)
  local col, lin = (x - X0) // 8, (y - Y0) // 8
  if po[lin] and po[lin][col] then
    po[lin][col], restam = nil, restam - 1
    linha_de_po(lin)
    somar(5)
    som = 1 - som
    sys.tom(som == 0 and 420 or 520, 18)
    if restam == total // 2 then novelo = { NX // 2, NY - 2, 9 } end
  end
  for k = #baterias, 1, -1 do
    if baterias[k][1] == col and baterias[k][2] == lin then
      table.remove(baterias, k)
      turbo, serie = max(3, 7.5 - 0.5 * fase), 0
      somar(25)
      sys.tom(1100, 160)
      for _, g in ipairs(gatos) do  -- os gatos dão meia-volta na hora
        if g.volta <= 0 and g.d and g.a > 0 then
          local a, d = g.a, g.d
          chegar(g)
          g.d, g.a = (d + 1) % 4 + 1, 16 - a
        end
      end
    end
  end
  if novelo and robo.a < 8 and robo.i == novelo[1] and robo.j == novelo[2] then
    novelo = nil
    somar(200)
    sys.tom(1400, 150)
  end
end

local function encostou()
  local x, y = onde(robo)
  for _, g in ipairs(gatos) do
    local gx, gy = onde(g)
    if g.volta <= 0 and abs(gx - x) + abs(gy - y) < 8 then
      if turbo > 0 and g.sai <= 0 then
        serie = serie + 1
        somar(100 << (serie - 1))
        g.volta = 1
        sys.tom(700 + 200 * serie, 120)
      elseif turbo <= 0 then
        return true
      end
    end
  end
end

-- --- Desenho ---------------------------------------------------------------------------
local cor_parede, cor_topo, cor_sombra, cor_po = {}, {}, {}, {}
local function desenhar_casa(y0, y1)
  local k = CASAS[(fase - 1) % #CASAS + 1]
  ui.limpar(k[2])
  ui.retangulo(X0, Y0, W * 8, HM * 8, k[1], true)
  cor_parede["#"], cor_topo["#"], cor_sombra["#"], cor_po.o = k[2], k[3], k[4], k[5]
  for lin = 0, HM - 1 do
    local y = Y0 + lin * 8
    if y <= y1 and y + 11 > y0 then
      -- A mesma parede três vezes, cada vez mais alta: sobra a sombra embaixo e o brilho em cima.
      ui.pixels(X0, y + 3, W, paredes[lin], cor_sombra, 8)
      ui.pixels(X0, y, W, paredes[lin], cor_topo, 8)
      ui.pixels(X0, y + 1, W, paredes[lin], cor_parede, 8)
      ui.pixels(X0 + 1, y + 3, W * 4, texto_po[lin], cor_po, 2)
    end
  end
  for _, b in ipairs(baterias) do
    if floor(relogio * 4) % 4 > 0 then
      local x, y = X0 + b[1] * 8, Y0 + b[2] * 8
      ui.retangulo(x + 3, y - 1, 2, 2, BRANCO, true)
      ui.retangulo(x + 1, y, 6, 8, VERDE, true, 1)
      ui.retangulo(x + 3, y + 2, 2, 4, BRANCO, true)
    end
  end
  if novelo then ui.pixels(X0 + (2 * novelo[1] - 1) * 8, Y0 + (2 * novelo[2] - 1) * 8, 7, NOVELO, COR_NOVELO) end
end

local cor_gato = { K = PRETO, N = c("#FF8FA3") }
local function desenhar_gato(g)
  local x, y = onde(g)
  x, y = floor(x) - 5, floor(y) - 5
  if g.volta > 0 then  -- só os olhos, correndo para a caminha
    ui.retangulo(x + 2, y + 4, 3, 3, BRANCO, true)
    ui.retangulo(x + 7, y + 4, 3, 3, BRANCO, true)
    return
  end
  local medo = turbo > 0 and (turbo > 1.8 or floor(turbo * 6) % 2 == 0)
  cor_gato.P = medo and c("#5B7BE0") or PELOS[g.n]
  cor_gato.O = medo and BRANCO or OLHOS[g.n]
  cor_gato.L = medo and c("#5B7BE0") or BRANCO
  ui.pixels(x, y, 11, GATO, cor_gato)
end

local function desenhar_robo()
  local x, y = onde(robo)
  x, y = floor(x), floor(y)
  COR_ROBO.C = turbo > 0 and VERDE or c("#22C7E8")
  ui.pixels(x - 5, y - 5, 11, ROBO, COR_ROBO)
  local d = DIRS[robo.olha]
  ui.retangulo(x + d[1] * 4 - (d[2] ~= 0 and 2 or 0), y + d[2] * 4 - (d[1] ~= 0 and 2 or 0),
    d[2] ~= 0 and 5 or 1, d[1] ~= 0 and 5 or 1, estado == "pego" and VERMELHO or PRETO, true)
end

local function aviso(titulo, l1, l2)
  ui.retangulo(30, 22, 180, 60, PRETO, true, 4)
  ui.texto(120, 26, titulo, { tamanho = 18, cor = OURO, alinha = "centro" })
  ui.texto(120, 48, l1, { tamanho = 12, cor = BRANCO, alinha = "centro" })
  ui.texto(120, 63, l2, { tamanho = 12, cor = CINZA, alinha = "centro" })
end

local LETRAS = "XXXXX..XXX..X...X.XXXXX.X...X..XXX." .. "X.....X...X..X.X....X...XX..X.X...X" ..
               "XXXX..XXXXX...X.....X...X.X.X.XXXXX" .. "X.....X...X..X.X....X...X..XX.X...X" ..
               "X.....X...X.X...X.XXXXX.X...X.X...X"

local function desenhar(y0, y1)
  if y0 < PH then
    desenhar_casa(y0, y1)
    if estado == "titulo" then
      ui.retangulo(24, 10, 192, 86, PRETO, true, 4)
      ui.pixels(50, 17, 35, LETRAS, { X = OURO }, 4)
      ui.pixels(88, 43, 11, ROBO, COR_ROBO)
      for n = 1, 3 do
        cor_gato.P, cor_gato.O, cor_gato.L = PELOS[n], OLHOS[n], BRANCO
        ui.pixels(94 + n * 15, 43, 11, GATO, cor_gato)
      end
      ui.texto(120, 60, L.comecar, { tamanho = 14, cor = BRANCO, alinha = "centro" })
      ui.texto(120, 78, L.teclas, { tamanho = 12, cor = CINZA, alinha = "centro" })
    else
      desenhar_robo()
      if estado ~= "limpou" then for _, g in ipairs(gatos) do desenhar_gato(g) end end
      if estado == "pronto" then aviso(L.fase .. " " .. fase, L.pronto, L.dica)
      elseif estado == "limpou" then aviso(L.limpou, pontos .. " " .. L.pontos, L.fase .. " " .. fase + 1)
      elseif estado == "pausa" then aviso(L.pausa, L.continuar, L.sair)
      elseif estado == "fim" then
        aviso(L.fim, pontos .. " " .. L.pontos, pontos >= recorde and pontos > 0 and L.novo_recorde or L.de_novo)
      end
    end
  end
  if y1 >= PH then
    ui.retangulo(0, PH, 240, 120 - PH, PAINEL, true)
    if estado == "titulo" then
      ui.texto(120, PH, L.recorde .. ": " .. recorde, { tamanho = 12, cor = CINZA, alinha = "centro" })
    else
      ui.texto(5, PH, string.format("%05d", pontos), { tamanho = 12, cor = BRANCO })
      if turbo > 0 then ui.retangulo(60, PH + 4, floor(turbo * 8), 6, VERDE, true) end
      ui.texto(200, PH, L.fase .. " " .. fase, { tamanho = 12, cor = CINZA, alinha = "direita" })
      ui.texto(235, PH, "×" .. vidas, { tamanho = 12, cor = BRANCO, alinha = "direita" })
    end
  end
end

local function mostrar() ui.quadro(desenhar) end

-- --- Ciclo de vida ---------------------------------------------------------------------
local function pausar()
  if estado == "jogo" or estado == "pronto" then voltar, estado = estado, "pausa"; mostrar() end
end

local function guardar_recorde()
  if pontos > recorde then
    recorde = pontos
    dados.gravar("recorde.txt", tostring(recorde))
  end
end

local function para_o_titulo()
  fase = 1
  nova_fase()
  estado = "titulo"
end

function on_start()
  sys.ritmo(33)
  recorde = tonumber(dados.ler("recorde.txt") or "0") or 0
  para_o_titulo()
end

function on_suspend()
  if estado == "titulo" or estado == "fim" or vidas <= 0 then return {}, L.recorde .. ": " .. recorde end
  local linhas = {}
  if estado ~= "limpou" then
    for lin = 0, HM - 1 do
      local t = {}
      for col = 0, W - 1 do t[#t + 1] = po[lin][col] and "o" or "." end
      linhas[lin + 1] = table.concat(t)
    end
  end
  local e = { fase = fase + (estado == "limpou" and 1 or 0), pontos = pontos, vidas = vidas, extra = vida_extra,
    po = linhas, baterias = estado ~= "limpou" and baterias or nil }
  return e, L.fase .. " " .. e.fase .. ", " .. pontos .. " " .. L.pontos
end

function on_resume(e)
  on_start()
  if e.fase then
    fase, pontos, vidas, vida_extra = e.fase, e.pontos, e.vidas, e.extra
    nova_fase()
    if e.po and #e.po == HM then
      restam = 0
      for lin = 0, HM - 1 do
        for col = 0, W - 1 do
          po[lin][col] = e.po[lin + 1]:sub(col + 1, col + 1) == "o" or nil
          if po[lin][col] then restam = restam + 1 end
        end
        linha_de_po(lin)
      end
      baterias = e.baterias or {}
    end
    voltar, estado = "pronto", "pausa"
  end
end

function on_draw()
  pausar()
  mostrar()
end

function on_key(t)
  local k = t.tecla
  if estado == "titulo" then
    if k == "enter" or k == "espaco" then novo_jogo() end
  elseif estado == "fim" then
    if k == "enter" then novo_jogo() elseif k == "esc" then para_o_titulo() end
  elseif estado == "pausa" then
    if k == "enter" then estado, ultimo = voltar, nil
    elseif k == "esc" then guardar_recorde(); para_o_titulo() end
  elseif k == "esc" or k == "tab" or t.char == "p" or t.char == "P" then
    pausar()
  else
    for d = 1, 4 do if k == DIRS[d][3] then quer = d end end
  end
  return k == "cima" and estado ~= "titulo" and estado ~= "fim" and estado ~= "pausa"
end

function on_tick(ms)
  if estado == "pausa" or estado == "fim" or estado == "titulo" then ultimo = nil; return end
  local dt = min((ms - (ultimo or ms)) / 1000, 0.08)
  ultimo = ms
  relogio = relogio + dt
  if estado == "jogo" then
    turbo = max(0, turbo - dt)
    mover_robo(dt)
    aspirar()
    local pego = encostou()
    for _, g in ipairs(gatos) do mover_gato(g, dt) end
    if novelo then
      novelo[3] = novelo[3] - dt
      if novelo[3] <= 0 then novelo = nil end
    end
    if restam <= 0 then
      estado, espera = "limpou", 2.4
      somar(100 * fase)
      sys.tom(1500, 300)
    elseif pego or encostou() then
      vidas = vidas - 1
      estado, espera = "pego", 1.3
      sys.tom(140, 500)
    end
  else
    espera = espera - dt
    if espera <= 0 then
      if estado == "pronto" then estado = "jogo"
      elseif estado == "limpou" then fase = fase + 1; nova_fase()
      elseif vidas > 0 then posicionar()
      else estado = "fim"; guardar_recorde() end
    end
  end
  mostrar()
end
