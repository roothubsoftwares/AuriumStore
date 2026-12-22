-- Raptor: um caça sobe o rio. Jogo original do Aurium OS (licença MIT).
-- Desvie das margens, atire no que aparecer, passe por cima dos tambores para abastecer e
-- derrube a comporta no fim de cada setor.
--
-- O rio é feito de linhas de 8 px, criadas na hora por um sorteio que depende só do setor:
-- quem perde uma vida volta para o começo do mesmo setor, com o mesmo rio.

local PH = 106            -- altura do jogo; embaixo fica o painel
local LIN = 8             -- altura de uma linha do rio
local SETOR = 220         -- linhas por setor
local NAVE_Y, NAVE_L, NAVE_A = 84, 13, 13

local C = {
  preto = ui.cor("#101418"), branco = ui.cor("#FFFFFF"), painel = ui.cor("#1B2430"),
  cinza = ui.cor("#8A94A0"), verde = ui.cor("#39D353"), amarelo = ui.cor("#FFC107"),
  vermelho = ui.cor("#FF3B3B"), laranja = ui.cor("#FF8A1F"), titulo = ui.cor("#FFD54A"),
}
-- Uma paisagem por setor: terra, margem, água, copa das árvores.
local PAISAGEM = {
  { ui.cor("#2E7D32"), ui.cor("#D2B47A"), ui.cor("#1766A6"), ui.cor("#1B5E20") },
  { ui.cor("#C58B4B"), ui.cor("#F0D9A0"), ui.cor("#1D8A99"), ui.cor("#8D5A2B") },
  { ui.cor("#4A5568"), ui.cor("#A0AEC0"), ui.cor("#1E3A5F"), ui.cor("#2D3748") },
}

local COR_NAVE = { B = ui.cor("#D5DCE4"), W = ui.cor("#FFFFFF"), C = ui.cor("#22C7E8"), S = ui.cor("#8794A3"), F = C.laranja }
local NAVE = "......W......" .. "......B......" .. ".....BWB....." .. ".....BCB....." .. "....BBCBB...." ..
             "....BBBBB...." .. "...BBBBBBB..." .. "..BBBSBSBBB.." .. ".BBBBSBSBBBB." .. "BBBB.BBB.BBBB" ..
             "SS..BBBBB..SS" .. "...BB.F.BB..." .. "...S..F..S..."

-- largura, altura, pontos, desenho e cores de cada coisa no rio
local TIPOS = {
  lancha = { 18, 8, 30,
    "........W........." .. "......WWWW........" .. "......WCCWS......." .. "RRRRRRRRRRRRRRRRR." ..
    "SRRRRRRRRRRRRRRRRR" .. ".SRRRRRRRRRRRRRRR." .. "..SSSSSSSSSSSSSS.." .. "...ooooooooooo....",
    { W = C.branco, C = ui.cor("#22C7E8"), S = ui.cor("#5A1F1F"), R = ui.cor("#D84343"), o = ui.cor("#BFE3FF") } },
  drone = { 15, 8, 60,
    "PPPPP.....PPPPP" .. "..K.........K.." .. "..KKK.KKK.KKK.." .. "....KKKKKKK...." .. "....KKRRRKK...." ..
    "..KKK.KKK.KKK.." .. "..K.........K.." .. "PPPPP.....PPPPP",
    { P = ui.cor("#E8EDF2"), K = ui.cor("#23272E"), R = C.vermelho } },
  jato = { 18, 8, 100,
    "S................." .. "SS.....SS........." .. "SSVVVVVVVVVV......" .. "FVVVVVVVVVCCVVV..." ..
    "FVVVVVVVVVVVVVVVVV" .. "SSVVVVVVVVVVVV...." .. "SS...SSSS........." .. "S....SSS..........",
    { S = ui.cor("#5B3E8C"), V = ui.cor("#9C6ADE"), C = C.branco, F = C.laranja } },
  tambor = { 12, 16, 0,
    ".YYYYYYYYYY." .. "YYYYYYYYYYYY" .. "KKKKKKKKKKKK" .. "YYYYYYYYYYYY" .. "YYYYYKKYYYYY" .. "YYYYYKKYYYYY" ..
    "YYYYKKKKYYYY" .. "YYYKKKKKKYYY" .. "YYYKKKKKKYYY" .. "YYYKKKKKKYYY" .. "YYYYKKKKYYYY" .. "YYYYYYYYYYYY" ..
    "KKKKKKKKKKKK" .. "YYYYYYYYYYYY" .. ".YYYYYYYYYY." .. "..oooooooo..",
    { Y = C.amarelo, K = ui.cor("#23272E"), o = ui.cor("#BFE3FF") } },
}

