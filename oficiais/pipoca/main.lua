-- Pipoca: um cozinheiro limpa a despensa com panelas que estouram em cruz. As caixas escondem
-- ingredientes e a porta de saída, que só abre sem nenhum bicho. Jogo original do Aurium OS (MIT).
--
-- A despensa tem 17 x 7 casas de 14 px; as pilastras ficam nas casas pares das duas direções.

local COLS, LINS, T, X0, Y0, PH = 17, 7, 14, 1, 4, 106
local PAVIO, FOGO = 2.2, 0.45
local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local function c(h) return ui.cor(h) end
local PRETO, BRANCO, CINZA, OURO = c("#14161C"), c("#FFFFFF"), c("#9AA3B5"), c("#FFD54A")
local PAINEL, VERMELHO, CREME, MILHO = c("#1B2430"), c("#E23B3B"), c("#FFF4D2"), c("#FFC93C")
-- piso 1 e 2, pilastra e o brilho dela, rodapé
local SALAS = {
  { c("#7FB069"), c("#74A35F"), c("#5F6B7A"), c("#A9B4C2"), c("#3E4753") },
  { c("#D9A66C"), c("#CD9A60"), c("#7A4B3A"), c("#B9826B"), c("#4E2E22") },
  { c("#7FA7C9"), c("#7399BA"), c("#4A5A86"), c("#8C9CCB"), c("#2D3757") },
  { c("#B79BC9"), c("#AA8EBC"), c("#66497A"), c("#A98ABD"), c("#40294F") },
}
local CAIXA, TABUA, FITA = c("#B9824A"), c("#8C5A2C"), c("#E3B57C")

local COZ = { W = BRANCO, S = c("#D5DBE4"), P = c("#F2B98A"), K = PRETO, R = VERMELHO, A = c("#2F6FD0"), B = c("#7A4A2A") }
local COZINHEIRO = {
  "..WWWWWWWW.." .. ".WWWWWWWWWW." .. ".WWWSWWSWWW." .. "..WWWWWWWW.." .. "..PPPPPPPP.." .. "..PKPPPPKP.." ..
  "..PPPPPPPP.." .. "...BBBBBB..." .. "..RRRRRRRR.." .. ".PWWWWWWWWP." .. "..AAAAAAAA.." .. "..AA....AA.." .. "..KK....KK..",
  "..WWWWWWWW.." .. ".WWWWWWWWWW." .. ".WWWSWWSWWW." .. "..WWWWWWWW.." .. "..PPPPPPPP.." .. "..PKPPPPKP.." ..
  "..PPPPPPPP.." .. "...BBBBBB..." .. "..RRRRRRRR.." .. ".PWWWWWWWWP." .. "..AAAAAAAA.." .. "...AA..AA..." .. "...KK..KK...",
}
-- Cada bicho: velocidade, pontos, quanto persegue (%), voa por cima das caixas?, desenho e cores.
local BICHOS = {
  { 20, 100, 10, false,
    ".GG......GG." .. "GPPG....GPPG" .. "GPPGGGGGGPPG" .. ".GGGGGGGGGG." .. ".GGKGGGGKGG." .. ".GGGGGGGGGG." ..
    "..GGGNNGGG.." .. "...GWWWWG..." .. "..GGGGGGGG.." .. "..NN....NN..",
    { G = c("#8A8F9C"), P = c("#F0A8B4"), K = PRETO, N = c("#F27C93"), W = BRANCO } },
  { 29, 200, 45, false,
    ".K........K." .. "..K......K.." .. "...KRRRRK..." .. "..RRRRRRRR.." .. ".RRWKRRWKRR." .. "KRRRRRRRRRRK" ..
    ".RRRRRRRRRR." .. "K.RRDDDDRR.K" .. "..RRRRRRRR.." .. ".K..K..K..K.",
    { R = c("#C2412D"), D = c("#7E2316"), K = c("#3A1410"), W = BRANCO } },
  { 24, 400, 30, true,
    "LLL......LLL" .. "LLLL....LLLL" .. ".LLLYYYYLLL." .. "..LKKKKKKL.." .. "..YWKYYWKY.." .. "..KKKKKKKK.." ..
    "..YYYYYYYY.." .. "...KKKKKK..." .. "....YYYY...." .. ".....KK.....",
    { Y = c("#F6C321"), K = c("#26211A"), L = c("#D8F1FF"), W = BRANCO } },
}
local PANELA = "...MMMMMM..." .. "..MYMYYMYM.." .. ".MYMMYMMYMM." .. "SSSSSSSSSSSS" .. ".RRRRRRRRRR." .. "SRRWRRRRRRRS" ..
               "SRRWRRRRRRRS" .. ".RRRRRRRRRR." .. ".RRRRRRRRRR." .. "..RRRRRRRR.."
