-- Fórmula GT: corrida em estrada, com curvas e clima. Jogo original do Aurium OS (licença MIT).
-- Em cada etapa é preciso ultrapassar uma quantidade de carros antes de o tempo acabar.
--
-- A estrada é uma falsa perspectiva: cada faixa de 2 linhas da tela tem uma distância fixa (z) e
-- uma escala (p, 1 = embaixo). Na largura, tudo usa a mesma medida: -1 e 1 são as beiradas.

local PH, H = 106, 34          -- fim da pista na tela e linha do horizonte
local PC, A = 0.92, 4          -- escala no carro do jogador e "abertura" da perspectiva
local VEL = 26                 -- distância por segundo na velocidade máxima
local LONGE = 42               -- onde os carros aparecem
local LARG = 0.36              -- encostou: diferença de lado menor que isto

local floor, max, min, abs = math.floor, math.max, math.min, math.abs
local function c(h) return ui.cor(h) end
local PRETO, BRANCO, CINZA, AMARELO = c("#101418"), c("#FFFFFF"), c("#8A94A0"), c("#FFD54A")
local VERDE, VERMELHO, PAINEL, LUZ = c("#39D353"), c("#FF3B3B"), c("#1B2430"), c("#FF2A2A")
local PNEU = c("#16181C")

-- céu em cima, céu no horizonte, montanha, grama 1 e 2, pista, zebra 1 e 2, árvore, astro
local FASES = {
  { c("#3E9BE8"), c("#A9DBFA"), c("#5B7F9E"), c("#3C9A3F"), c("#358A38"), c("#5C6068"), c("#E23B3B"), BRANCO, c("#1F6B2A"), c("#FFE36B") },
  { c("#9FB4C8"), c("#DCE6EE"), c("#B9C7D4"), c("#EEF3F7"), c("#DCE5EC"), c("#8D97A1"), c("#D25555"), BRANCO, c("#5E7F78"), nil },
  { c("#5B2C6F"), c("#F2894B"), c("#4A2A4F"), c("#6B6A2E"), c("#5E5C28"), c("#4A4650"), c("#C8432F"), c("#F2D6B0"), c("#33401C"), c("#FFC04A") },
  { c("#060A1C"), c("#121A3A"), c("#0B1026"), c("#0B2414"), c("#0A1F11"), c("#22252E"), c("#6A2424"), c("#8890A0"), c("#071A0D"), c("#E8ECF5") },
  { c("#9AA3AB"), c("#B4BCC3"), c("#A6AFB7"), c("#6E8A72"), c("#66826A"), c("#666B71"), c("#B06060"), c("#D8DCE0"), c("#5A715E"), nil },
  { c("#4F6FB5"), c("#F7C6B0"), c("#6F7DA6"), c("#4C8F4A"), c("#438142"), c("#565A63"), c("#D9483F"), BRANCO, c("#2A6432"), c("#FFD9A0") },
}
local NEVE, NOITE, NEBLINA = 2, 4, 5
local TEMPO_FASE = 16

local CORES = { c("#2F80ED"), c("#F2C230"), c("#27AE60"), c("#9B51E0"), c("#F2F2F2"), c("#EB6FA0") }
local COR_JOGADOR = c("#E32636")