local LOGO = -- "RAPTOR", 5x7 por letra
  "XXXX...XXX..XXXX..XXXXX..XXX..XXXX." .. "X...X.X...X.X...X...X...X...X.X...X" .. "X...X.X...X.X...X...X...X...X.X...X" ..
  "XXXX..XXXXX.XXXX....X...X...X.XXXX." .. "X.X...X...X.X.......X...X...X.X.X.." .. "X..X..X...X.X.......X...X...X.X..X." ..
  "X...X.X...X.X.......X....XXX..X...X"

local estado = "titulo"   -- titulo, jogo, morto, pausa, fim
local recorde, pontos, vidas, setor = 0, 0, 3, 1
local inicio = 0          -- primeira linha do setor atual
local pos, x, comb = 0, 120, 100
local linhas, coisas, tiros, explosoes = {}, {}, {}, {}
local prox = 0            -- próxima linha a criar
local g_setor, g_base, semente = 1, 0, 1
local centro, larg, alvo_c, alvo_l, ilha = 120, 64, 120, 64, 0
local recarga, espera, relogio, aviso, ultimo, vida_extra = 0, 0, 0, 0, nil, 10000
local quer_tiro = false

local floor, max, min, abs = math.floor, math.max, math.min, math.abs

local function sorteio(a, b)
  semente = (semente * 1103515245 + 12345) & 0x7FFFFFFF
  return a + (semente >> 8) % (b - a + 1)
end

local function rumo(v, alvo, passo) return v + max(-passo, min(passo, alvo - v)) end

-- --- O rio -----------------------------------------------------------------------------
local function comecar_setor(s, base)
  g_setor, g_base, semente = s, base, s * 7919 + 17
  centro, larg, alvo_c, alvo_l, ilha = 120, 64, 120, 64, 0
end

