-- Controle remoto universal. Os códigos vêm de codigos/, gerados por ferramentas/codigos_ir.py,
-- que explica o formato dos arquivos. O app lê do cartão só o controle que está em uso.

local C = ui.cores
local ESCURO = sys.tema() == "escuro"
local FAIXA = ui.cor(ESCURO and "#1A1A1A" or "#E6E6E6")
local LINHA = ui.cor(ESCURO and "#7B7D7B" or "#999999")
local TRILHO = ui.cor(ESCURO and "#525252" or "#C0C0C0")
local NADA = 0xFFFF

-- O que as partes do programa dividem. Só a parte em uso fica na memória: novo.lua cadastra um
-- controle, usar.lua tem as telas dele. Cada uma recebe A e devolve as telas.
local A = {
  controles = {},  -- os cadastrados: {id, tipo, nome, modo, vento, osc, temp, ligado}
  E = { tela = "casa", foco = 1 },  -- a tela atual; só valores simples, porque vira JSON ao suspender
  R = nil,         -- o controle em uso, já aberto por abrir()
  aceso = nil, apaga_em = 0,  -- a tecla desenhada como apertada, e até quando
  C = C, ESCURO = ESCURO, FAIXA = FAIXA, LINHA = LINHA, TRILHO = TRILHO, NADA = NADA,
}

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
  return r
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

-- ler(p, n) devolve até n bytes do controle, a partir do byte p. O de um ar chega a 24 KB: dele só
-- o começo e a tabela dos estados ficam na memória; os códigos são lidos na hora de mandar.
local function abrir(ler)
  local s = ler(1, 1024)
  if not s or #s < 10 then return end
  local r = { ler = ler, ar = s:byte(1) == 65 }
  if r.ar then
    local p
    r.t0, r.t1 = s:byte(2, 3)
    r.modos, p = textos(s, 4)
    r.ventos, p = textos(s, p)
    r.osc, r.desliga, r.liga, r.tab = string.unpack("<BI2I2", s, p)
    r.grupos = r.tab + 2 * #r.modos * #r.ventos * r.osc * (r.t1 - r.t0 + 1)
    r.s = ler(1, r.grupos - 1)
    return r
  end
  if #s == 1024 then s = ler(1, 65536) end
  r.s = s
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