local COR_PANELA = { M = CREME, Y = MILHO, S = c("#59616F"), R = VERMELHO, W = c("#FF9C9C") }
-- panela a mais, sal (estouro maior), tênis (mais rápido)
local ITENS = {
  { "..SSSSSS.." .. "SRRRRRRRRS" .. "SRWRRRRRRS" .. ".RWRRRRRR." .. ".RRRRRRRR." .. "..RRRRRR..", COR_PANELA },
  { "...SSSS..." .. "..SKSSKS.." .. "..WWWWWW.." .. "..WAAAAW.." .. "..WAAAAW.." .. "..WWWWWW..", { S = c("#8E99A8"), K = PRETO, W = BRANCO, A = c("#3E8EE0") } },
  { "...GG....." .. "..GGGG...." .. "..GWGWGG.." .. ".GGGGGGGGG" .. ".WWWWWWWWW" .. "..........", { G = c("#27AE60"), W = BRANCO } },
}
local DIRS = { { 0, -1, "cima" }, { -1, 0, "esquerda" }, { 0, 1, "baixo" }, { 1, 0, "direita" } }

local estado = "titulo"   -- titulo, pronto, jogo, pego, passou, pausa, fim
local pontos, fase, vidas, recorde = 0, 1, 3, 0
local caixas, itens, porta = {}, {}, nil      -- por casa: chave = lin * 20 + col
local panelas, fogo, bichos, cozi = {}, {}, {}, nil
local maximo, alcance, rapidez = 1, 2, 0
local espera, relogio, ultimo, voltar = 0, 0, nil, "jogo"

local function casa(i, j) return j * 20 + i end
local function pilastra(i, j) return i % 2 == 0 and j % 2 == 0 end
local function dentro(i, j) return i >= 1 and i <= COLS and j >= 1 and j <= LINS end
local function panela_em(k)
  for n = 1, #panelas do if panelas[n].k == k then return panelas[n], n end end
end
local function passa(i, j, voa)
  if not dentro(i, j) or pilastra(i, j) then return false end
  local k = casa(i, j)
  return (voa or not caixas[k]) and not panela_em(k)
end