local function por_coisa(l, k, tipo)
  local t = TIPOS[tipo]
  local a, b = l[1] + 6, l[2] - 6
  if l[3] then  -- com ilha: um dos dois braços do rio
    if sorteio(0, 1) == 0 then b = l[3] - 4 else a = l[4] + 4 end
  end
  local folga = b - a - t[1]
  -- Um inimigo sempre deixa um vão para a nave passar; no aperto, fica encostado num lado.
  local inimigo = tipo == "lancha" or tipo == "drone"
  if folga < (inimigo and 22 or 0) then return end
  local dx = sorteio(0, folga)
  if inimigo and folga < 52 then dx = dx * 2 < folga and 0 or folga end
  local c = { t = tipo, x = a + dx, y = (g_base + k) * LIN, a = a, b = b - t[1], v = 0 }
  if tipo == "jato" then
    c.a, c.b, c.x, c.v = -40, 260, -30, 76 + 6 * min(g_setor, 10)  -- cruza por cima de tudo
  elseif inimigo and folga >= 52 and sorteio(1, 10) <= 4 + g_setor then
    c.v = (14 + 4 * min(g_setor, 10)) * (sorteio(0, 1) * 2 - 1)
  end
  coisas[#coisas + 1] = c
end

local function criar_linha()
  local k = prox - g_base
  if k >= SETOR then
    comecar_setor(g_setor + 1, prox)
    k = 0
  end
  if k >= SETOR - 28 then
    alvo_c, alvo_l = 120, 64
  elseif k % 14 == 2 then
    alvo_l = sorteio(max(62, 104 - 6 * g_setor), 186)
    alvo_c = sorteio(alvo_l // 2 + 10, 230 - alvo_l // 2)
  end
  centro, larg = rumo(centro, alvo_c, 2), rumo(larg, alvo_l, 4)
  -- Uma ilha no meio, quando o rio é largo: cada braço fica com pelo menos 42 px.
  local cabe = k < SETOR - 40 and k % 56 > 28 and larg - 84 or 0
  ilha = rumo(ilha, max(0, min(cabe, 70)), 4)
  ilha = max(0, min(ilha, larg - 84))
  local x1, x2 = floor(centro - larg / 2), floor(centro + larg / 2)
  local l = { x1, x2, nil, nil, (g_setor - 1) % #PAISAGEM + 1 }
  if ilha >= 8 then l[3], l[4] = floor(centro - ilha / 2), floor(centro + ilha / 2) end
  if sorteio(1, 3) == 1 then  -- uma árvore na margem mais larga
    if x1 > 240 - x2 then if x1 > 16 then l[6] = sorteio(5, x1 - 9) end
    elseif 240 - x2 > 16 then l[6] = sorteio(x2 + 9, 235) end
  end
  linhas[prox] = l
  if k == SETOR - 1 then
    coisas[#coisas + 1] = { t = "comporta", x = x1, y = prox * LIN, l = x2 - x1, vida = 3, linha = prox, setor = g_setor }
  elseif k > 14 and k < SETOR - 14 then
    if k % 24 == 15 then por_coisa(l, k, "tambor")
    elseif k % 24 ~= 14 and k % 24 ~= 16 and sorteio(1, 100) <= 13 + 2 * min(g_setor, 8) then
      local s = sorteio(1, 100)
      por_coisa(l, k, s <= 50 and "lancha" or (s <= 88 or g_setor < 2 or l[3]) and "drone" or "jato")
    end
  end
  prox = prox + 1
end

local function criar_ate_o_alto()
  while prox * LIN < pos + PH + 3 * LIN do criar_linha() end
  local n = floor(pos / LIN) - 2
  while linhas[n] do linhas[n] = nil; n = n - 1 end
end

local function posicionar()
  linhas, coisas, tiros, explosoes = {}, {}, {}, {}
  pos, x, comb, prox = inicio * LIN, 120, 100, inicio
  recarga, aviso, ultimo, quer_tiro = 0, 0, nil, false
  comecar_setor(setor, inicio)
  criar_ate_o_alto()
end

local function novo_jogo()
  pontos, vidas, setor, inicio, vida_extra = 0, 3, 1, 0, 10000
  posicionar()
  estado = "jogo"
end

-- --- Regras ----------------------------------------------------------------------------
local function tela_y(y) return floor(PH - (y - pos)) - LIN end  -- topo na tela de uma linha do rio

local function explodir(px, py) explosoes[#explosoes + 1] = { px, py, 0 } end

local function somar(n)
  pontos = pontos + n
  if pontos >= vida_extra then
    vida_extra, vidas = vida_extra + 10000, min(vidas + 1, 9)
    sys.tom(1600, 200)
  end
end

local function morrer()
  explodir(x, pos + PH - NAVE_Y - 6)
  vidas = vidas - 1
  espera, estado = 1.3, "morto"
  sys.tom(110, 500)
end

local function bate(ax, ay, aw, ah, bx, by, bw, bh)
  return ax < bx + bw and bx < ax + aw and ay < by + bh and by < ay + ah
end

local function nas_margens()
  -- As linhas do rio que a nave ocupa: a ponta e as asas.
  for _, p in ipairs({ { 2, 1 }, { 9, 6 } }) do
    local l = linhas[floor((pos + PH - NAVE_Y - p[1]) / LIN)]
    if l then
      local a, b = x - p[2], x + p[2]
      if a < l[1] or b > l[2] or (l[3] and b > l[3] and a < l[4]) then return true end
    end
  end
  return false
end

local function atirar()
  tiros[#tiros + 1] = { x = x, y = pos + PH - NAVE_Y + 2 }
  recarga = 0.2
  sys.tom(1900, 25)
end

local function mover_coisas(dt)
  local abastecendo = false
  for i = #coisas, 1, -1 do
    local c = coisas[i]
    local sy = tela_y(c.y)
    if sy > PH + 8 then
      table.remove(coisas, i)
    elseif sy > -12 then
      local comporta = c.t == "comporta"
      local t = TIPOS[c.t]
      local w, h = comporta and c.l or t[1], comporta and LIN or t[2]
      if not comporta and c.v ~= 0 then
        c.x = c.x + c.v * dt
        if c.x < c.a then c.x, c.v = c.a, -c.v elseif c.x > c.b then c.x, c.v = c.b, -c.v end
      end
      local fora = false
      if c.t ~= "tambor" then
        for j = #tiros, 1, -1 do
          if bate(tiros[j].x - 1, tela_y(tiros[j].y), 3, 10, c.x, sy, w, h) then
            table.remove(tiros, j)
            if comporta then c.vida = c.vida - 1 end
            if not comporta or c.vida <= 0 then fora = true else sys.tom(500, 30) end
            break
          end
        end
      end
      if fora then
        if comporta then
          somar(500)
          for k = 0, 3 do explodir(c.x + 8 + k * 16, c.y + 4) end
          setor, inicio = c.setor + 1, c.linha + 1  -- daqui em diante, volta-se para cá
          sys.tom(160, 350)
        else
          somar(t[3])
          explodir(c.x + w // 2, c.y + 4)
          sys.tom(240, 90)
        end
        table.remove(coisas, i)
      elseif bate(x - 5, NAVE_Y + 1, 11, NAVE_A - 3, c.x, sy, w, h) then
        if c.t == "tambor" then abastecendo = true
        else
          if not comporta then table.remove(coisas, i) end
          return true
        end
      end
    end
  end
  if abastecendo and comb < 100 then
    comb = min(100, comb + 85 * dt)
    aviso = aviso - dt
    if aviso <= 0 then aviso = 0.08; sys.tom(700 + floor(comb) * 8, 40) end
  end
  return false
end

local function mover_tiros(dt)
  for i = #tiros, 1, -1 do
    local t = tiros[i]
    t.y = t.y + 300 * dt
    local l = linhas[floor(t.y / LIN)]
    if not l or t.x < l[1] or t.x > l[2] or (l[3] and t.x > l[3] and t.x < l[4]) or tela_y(t.y) < -10 then
      table.remove(tiros, i)
    end
  end
end

local function passo_do_jogo(dt)
  local v = 58 + 3 * min(setor, 8)
  if sys.apertada("cima") then v = v * 1.6 elseif sys.apertada("baixo") then v = v * 0.6 end
  pos = pos + v * dt
  if sys.apertada("esquerda") then x = x - 105 * dt end
  if sys.apertada("direita") then x = x + 105 * dt end
  recarga = recarga - dt
  if (quer_tiro or sys.apertada("espaco")) and recarga <= 0 and #tiros < 3 then atirar() end
  quer_tiro = false
  comb = comb - 4.3 * dt
  criar_ate_o_alto()
  mover_tiros(dt)
  if mover_coisas(dt) or nas_margens() or comb <= 0 then
    comb = max(comb, 0)
    morrer()
  elseif comb < 25 then
    aviso = aviso - dt
    if aviso <= 0 then aviso = 0.7; sys.tom(900, 60) end
  end
end

-- --- Desenho ---------------------------------------------------------------------------
local function desenhar_rio(y0, y1)
  local n0 = floor((pos + PH - y1) / LIN) - 1
  local n1 = floor((pos + PH - y0) / LIN) + 1
  for n = n0, n1 do
    local l, y = linhas[n], tela_y(n * LIN)
    if l and y <= y1 and y + LIN > y0 then
      local p = PAISAGEM[l[5]]
      ui.retangulo(0, y, 240, LIN, p[1], true)
      ui.retangulo(l[1] - 3, y, l[2] - l[1] + 6, LIN, p[2], true)
      ui.retangulo(l[1], y, l[2] - l[1], LIN, p[3], true)
      if l[3] then
        ui.retangulo(l[3], y, l[4] - l[3], LIN, p[2], true)
        if l[4] - l[3] > 8 then ui.retangulo(l[3] + 3, y, l[4] - l[3] - 6, LIN, p[1], true) end
      end
      if l[6] then ui.circulo(l[6], y + 4, 3, p[4], true) end
    end
  end
end

local function desenhar_coisas(y0, y1)
  for _, c in ipairs(coisas) do
    local y = tela_y(c.y)
    if c.t == "comporta" then
      if y <= y1 and y + LIN > y0 then
        ui.retangulo(c.x, y, c.l, LIN, c.vida == 1 and C.vermelho or c.vida == 2 and C.laranja or C.cinza, true)
        for k = 0, c.l - 8, 16 do ui.retangulo(c.x + k, y + 2, 8, 4, C.amarelo, true) end
      end
    else
      local t = TIPOS[c.t]
      if y <= y1 and y + t[2] > y0 then ui.pixels(floor(c.x), y, t[1], t[4], t[5], 1, c.v < 0) end
    end
  end
  for _, t in ipairs(tiros) do
    local y = tela_y(t.y)
    if y <= y1 and y + 6 > y0 then ui.retangulo(floor(t.x) - 1, y, 2, 6, C.titulo, true) end
  end
  for _, e in ipairs(explosoes) do
    local y, r = tela_y(e[2]) + LIN, floor(3 + e[3] * 22)
    if y - r <= y1 and y + r >= y0 then
      ui.circulo(floor(e[1]), y, r, C.laranja, true)
      ui.circulo(floor(e[1]), y, r // 2, C.titulo, true)
    end
  end
end

local function desenhar_painel()
  ui.retangulo(0, PH, 240, 120 - PH, C.painel, true)
  ui.texto(5, PH, string.format("%06d", pontos), { tamanho = 12, cor = C.branco })
  local baixo = comb < 25
  if not baixo or floor(relogio * 4) % 2 == 0 then
    ui.retangulo(75, PH + 4, floor(90 * comb / 100), 6, baixo and C.vermelho or comb < 50 and C.amarelo or C.verde, true)
  end
  ui.retangulo(74, PH + 3, 92, 8, C.cinza)
  ui.texto(172, PH, L.setor .. " " .. setor, { tamanho = 12, cor = C.cinza })
  ui.texto(235, PH, "×" .. vidas, { tamanho = 12, cor = C.branco, alinha = "direita" })
end

local function faixa_de_texto(titulo, l1, l2)
  ui.retangulo(30, 26, 180, 58, C.preto, true, 4)
  ui.texto(120, 29, titulo, { tamanho = 18, cor = C.titulo, alinha = "centro" })
  ui.texto(120, 51, l1, { tamanho = 12, cor = C.branco, alinha = "centro" })
  ui.texto(120, 66, l2, { tamanho = 12, cor = C.cinza, alinha = "centro" })
end

local function quadro(y0, y1)
  if y0 < PH then
    desenhar_rio(y0, y1)
    if estado == "titulo" then
      ui.pixels(33, 16, 35, LOGO, { X = C.preto }, 5)
      ui.pixels(31, 14, 35, LOGO, { X = C.titulo }, 5)
      ui.pixels(120 - 6, 58, NAVE_L, NAVE, COR_NAVE)
      ui.texto(120, 74, L.comecar, { tamanho = 14, cor = C.branco, alinha = "centro" })
      ui.texto(120, 90, L.teclas, { tamanho = 12, cor = C.branco, alinha = "centro" })
    else
      desenhar_coisas(y0, y1)
      if (estado == "jogo" or estado == "pausa") and NAVE_Y <= y1 and NAVE_Y + NAVE_A > y0 then
        COR_NAVE.F = floor(relogio * 12) % 2 == 0 and C.laranja or C.titulo
        ui.pixels(floor(x) - 6, NAVE_Y, NAVE_L, NAVE, COR_NAVE)
      end
      if estado == "pausa" then faixa_de_texto(L.pausa, L.continuar, L.sair)
      elseif estado == "fim" then
        faixa_de_texto(L.fim, pontos .. " " .. L.pontos, pontos >= recorde and pontos > 0 and L.novo_recorde or L.de_novo)
      end
    end
  end
  if y1 >= PH then
    if estado == "titulo" then
      ui.retangulo(0, PH, 240, 120 - PH, C.painel, true)
      ui.texto(120, PH, L.recorde .. ": " .. recorde, { tamanho = 12, cor = C.cinza, alinha = "centro" })
    else
      desenhar_painel()
    end
  end
end

-- --- Ciclo de vida ---------------------------------------------------------------------
local function pausar()
  if estado == "jogo" then estado = "pausa"; ui.quadro(quadro) end
end

local function para_o_titulo()
  estado, setor, inicio = "titulo", 1, 0
  posicionar()
end

function on_start()
  sys.ritmo(33)
  recorde = tonumber(dados.ler("recorde.txt") or "0") or 0
  para_o_titulo()
end

function on_resume(e)
  on_start()
  if e.vidas then  -- volta para o começo do setor, em pausa
    pontos, vidas, setor, inicio, vida_extra = e.pontos, e.vidas, e.setor, e.inicio, e.extra
    posicionar()
    estado = "pausa"
  end
end

function on_suspend()
  if (estado == "titulo" or estado == "fim") or vidas <= 0 then return {}, L.recorde .. ": " .. recorde end
  return { pontos = pontos, vidas = vidas, setor = setor, inicio = inicio, extra = vida_extra },
    L.setor .. " " .. setor .. ", " .. pontos .. " " .. L.pontos
end

function on_draw()
  pausar()  -- voltou da ajuda no meio do jogo
  ui.quadro(quadro)
end

function on_key(t)
  local ok = t.tecla == "enter" or t.tecla == "espaco"
  if estado == "titulo" then
    if ok then novo_jogo() end
  elseif estado == "fim" then
    if t.tecla == "enter" then novo_jogo() elseif t.tecla == "esc" then para_o_titulo() end
  elseif estado == "pausa" then
    if t.tecla == "enter" then estado, ultimo = "jogo", nil
    elseif t.tecla == "esc" then para_o_titulo() end
  elseif t.tecla == "esc" or t.tecla == "tab" or t.char == "p" or t.char == "P" then
    pausar()
  elseif t.tecla == "espaco" then
    quer_tiro = true
  end
  return estado == "jogo" and t.tecla == "cima" or estado == "morto"
end

function on_tick(ms)
  if estado == "pausa" or estado == "fim" then ultimo = nil; return end
  local dt = min((ms - (ultimo or ms)) / 1000, 0.08)
  ultimo = ms
  relogio = relogio + dt
  for i = #explosoes, 1, -1 do
    local e = explosoes[i]
    e[3] = e[3] + dt
    if e[3] > 0.4 then table.remove(explosoes, i) end
  end
  if estado == "titulo" then
    pos = pos + 24 * dt
    criar_ate_o_alto()
    coisas = {}
  elseif estado == "jogo" then
    passo_do_jogo(dt)
  else
    espera = espera - dt
    if espera <= 0 then
      if vidas > 0 then
        posicionar()
        estado = "jogo"
      else
        if pontos > recorde then
          recorde = pontos
          dados.gravar("recorde.txt", tostring(recorde))
        end
        estado = "fim"
      end
    end
  end
  ui.quadro(quadro)
end