-- Manda n números de b bits a partir do byte p. Vai de 48 em 48: uma tabela com todos gastava
-- 24 KB. pos e var (os que mudam entre os códigos de um ar) trocam alguns deles.
local function enviar(pal, s, p, n, b, pos, var)
  local r = {}
  for i = 0, n - 1, 48 do
    local t = numeros(s, p + i * b // 8, math.min(48, n - i), b)
    if pos then
      for k, v in ipairs(var) do
        local q = string.unpack("<I2", s, pos + k * 2 - 2) - i
        if q >= 0 and q < #t then t[q + 1] = v end
      end
    end
    for k = 1, #t do t[k] = pal.r[t[k] + 1] end
    r[#r + 1] = table.concat(t)
  end
  return ir.enviar(pal.hz, table.concat(r))
end

-- Um código de ar-condicionado, contado através dos grupos
local function enviar_codigo(r, c)
  local p = r.grupos + 1
  for _ = 1, r.ler(r.grupos, 1):byte() do
    -- A paleta tem até 255 pares: 3 + 255 * 4 bytes, e mais 6 dos três números
    local s = r.ler(p, 1029)
    local pal, q = paleta(s, 1)
    local tam, nv, nc
    tam, nv, nc, q = string.unpack("<I2I2I2", s, q)
    local b = largura(#pal.r)
    local um, base = (nv * b + 7) // 8, nv * 2 + (tam * b + 7) // 8
    p = p + q - 1
    if c < nc then
      local var = numeros(r.ler(p + base + c * um, um), 1, nv, b)
      return enviar(pal, r.ler(p, base), nv * 2 + 1, tam, b, 1, var)
    end
    c = c - nc
    p = p + base + nc * um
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
  return enviar(pal, r.s, p + 3, n, largura(#pal.r))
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
  local on = A.aceso == t.k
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
  local t = A.E.topo or 0
  if A.E.foco <= t then t = A.E.foco - 1 elseif A.E.foco > t + cabem then t = A.E.foco - cabem end
  A.E.topo = math.max(0, math.min(t, n - cabem))
  return A.E.topo
end

local function nome_botao(n)
  return L["b_" .. n] or n
end

-- ==== Controles cadastrados ================================================================

local function gravar()
  return dados.gravar("controles.json", json.codificar(A.controles))
end

-- ==== Telas ================================================================================

local T = {}
local ONDE = { tipo = "novo", marca = "novo", ligada = "novo", teste = "novo", nome = "novo", controle = "usar", todos = "usar" }
local parte, telas

-- A tela pelo nome. Ao mudar de parte, a anterior sai da memória antes de a outra entrar.
local function achar(nome)
  if ONDE[nome] ~= parte then
    parte, telas = ONDE[nome], nil
    collectgarbage()
    if parte then telas = pacote.codigo(parte .. ".lua")(A) end
  end
  return T[nome] or telas[nome]
end

local function ir_para(tela, foco)
  A.E.tela, A.E.foco, A.E.topo, A.aceso = tela, foco or 1, 0, nil
  ui.digitar(tela == "marca" or tela == "nome")
  local t = achar(tela)
  if t.abrir then t.abrir() end
  on_draw()
end

local function andar(t, n, passo)
  passo = passo or 1
  if t.tecla == "cima" and A.E.foco > passo then A.E.foco = A.E.foco - passo
  elseif t.tecla == "baixo" and A.E.foco + passo <= n then A.E.foco = A.E.foco + passo
  elseif t.tecla == "baixo" then return true
  else return false end
  on_draw()
  return true
end

local function avisar(cat, tit, msg)
  return ui.popup { categoria = cat, titulo = tit, mensagem = msg }
end

for n, f in pairs {
  codigo = codigo,
  perto = perto,
  modo_frio = modo_frio,
  enviar_codigo = enviar_codigo,
  apertar = apertar,
  primeiro = primeiro,
  abrir = abrir,
  cortar = cortar,
  escrever = escrever,
  com_atalho = com_atalho,
  seta = seta,
  imagem = imagem,
  titulo = titulo,
  tecla = tecla,
  rolagem = rolagem,
  topo = topo,
  nome_botao = nome_botao,
  gravar = gravar,
  ir_para = ir_para,
  andar = andar,
  avisar = avisar,
} do A[n] = f end

-- Início: os controles cadastrados e o Adicionar no fim
T.casa = {
  abrir = function() A.R = nil end,
  desenhar = function(y0, y1)
    titulo(L.controles)
    local n = #A.controles + 1
    local t = topo(n, 5)
    for l = 1, math.min(5, n) do
      local i, cy = t + l, 7 + 20 * l
      local c, f = A.controles[i], t + l == A.E.foco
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
    local n = #A.controles + 1
    if t.tecla == "esc" or t.tecla == "del" then return sys.fechar() end
    if t.tecla == "char" and t.char:lower() == L.at_adicionar then A.E.foco, t.tecla = n, "enter" end
    if t.tecla == "enter" and A.E.foco == n then
      if #A.controles >= 40 then return avisar("info", L.adicionar, L.cheio) end
      if not gravar() then return avisar("erro", L.sem_cartao_t, L.sem_cartao) end
      A.E.tipo = nil
      return ir_para("tipo")
    elseif t.tecla == "enter" then
      A.E.qual = A.E.foco
      if not achar("controle").preparar(A.E.qual) then return avisar("erro", A.controles[A.E.qual].nome, L.estragado) end
      return ir_para("controle")
    elseif t.tecla == "opcoes" and A.E.foco < n then
      A.E.qual = A.E.foco
      return ir_para("opcoes")
    end
    return andar(t, n)
  end,
}

-- Segurar o Enter num controle
T.opcoes = {
  desenhar = function(y0, y1)
    local c = A.controles[A.E.qual]
    titulo(c.nome)
    imagem(c.tipo, 48, 63, 60, y0, y1)
    for i, s in ipairs { L.renomear, L.excluir } do
      local y = 38 + 24 * (i - 1)
      com_atalho(s, 98, y, i == A.E.foco, i == 2 and ui.cor(ESCURO and "#FF7D7D" or "#BA0000") or nil, i == 1 and L.at_renomear or L.at_excluir)
      if i == A.E.foco then seta(98, y + 8) end
    end
  end,
  tecla = function(t)
    local ch = t.tecla == "char" and t.char:lower()
    if t.tecla == "esc" or t.tecla == "del" then return ir_para("casa", A.E.qual) end
    if ch == L.at_renomear or ch == L.at_excluir then A.E.foco, t.tecla = ch == L.at_renomear and 1 or 2, "enter" end
    if t.tecla ~= "enter" then return andar(t, 2) end
    local c = A.controles[A.E.qual]
    if A.E.foco == 1 then
      A.E.nome, A.E.novo = c.nome, false
      return ir_para("nome")
    end
    if ui.popup { categoria = "decisao", titulo = L.excluir, mensagem = L.excluir_q:gsub("%%s", (c.nome:gsub("%%", "%%%%"))), nao_vermelho = true } == "sim" then
      table.remove(A.controles, A.E.qual)
      gravar()
      dados.apagar("c" .. c.id .. ".bin")
      ir_para("casa", math.max(1, math.min(A.E.qual, #A.controles)))
    end
  end,
}

-- ==== Sistema ==============================================================================

function on_draw()
  local d = achar(A.E.tela).desenhar
  ui.quadro(function(y0, y1)
    ui.limpar()
    d(y0, y1)
  end)
end

local function carregar()
  local s = dados.ler("controles.json")
  A.controles = s and json.decodificar(s) or {}
end

function on_start()
  carregar()
end

function on_key(t)
  return achar(A.E.tela).tecla(t)
end

function on_tick()
  if A.aceso and sys.millis() >= A.apaga_em then
    local k = A.aceso
    A.aceso = nil
    if A.E.tela == "controle" and A.R and A.R.teclas then achar("controle").redesenhar(k) else on_draw() end
  end
end

function on_suspend()
  gravar()
  A.aceso = nil
  local c = (A.E.tela == "controle" or A.E.tela == "todos") and A.controles[A.E.qual]
  return A.E, c and c.nome or nil
end

function on_resume(estado)
  carregar()
  A.E = estado and (T[estado.tela] or ONDE[estado.tela]) and estado or A.E
  local usa = A.E.tela == "controle" or A.E.tela == "todos"
  if (usa or A.E.tela == "opcoes" or A.E.tela == "nome" and not A.E.novo) and not A.controles[A.E.qual or 0]
    or usa and not achar("controle").preparar(A.E.qual) then
    A.E = { tela = "casa", foco = 1 }
  end
  if A.E.tela == "marca" then achar("marca").abrir() end
  ui.digitar(A.E.tela == "marca" or A.E.tela == "nome")
end

function on_close()
  if #A.controles > 0 then gravar() end
end