-- --- Fases -----------------------------------------------------------------------------
local function montar()
  caixas, itens, porta, panelas, fogo, bichos = {}, {}, nil, {}, {}, {}
  cozi = { i = 1, j = 1, a = 0, d = nil, vira = false, passo = 0 }
  local lista = {}
  for j = 1, LINS do
    for i = 1, COLS do
      if not pilastra(i, j) and i + j > 4 and math.random(100) <= min(34 + 2 * fase, 48) then
        lista[#lista + 1] = casa(i, j)
        caixas[casa(i, j)] = true
      end
    end
  end
  -- A porta fica numa caixa longe da entrada, e os ingredientes em outras.
  for i = #lista, 2, -1 do
    local k = math.random(i)
    lista[i], lista[k] = lista[k], lista[i]
  end
  for n, k in ipairs(lista) do
    if k % 20 > 7 then porta = k; table.remove(lista, n); break end
  end
  if not porta then porta = casa(COLS, LINS); caixas[porta] = true end
  local quais = { fase % 3 + 1, (fase + 1) % 3 + 1, math.random(3) }
  for n = 1, 3 do if lista[n] then itens[lista[n]] = quais[n] end end
  local livres = {}
  for j = 1, LINS do
    for i = 7, COLS do if passa(i, j) then livres[#livres + 1] = { i, j } end end
  end
  for n = 1, min(3 + fase // 2, 8) do
    if #livres == 0 then break end
    local p = table.remove(livres, math.random(#livres))
    local tipo = 1
    if fase >= 4 and n % 4 == 0 then tipo = 3 elseif fase >= 2 and n % 2 == 0 then tipo = 2 end
    bichos[n] = { t = BICHOS[tipo], i = p[1], j = p[2], a = 0 }
  end
  estado, espera, ultimo = "pronto", 1.6, nil
end

local function novo_jogo()
  pontos, fase, vidas, maximo, alcance, rapidez = 0, 1, 3, 1, 2, 0
  montar()
end

local function guardar_recorde()
  if pontos > recorde then
    recorde = pontos
    dados.gravar("recorde.txt", tostring(recorde))
  end
end

-- --- Panelas ---------------------------------------------------------------------------
local function onde(q)
  local x, y = X0 + (q.i - 1) * T + 7, Y0 + (q.j - 1) * T + 7
  if q.d then x, y = x + DIRS[q.d][1] * q.a, y + DIRS[q.d][2] * q.a end
  return x, y
end

local function casa_de(q)  -- a casa em que está a maior parte do corpo
  if q.d and q.a >= T / 2 then return casa(q.i + DIRS[q.d][1], q.j + DIRS[q.d][2]) end
  return casa(q.i, q.j)
end

local function por_panela()
  local k = casa_de(cozi)
  if #panelas >= maximo or panela_em(k) or caixas[k] then return end
  panelas[#panelas + 1] = { k = k, t = PAVIO, alcance = alcance }
  sys.tom(400, 40)
end

local function estourar(n)
  -- Uma panela no caminho do estouro também estoura, na hora.
  local fila = { table.remove(panelas, n) }
  while #fila > 0 do
    local p = table.remove(fila)
    local i, j = p.k % 20, p.k // 20
    fogo[p.k] = FOGO
    for d = 1, 4 do
      for passo = 1, p.alcance do
        local a, b = i + DIRS[d][1] * passo, j + DIRS[d][2] * passo
        if not dentro(a, b) or pilastra(a, b) then break end
        local k = casa(a, b)
        fogo[k] = FOGO
        if caixas[k] then
          caixas[k] = nil
          pontos = pontos + 10
          break
        end
        local outra, m = panela_em(k)
        if outra then fila[#fila + 1] = table.remove(panelas, m); break end
      end
    end
  end
  sys.tom(130, 260)
end

-- --- Quem anda -------------------------------------------------------------------------
local function chegar(q) q.i, q.j, q.a = q.i + DIRS[q.d][1], q.j + DIRS[q.d][2], 0 end

local function mover_cozinheiro(dt)
  local q = cozi
  local quer
  for d = 1, 4 do if sys.apertada(DIRS[d][3]) then
    -- Com duas setas, vale a que não é a direção de agora: ajuda a fazer a curva.
    if not quer or quer == q.d then quer = d end
  end end
  quer = quer or q.toque
  q.toque = nil
  local passo = (46 + 9 * rapidez) * dt
  if quer and q.d and q.a > 0 and quer ~= q.d and (quer - q.d) % 2 == 0 then
    local a = q.a
    chegar(q)
    q.d, q.a = quer, T - a
  end
  while passo > 0 do
    if q.a == 0 then
      q.d = nil
      if not quer then break end
      local i, j = q.i + DIRS[quer][1], q.j + DIRS[quer][2]
      if passa(i, j) then q.d = quer
      elseif q.antes and q.antes ~= quer and sys.apertada(DIRS[q.antes][3]) and
             passa(q.i + DIRS[q.antes][1], q.j + DIRS[q.antes][2]) then q.d = q.antes
      else break end
      q.antes = q.d
    end
    local anda = min(passo, T - q.a)
    q.a, passo, q.passo = q.a + anda, passo - anda, q.passo + anda
    if q.a >= T then chegar(q) end
  end
  local k = casa_de(q)
  if itens[k] and not caixas[k] and not fogo[k] then
    local n = itens[k]
    itens[k] = nil
    if n == 1 then maximo = min(maximo + 1, 5) elseif n == 2 then alcance = min(alcance + 1, 6)
    else rapidez = min(rapidez + 1, 3) end
    pontos = pontos + 50
    sys.tom(1300, 120)
  end
end

local function mover_bicho(b, dt)
  local passo = (b.t[1] + min(fase, 8)) * dt
  while passo > 0 do
    if b.a == 0 then
      local op, reto = {}, nil
      for d = 1, 4 do
        if passa(b.i + DIRS[d][1], b.j + DIRS[d][2], b.t[4]) then
          op[#op + 1] = d
          if d == b.antes then reto = d end
        end
      end
      if #op == 0 then b.d = nil; return end
      b.d = nil
      if math.random(100) <= b.t[3] then  -- vai na direção do cozinheiro
        local perto = 99
        for _, d in ipairs(op) do
          local k = abs(b.i + DIRS[d][1] - cozi.i) + abs(b.j + DIRS[d][2] - cozi.j)
          if k < perto then perto, b.d = k, d end
        end
      elseif reto and math.random(100) <= 75 then b.d = reto end
      b.d = b.d or op[math.random(#op)]
      b.antes = b.d
    elseif not passa(b.i + DIRS[b.d][1], b.j + DIRS[b.d][2], b.t[4]) and b.a < T / 2 then
      -- puseram uma panela na frente: volta
      local a = b.a
      chegar(b)
      b.d, b.a = (b.d + 1) % 4 + 1, T - a
      b.antes = b.d
    end
    local anda = min(passo, T - b.a)
    b.a, passo = b.a + anda, passo - anda
    if b.a >= T then chegar(b) end
  end
end

local function jogar(dt)
  for k, t in pairs(fogo) do fogo[k] = t > dt and t - dt or nil end
  local n = 1
  while n <= #panelas do
    panelas[n].t = panelas[n].t - dt
    if panelas[n].t <= 0 then estourar(n); n = 1 else n = n + 1 end
  end
  mover_cozinheiro(dt)
  local x, y = onde(cozi)
  local pego = fogo[casa_de(cozi)] ~= nil
  for m = #bichos, 1, -1 do
    local b = bichos[m]
    mover_bicho(b, dt)
    local bx, by = onde(b)
    if fogo[casa_de(b)] then
      pontos = pontos + b.t[2]
      table.remove(bichos, m)
      sys.tom(#bichos == 0 and 1700 or 900, #bichos == 0 and 300 or 90)
    elseif abs(bx - x) + abs(by - y) < 9 then pego = true end
  end
  if pego then
    vidas = vidas - 1
    estado, espera = "pego", 1.4
    sys.tom(150, 500)
  elseif #bichos == 0 and not caixas[porta] and casa_de(cozi) == porta then
    pontos = pontos + 200 * fase
    estado, espera = "passou", 2.2
    sys.tom(1500, 300)
  end
end

-- --- Desenho ---------------------------------------------------------------------------
local PISO = { ("ab"):rep(9):sub(1, COLS), ("ba"):rep(9):sub(1, COLS) }

local function desenhar_sala(y0, y1)
  local s = SALAS[(fase - 1) % #SALAS + 1]
  ui.retangulo(0, 0, 240, PH, s[5], true)
  local piso = { a = s[1], b = s[2] }
  for j = 1, LINS do
    local y = Y0 + (j - 1) * T
    if y <= y1 and y + T > y0 then
      ui.pixels(X0, y, COLS, PISO[j % 2 + 1], piso, T)
      for i = 1, COLS do
        local x, k = X0 + (i - 1) * T, casa(i, j)
        if pilastra(i, j) then
          ui.retangulo(x, y, T, T, s[5], true)
          ui.retangulo(x, y, T - 1, T - 2, s[3], true)
          ui.retangulo(x + 2, y + 2, T - 5, 2, s[4], true)
        elseif caixas[k] then
          ui.retangulo(x, y, T, T, TABUA, true)
          ui.retangulo(x + 1, y + 1, T - 2, 5, CAIXA, true)
          ui.retangulo(x + 1, y + 7, T - 2, 5, CAIXA, true)
          ui.retangulo(x + 5, y + 1, 4, 11, FITA, true)
        else
          if k == porta then
            ui.retangulo(x + 2, y + 1, 10, 13, PRETO, true)
            ui.retangulo(x + 3, y + 2, 8, 12, #bichos == 0 and floor(relogio * 4) % 2 == 0 and OURO or TABUA, true)
            ui.retangulo(x + 9, y + 8, 1, 2, CREME, true)
          end
          if itens[k] then
            ui.retangulo(x + 1, y + 1, 12, 12, OURO, true, 2)
            ui.retangulo(x + 2, y + 2, 10, 10, PAINEL, true, 1)
            ui.pixels(x + 2, y + 4, 10, ITENS[itens[k]][1], ITENS[itens[k]][2])
          end
          if fogo[k] then  -- um punhado de pipoca, que encolhe
            local r = max(2, floor(8 * fogo[k] / FOGO))
            local g = (i * 5 + j * 3) % 3
            ui.circulo(x + 7, y + 7, min(r, 6), MILHO, true)
            ui.circulo(x + 4 + g, y + 5, min(r, 4), CREME, true)
            ui.circulo(x + 9, y + 9 - g, min(r, 4), BRANCO, true)
          end
        end
      end
    end
  end
end

local function desenhar_gente(y0, y1)
  for _, p in ipairs(panelas) do
    local x, y = X0 + (p.k % 20 - 1) * T + 1, Y0 + (p.k // 20 - 1) * T + 2
    if floor(p.t * (p.t < 0.8 and 10 or 4)) % 2 == 0 then y = y + 1 end
    ui.pixels(x, y, 12, PANELA, COR_PANELA)
  end
  for _, b in ipairs(bichos) do
    local x, y = onde(b)
    if y - 8 <= y1 and y + 8 >= y0 then ui.pixels(floor(x) - 6, floor(y) - 5, 12, b.t[5], b.t[6], 1, b.d == 2) end
  end
  if estado ~= "pego" or floor(espera * 8) % 2 == 0 then
    local x, y = onde(cozi)
    ui.pixels(floor(x) - 6, floor(y) - 7, 12, COZINHEIRO[floor(cozi.passo / 5) % 2 + 1], COZ)
  end
end

local function aviso(titulo, l1, l2)
  ui.retangulo(30, 22, 180, 60, PRETO, true, 4)
  ui.texto(120, 26, titulo, { tamanho = 18, cor = OURO, alinha = "centro" })
  ui.texto(120, 48, l1, { tamanho = 12, cor = BRANCO, alinha = "centro" })
  ui.texto(120, 63, l2, { tamanho = 12, cor = CINZA, alinha = "centro" })
end

local LETRAS = "XXXX..XXXXX.XXXX...XXX...XXXX..XXX." .. "X...X...X...X...X.X...X.X.....X...X" ..
               "XXXX....X...XXXX..X...X.X.....XXXXX" .. "X.......X...X.....X...X.X.....X...X" ..
               "X.....XXXXX.X......XXX...XXXX.X...X"

local function desenhar(y0, y1)
  if y0 < PH then
    desenhar_sala(y0, y1)
    if estado == "titulo" then
      ui.retangulo(24, 8, 192, 90, PRETO, true, 4)
      ui.pixels(50, 15, 35, LETRAS, { X = OURO }, 4)
      ui.pixels(80, 42, 12, COZINHEIRO[1], COZ)
      ui.pixels(98, 44, 12, PANELA, COR_PANELA)
      for n = 1, 3 do ui.pixels(102 + n * 16, 44, 12, BICHOS[n][5], BICHOS[n][6]) end
      ui.texto(120, 61, L.comecar, { tamanho = 14, cor = BRANCO, alinha = "centro" })
      ui.texto(120, 79, L.teclas, { tamanho = 12, cor = CINZA, alinha = "centro" })
    else
      desenhar_gente(y0, y1)
      if estado == "pronto" then aviso(L.fase .. " " .. fase, L.pronto, L.dica)
      elseif estado == "passou" then aviso(L.passou, pontos .. " " .. L.pontos, L.fase .. " " .. fase + 1)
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
      for n, v in ipairs({ maximo, alcance, rapidez }) do
        ui.pixels(38 + n * 26, PH + 4, 10, ITENS[n][1], ITENS[n][2])
        ui.texto(50 + n * 26, PH, tostring(v), { tamanho = 12, cor = CINZA })
      end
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

local function para_o_titulo()
  fase = 1
  montar()
  estado = "titulo"
end

function on_start()
  sys.ritmo(33)
  math.randomseed(sys.millis())
  recorde = tonumber(dados.ler("recorde.txt") or "0") or 0
  para_o_titulo()
end

function on_suspend()  -- volta no começo da fase, com o que já foi conquistado
  if estado == "titulo" or estado == "fim" or vidas <= 0 then return {}, L.recorde .. ": " .. recorde end
  local e = { fase = fase + (estado == "passou" and 1 or 0), pontos = pontos, vidas = vidas,
    maximo = maximo, alcance = alcance, rapidez = rapidez }
  return e, L.fase .. " " .. e.fase .. ", " .. pontos .. " " .. L.pontos
end

function on_resume(e)
  on_start()
  if e.fase then
    fase, pontos, vidas, maximo, alcance, rapidez = e.fase, e.pontos, e.vidas, e.maximo, e.alcance, e.rapidez
    montar()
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
  elseif estado == "jogo" then
    if k == "espaco" then por_panela() end
    for d = 1, 4 do if k == DIRS[d][3] then cozi.toque = d end end  -- toque curto anda uma casa
  end
  return k == "cima" and estado ~= "titulo" and estado ~= "fim" and estado ~= "pausa"
end

function on_tick(ms)
  if estado == "pausa" or estado == "fim" or estado == "titulo" then ultimo = nil; return end
  local dt = min((ms - (ultimo or ms)) / 1000, 0.08)
  ultimo = ms
  relogio = relogio + dt
  if estado == "jogo" then
    jogar(dt)
  else
    espera = espera - dt
    if espera <= 0 then
      if estado == "pronto" then estado = "jogo"
      elseif estado == "passou" then fase = fase + 1; montar()
      elseif vidas > 0 then montar()
      else estado = "fim"; guardar_recorde() end
    end
  end
  mostrar()
end