-- Cada faixa de 2 linhas: y, escala, meia largura da pista, distância e quanto a curva desloca.
local FAIXAS = {}
for y = H, PH - 2, 2 do
  local p = (y - H + 2) / (PH - H)
  FAIXAS[#FAIXAS + 1] = { y, p, 4 + 88 * p, A * (PC / p - 1), 92 * (1 - p) * (1 - p) }
end

local estado = "titulo"        -- titulo, largada, corrida, passou, fim, pausa
local recorde, pontos, etapa, faltam, tempo = 0, 0, 1, 40, 90
local pos, v, px, curva, alvo_curva, troca = 0, 0, 0, 0, 0, 0
local fundo, relogio, espera, batida, firme = 0, 0, 0, 0, 0
local carros, arvores = {}, {}
local lacuna, atras, ultimo, voltar, bip = 0, 0, nil, "corrida", 0
local lado = 1

local function fase() return floor(relogio / TEMPO_FASE) % #FASES + 1 end
local function escala(z) return PC * A / (z + A) end
local function centro(p) return 120 + curva * 92 * (1 - p) * (1 - p) - px * 40 * p end
local function meta(e) return min(26 + 6 * e, 80) end

-- --- Regras ----------------------------------------------------------------------------
local function nova_etapa(e)
  etapa, faltam, tempo = e, meta(e), 90
  carros, v, px, batida, firme, espera = {}, 0, 0, 0, 0, 3
  curva, alvo_curva, troca, lacuna, atras, bip = 0, 0, 3, 8, 0, 4
  estado, ultimo = "largada", nil
end

local function novo_jogo()
  pontos, relogio = 0, 0
  nova_etapa(1)
end

local function novo_carro(z, vel)
  -- Nunca na mesma pista do anterior duas vezes seguidas; assim sempre há por onde passar.
  local l
  repeat l = math.random(-1, 1) * 0.6 until l ~= lado
  lado = l
  carros[#carros + 1] = { z = z, x = l, v = vel, cor = CORES[math.random(#CORES)], alvo = l,
    muda = math.random(100) <= min(6 * etapa, 45) and math.random(8, 20) or -9 }
end

local function gerar_carros(dt)
  lacuna = lacuna - max(0, v - 0.5) * VEL * dt
  if lacuna <= 0 then
    novo_carro(LONGE, 0.46 + math.random() * 0.08)
    lacuna = max(7, 11 - etapa * 0.4) + math.random() * 4
  end
  if v < 0.42 then  -- devagar: quem ficou para trás passa de volta
    atras = atras - dt
    if atras <= 0 then atras = 1.4; novo_carro(-3, 0.56) end
  end
end

local function bater()
  v, batida, firme = 0.1, 0.9, 2.2
  sys.tom(120, 350)
end

local function mover_carros(dt)
  for i = #carros, 1, -1 do
    local k = carros[i]
    local antes = k.z
    k.z = k.z + (k.v - v) * VEL * dt
    if k.z < k.muda then  -- troca de pista, uma vez só
      k.muda = -9
      k.alvo = k.x == 0 and (math.random(2) == 1 and 0.6 or -0.6) or 0
    end
    k.x = k.x + max(-0.7 * dt, min(0.7 * dt, k.alvo - k.x))
    if abs(k.z) < 0.9 and abs(k.x - px) < LARG and firme <= 0 and antes > -0.5 then
      k.z = 1.4
      bater()
    elseif antes > -1 and k.z <= -1 then
      faltam, pontos = faltam - 1, pontos + 10
      sys.tom(1200, 25)
    elseif antes <= -1 and k.z > -1 then
      faltam = min(faltam + 1, meta(etapa))
    end
    if k.z < -4 or k.z > LONGE + 4 then table.remove(carros, i) end
  end
end

local function andar(dt)
  pos = pos + v * VEL * dt
  fundo = fundo + curva * v * 30 * dt
  for _, a in ipairs(arvores) do
    a.z = a.z - v * VEL * dt
    if a.z < -2.6 then
      a.z = a.z + 40
      a.x = (math.random(2) * 2 - 3) * (1.35 + math.random() * 1.6)
    end
  end
  troca = troca - v * dt
  if troca <= 0 then
    alvo_curva = math.random(4) == 1 and 0 or (math.random() * 2 - 1) * min(0.55 + 0.05 * etapa, 1)
    troca = 2 + math.random() * 2.5
  end
  curva = curva + max(-0.7 * dt, min(0.7 * dt, alvo_curva - curva))
end

local function correr(dt)
  local neve = fase() == NEVE
  local fora = abs(px) > 0.95
  local teto = fora and 0.35 or sys.apertada("cima") and 1 or 0.85
  if batida > 0 then
    batida = batida - dt
  elseif sys.apertada("baixo") or sys.apertada("espaco") then
    v = max(0.2, v - 0.8 * dt)
  elseif v < teto then
    v = min(teto, v + (0.42 - 0.2 * v) * dt)
  else
    v = max(teto, v - (fora and 1.2 or 0.15) * dt)
  end
  firme = max(0, firme - dt)
  local giro = (0.7 + 0.9 * v) * (neve and 0.8 or 1) * dt
  if sys.apertada("esquerda") then px = px - giro end
  if sys.apertada("direita") then px = px + giro end
  px = px - curva * v * v * (neve and 1 or 0.85) * dt  -- a curva joga o carro para fora
  px = max(-1.25, min(1.25, px))
  andar(dt)
  gerar_carros(dt)
  mover_carros(dt)
  tempo = tempo - dt
  if faltam <= 0 then
    faltam = 0
    pontos = pontos + floor(max(tempo, 0)) * 5
    estado, espera = "passou", 2.6
    sys.tom(1600, 250)
  elseif tempo <= 0 then
    tempo, estado = 0, "fim"
    sys.tom(150, 600)
    if pontos > recorde then
      recorde = pontos
      dados.gravar("recorde.txt", tostring(recorde))
    end
  elseif tempo < 10 and floor(tempo) ~= bip then
    bip = floor(tempo)
    sys.tom(900, 60)
  end
end

-- --- Desenho ---------------------------------------------------------------------------
local function ret(x, y, l, a, cor)
  if l >= 1 and a >= 1 then ui.retangulo(floor(x), floor(y), floor(l), floor(a), cor, true) end
end

-- Um carro de fórmula visto de trás, em qualquer tamanho: x = meio, y = chão, l = largura.
local function carro(x, y, l, cor, so_luz)
  local a = l * 0.52
  local x0, y0 = x - l / 2, y - a
  if so_luz then
    ret(x - l * 0.3, y - a * 0.45, max(1, l * 0.14), max(1, a * 0.2), LUZ)
    ret(x + l * 0.16, y - a * 0.45, max(1, l * 0.14), max(1, a * 0.2), LUZ)
    return
  end
  if l < 7 then
    ret(x0, y - max(2, a), max(2, l), max(2, a), cor)
    ret(x0, y - 1, max(2, l), 1, PNEU)
    return
  end
  ret(x0 + l * 0.2, y0 + a * 0.62, l * 0.6, a * 0.2, PNEU)       -- eixo
  ret(x0, y0 + a * 0.36, l * 0.25, a * 0.64, PNEU)               -- pneus
  ret(x0 + l * 0.75, y0 + a * 0.36, l * 0.25, a * 0.64, PNEU)
  ret(x0 + l * 0.33, y0 + a * 0.18, l * 0.34, a * 0.66, cor)     -- corpo
  ret(x0 + l * 0.42, y0 - a * 0.1, l * 0.16, a * 0.3, BRANCO)    -- capacete
  ret(x0 + l * 0.08, y0 + a * 0.16, l * 0.84, max(1, a * 0.16), cor)  -- aerofólio
  ret(x0 + l * 0.08, y0 + a * 0.08, max(1, l * 0.06), a * 0.32, PRETO)
  ret(x0 + l * 0.86, y0 + a * 0.08, max(1, l * 0.06), a * 0.32, PRETO)
  ret(x0 + l * 0.45, y0 + a * 0.62, max(1, l * 0.1), max(1, a * 0.14), cor == COR_JOGADOR and AMARELO or LUZ)
end

local function arvore(x, y, p, cor)
  local l = 34 * p
  if l < 3 then return end
  ret(x - l * 0.08, y - l * 0.3, max(1, l * 0.16), l * 0.3, PNEU)
  ui.triangulo(floor(x - l / 2), floor(y - l * 0.25), floor(x + l / 2), floor(y - l * 0.25), floor(x), floor(y - l * 1.3), cor)
end

local function desenhar_ceu(f, noite)
  ui.retangulo(0, 0, 240, H, f[1], true)
  ui.retangulo(0, 20, 240, H - 20, f[2], true)
  if f[10] then ui.circulo(floor(235 - fundo * 0.2) % 280 - 20, 13, noite and 6 or 8, f[10], true) end
  if noite then
    for i = 0, 8 do ui.retangulo((i * 53 + 17) % 240, (i * 7) % 19 + 1, 1, 1, BRANCO, true) end
  end
  local d = floor(fundo) % 80
  for i = -1, 3 do
    local x = i * 80 - d + 40
    ui.triangulo(x - 44, H, x + 36, H, x - 8, 14, f[3])
    ui.triangulo(x - 6, H, x + 62, H, x + 30, 21, f[3])
  end
end

local function desenhar_pista(f, y0, y1)
  for i = 1, #FAIXAS do
    local b = FAIXAS[i]
    local y = b[1]
    if y > y1 then break end
    if y + 2 > y0 then
      local claro = floor((pos + b[4]) / 3) % 2 == 0
      local w = b[3]
      local cx = 120 + curva * b[5] - px * 40 * b[2]
      local z = max(1, floor(w * 0.09))
      local e, l = floor(cx - w), floor(2 * w)
      ui.retangulo(0, y, 240, 2, claro and f[4] or f[5], true)
      ui.retangulo(e - z, y, l + 2 * z, 2, claro and f[7] or f[8], true)
      ui.retangulo(e, y, l, 2, f[6], true)
      if claro and w > 9 then
        local t = max(1, floor(w * 0.03))
        ui.retangulo(floor(cx - w / 3), y, t, 2, f[8], true)
        ui.retangulo(floor(cx + w / 3), y, t, 2, f[8], true)
      end
    end
  end
end

local function desenhar_painel()
  ui.retangulo(0, PH, 240, 120 - PH, PAINEL, true)
  ui.texto(5, PH, floor(v * 300) .. " km/h", { tamanho = 12, cor = BRANCO })
  ui.texto(74, PH, L.faltam .. " " .. faltam, { tamanho = 12, cor = faltam <= 5 and VERDE or AMARELO })
  ui.texto(182, PH, L.etapa .. " " .. etapa, { tamanho = 12, cor = CINZA, alinha = "direita" })
  ui.texto(235, PH, max(0, math.ceil(tempo)) .. " s", { tamanho = 12, cor = tempo < 10 and VERMELHO or BRANCO, alinha = "direita" })
end

local function quadro_de_texto(titulo, l1, l2)
  ui.retangulo(30, 24, 180, 58, PRETO, true, 4)
  ui.texto(120, 27, titulo, { tamanho = 18, cor = AMARELO, alinha = "centro" })
  ui.texto(120, 49, l1, { tamanho = 12, cor = BRANCO, alinha = "centro" })
  ui.texto(120, 64, l2, { tamanho = 12, cor = CINZA, alinha = "centro" })
end

local ordem = {}
local function preparar()  -- uma vez por quadro: do mais longe para o mais perto
  ordem = {}
  for _, a in ipairs(arvores) do ordem[#ordem + 1] = a end
  if estado ~= "titulo" then for _, k in ipairs(carros) do ordem[#ordem + 1] = k end end
  table.sort(ordem, function(a, b) return a.z > b.z end)
end

local function desenhar_jogador()
  if firme > 0 and batida <= 0 and floor(firme * 10) % 2 == 0 then return end
  local x = 120 + px * 45
  if batida > 0 then x = x + math.random(-3, 3) end
  carro(x, H + (PH - H) * PC + 1, 34, COR_JOGADOR)
end

local function desenhar(y0, y1)
  local n = fase()
  local f, noite = FASES[n], n == NOITE
  if y0 < PH then
    if y0 < H then desenhar_ceu(f, noite) end
    if y1 >= H then desenhar_pista(f, y0, y1) end
    local alcance = n == NEBLINA and 13 or 99
    if alcance < 99 then
      ui.retangulo(0, 14, 240, floor(H + (PH - H) * escala(alcance)) - 14, f[2], true)
    end
    local eu = false
    for _, o in ipairs(ordem) do
      if o.z < 0 and not eu and estado ~= "titulo" then eu = true; desenhar_jogador() end
      if o.z < alcance and o.z > -1.8 then
        local p = escala(o.z)
        local y = H + (PH - H) * p
        local x = centro(p) + o.x * (4 + 88 * p)
        if y - 48 * p <= y1 and y >= y0 and x > -30 and x < 270 then
          if o.cor then carro(x, y, 37 * p, o.cor, noite and o.z > 6)
          else arvore(x, y, p, f[9]) end
        end
      end
    end
    if not eu and estado ~= "titulo" then desenhar_jogador() end
    if estado == "titulo" then
      ui.texto(121, 12, "FÓRMULA GT", { tamanho = 18, cor = PRETO, alinha = "centro" })
      ui.texto(120, 11, "FÓRMULA GT", { tamanho = 18, cor = AMARELO, alinha = "centro" })
      carro(120, 78, 62, COR_JOGADOR)
      ui.retangulo(0, 80, 240, PH - 80, PRETO, true)
      ui.texto(120, 78, L.comecar, { tamanho = 12, cor = BRANCO, alinha = "centro" })
      ui.texto(120, 91, L.teclas, { tamanho = 12, cor = CINZA, alinha = "centro" })
    elseif estado == "largada" then
      quadro_de_texto(tostring(math.ceil(espera)), L.etapa .. " " .. etapa, L.passe .. " " .. faltam .. " " .. L.carros)
    elseif estado == "passou" then
      quadro_de_texto(L.classificado, pontos .. " " .. L.pontos, L.etapa .. " " .. etapa + 1)
    elseif estado == "pausa" then
      quadro_de_texto(L.pausa, L.continuar, L.sair)
    elseif estado == "fim" then
      quadro_de_texto(L.fim, pontos .. " " .. L.pontos, pontos >= recorde and pontos > 0 and L.novo_recorde or L.de_novo)
    end
  end
  if y1 >= PH then
    if estado == "titulo" then
      ui.retangulo(0, PH, 240, 120 - PH, PAINEL, true)
      ui.texto(120, PH, L.recorde .. ": " .. recorde, { tamanho = 12, cor = CINZA, alinha = "centro" })
    else
      desenhar_painel()
    end
  end
end

local function mostrar()
  preparar()
  ui.quadro(desenhar)
end

-- --- Ciclo de vida ---------------------------------------------------------------------
local function pausar()
  if estado == "corrida" or estado == "largada" then voltar, estado = estado, "pausa"; mostrar() end
end

local function para_o_titulo()
  estado, relogio, v, px, carros, ultimo = "titulo", 0, 0.5, 0, {}, nil
end

function on_start()
  sys.ritmo(33)
  math.randomseed(sys.millis())
  recorde = tonumber(dados.ler("recorde.txt") or "0") or 0
  arvores = {}
  for i = 1, 6 do arvores[i] = { z = i * 6.6, x = (i % 2 * 2 - 1) * (1.4 + math.random() * 1.4) } end
  para_o_titulo()
end

function on_resume(e)
  on_start()
  if e.etapa then  -- volta na mesma etapa, em pausa e com nova largada
    nova_etapa(e.etapa)
    pontos, faltam, tempo, relogio = e.pontos, e.faltam, e.tempo, e.relogio
    voltar, estado = "largada", "pausa"
  end
end

function on_suspend()
  if estado == "titulo" or estado == "fim" then return {}, L.recorde .. ": " .. recorde end
  local e = { etapa = etapa, pontos = pontos, faltam = faltam, tempo = tempo, relogio = relogio }
  if estado == "passou" then e.etapa, e.faltam, e.tempo = etapa + 1, meta(etapa + 1), 90 end
  return e, L.etapa .. " " .. e.etapa .. ", " .. pontos .. " " .. L.pontos
end

function on_draw()
  pausar()  -- voltou da ajuda no meio da corrida
  mostrar()
end

function on_key(t)
  if estado == "titulo" then
    if t.tecla == "enter" or t.tecla == "espaco" then novo_jogo() end
  elseif estado == "fim" then
    if t.tecla == "enter" then novo_jogo() elseif t.tecla == "esc" then para_o_titulo() end
  elseif estado == "pausa" then
    if t.tecla == "enter" then estado, ultimo = voltar, nil
    elseif t.tecla == "esc" then para_o_titulo() end
  elseif t.tecla == "esc" or t.tecla == "tab" or t.char == "p" or t.char == "P" then
    pausar()
  end
  return t.tecla == "cima" and estado ~= "titulo" and estado ~= "fim" and estado ~= "pausa"
end

function on_tick(ms)
  if estado == "pausa" or estado == "fim" then ultimo = nil; return end
  local dt = min((ms - (ultimo or ms)) / 1000, 0.08)
  ultimo = ms
  if estado == "titulo" then
    andar(dt)
  elseif estado == "largada" then
    espera = espera - dt
    if math.ceil(espera) < bip then bip = math.ceil(espera); sys.tom(bip > 0 and 700 or 1400, 120) end
    if espera <= 0 then estado, bip = "corrida", 99 end
  elseif estado == "corrida" then
    relogio = relogio + dt
    correr(dt)
  else
    andar(dt)
    espera = espera - dt
    if espera <= 0 then nova_etapa(etapa + 1) end
  end
  mostrar()
end
