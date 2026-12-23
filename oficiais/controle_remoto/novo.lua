-- Cadastrar um controle: tipo, marca, teste e nome (o nome também serve ao Renomear).
local A = ...
local codigo, perto, modo_frio, enviar_codigo, apertar, primeiro = A.codigo, A.perto, A.modo_frio, A.enviar_codigo, A.apertar, A.primeiro
local abrir, cortar, escrever, com_atalho, seta, imagem = A.abrir, A.cortar, A.escrever, A.com_atalho, A.seta, A.imagem
local titulo, tecla, rolagem, topo, nome_botao, gravar = A.titulo, A.tecla, A.rolagem, A.topo, A.nome_botao, A.gravar
local ir_para, andar, avisar, C, LINHA, TRILHO = A.ir_para, A.andar, A.avisar, A.C, A.LINHA, A.TRILHO
local NADA = A.NADA

local TIPOS = { "tv", "ar", "vent", "box", "dvd", "proj" }

-- O botão que cada teste aperta. Os mesmos de LIGADO e SEGUNDO em codigos_ir.py.
local DESLIGADO = { "power", "on" }
local LIGADO = { tv = { "vol+", "mute" }, ar = { "temp+", "temp-", "mode" }, vent = { "speed", "speed+", "osc" },
  box = { "menu", "home", "ok" }, dvd = { "eject", "play", "menu" }, proj = { "menu", "source" } }
local SEGUNDO = { tv = "mute", box = "ok", dvd = "play", proj = "up", vent = "timer", ar = "mode" }

-- Na tela da marca: o índice de marcas do tipo e onde começa a linha de cada uma achada
local marcas
local achadas = {}

local T = {}

T.tipo = {
  abrir = function()
    for i, t in ipairs(TIPOS) do if t == A.E.tipo then A.E.foco = i end end
  end,
  desenhar = function(y0, y1)
    titulo(L.que_aparelho)
    for i, t in ipairs(TIPOS) do
      local cx, cy = 44 + 76 * ((i - 1) % 3), 39 + 42 * ((i - 1) // 3)
      imagem(t, cx, cy, 30, y0, y1)
      if i == A.E.foco then
        seta(cx - 15, cy)
        escrever(L["t_" .. t], 120, 102, true, nil, "centro")
      end
    end
  end,
  tecla = function(t)
    if t.tecla == "esc" or t.tecla == "del" then return ir_para("casa", #A.controles + 1) end
    if t.tecla == "enter" then
      A.E.tipo, A.E.busca = TIPOS[A.E.foco], ""
      return ir_para("marca")
    end
    local d = t.tecla == "direita" and 1 or t.tecla == "esquerda" and -1
    if d and A.E.foco + d >= 1 and A.E.foco + d <= 6 then
      A.E.foco = A.E.foco + d
      return on_draw()
    end
    return andar(t, 6, 3)
  end,
}

-- As marcas que combinam com o texto: primeiro as que começam por ele
local function filtrar()
  local b = A.E.busca:lower()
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
    marcas = pacote.ler("codigos/" .. A.E.tipo .. ".txt") or "*\t0\t0\n"
    filtrar()
  end,
  desenhar = function()
    titulo(L["t_" .. A.E.tipo] .. ": " .. L.qual_marca)
    ui.circulo(15, 26, 4, C.texto, false)
    ui.linha(18, 29, 21, 32, C.texto)
    ui.retangulo(30, 19, 198, 18, C.branco, true)
    ui.retangulo(30, 19, 198, 18, C.destaque, false)
    local w = escrever(A.E.busca, 35, 20, false, C.preto)
    ui.retangulo(36 + w, 22, 1, 12, C.preto, true)
    if A.E.busca == "" then escrever(L.digite, 41, 20, false, LINHA) end
    local n = #achadas
    local t = 0
    if A.E.foco <= n then t = topo(n, 4) else t = math.min(A.E.topo or 0, math.max(0, n - 4)) end
    for l = 1, math.min(4, n) do
      local y, f = 25 + 16 * l, t + l == A.E.foco
      escrever(cortar(marcas:match("[^\t]+", achadas[t + l]), 190, 12, f), 30, y, f)
      if f then seta(30, y + 8) end
    end
    if n == 0 then escrever(L.nao_achei, 30, 41, false, C.secundario) end
    rolagem(41, 60, n, 4, t)
    ui.linha(0, 104, 239, 104, LINHA)
    escrever(L.nao_sei, 30, 105, A.E.foco == n + 1)
    if A.E.foco == n + 1 then seta(30, 113) end
  end,
  tecla = function(t)
    local n = #achadas
    if t.tecla == "esc" then return ir_para("tipo") end
    if t.tecla == "tab" then
      A.E.foco = A.E.foco > n and 1 or n + 1
      on_draw()
      return true
    end
    if t.tecla == "enter" then
      A.E.marca, A.E.moff, A.E.mtam = marcas:match("([^\t]+)\t(%d+)\t(%d+)", A.E.foco > n and 1 or achadas[A.E.foco])
      return ir_para("ligada")
    end
    local b = A.E.busca
    if t.tecla == "del" then
      if b == "" then return ir_para("tipo") end
      b = b:sub(1, -2)
    elseif t.tecla == "espaco" then b = b .. " "
    elseif t.tecla == "char" and t.char:byte() < 128 and #b < 20 then b = b .. t.char
    else return andar(t, n + 1) end
    A.E.busca, A.E.foco, A.E.topo = b, 1, 0
    filtrar()
    on_draw()
  end,
}

local function nome_aparelho()
  return A.E.marca == "*" and L["t_" .. A.E.tipo] or L["t_" .. A.E.tipo] .. " " .. A.E.marca
end

-- O teste i da lista (k = "d" desligado, "l" ligado) e quantos há
local function teste(k, i)
  local bloco = pacote.ler("codigos/" .. A.E.tipo .. ".bin", tonumber(A.E.moff), tonumber(A.E.mtam)) or "\n\n"
  local linha = bloco:match(k == "d" and "^([^\n]*)" or "^[^\n]*\n([^\n]*)")
  local n, achado = 0, nil
  for g in linha:gmatch("[^;]+") do
    n = n + 1
    if n == i then achado = g end
  end
  return achado, n
end

T.ligada = {
  abrir = function() marcas, achadas = nil, {} end,  -- a lista de marcas não serve mais
  desenhar = function(y0, y1)
    titulo(nome_aparelho())
    imagem(A.E.tipo, 48, 63, 60, y0, y1)
    escrever(L["ligado_" .. A.E.tipo], 98, 24, true)
    for i, k in ipairs { "desligada", "ligada" } do
      local y, f = 15 + 32 * i, i == A.E.foco
      com_atalho(L[k .. "_" .. A.E.tipo] or L[k], 98, y, f, nil, L["at_" .. k])
      escrever(i == 1 and L.vou_ligar or L["vou_" .. A.E.tipo], 98, y + 13, false, C.secundario)
      if f then seta(98, y + 8) end
    end
  end,
  tecla = function(t)
    if t.tecla == "esc" or t.tecla == "del" then return ir_para("marca") end
    local ch = t.tecla == "char" and t.char:lower()
    if ch == L.at_desligada or ch == L.at_ligada then A.E.foco, t.tecla = ch == L.at_desligada and 1 or 2, "enter" end
    if t.tecla ~= "enter" then return andar(t, 2) end
    A.E.k = A.E.foco == 1 and "d" or "l"
    local _, n = teste(A.E.k, 1)
    if n == 0 then return avisar("info", nome_aparelho(), A.E.k == "d" and L.so_ligado or L.so_desligado) end
    A.E.n, A.E.i, A.E.rodada, A.E.grupo, A.E.botao = n, 0, 1, nil, nil
    return ir_para("teste")
  end,
}

-- Manda o código do teste i e guarda qual controle foi
local function testar(i)
  local g
  if A.E.rodada == 1 then
    g = teste(A.E.k, i)
    A.E.atual = g
  else
    local n = 0
    for a, b in A.E.grupo:gmatch("(%d+),(%d+)") do
      n = n + 1
      if n == i then g = a .. "," .. b end
    end
  end
  local a, b = g:match("^(%d+),(%d+)")
  A.E.pos, A.E.tam, A.E.i = tonumber(a), tonumber(b), i
  A.R = nil  -- solta o anterior antes de ler o próximo
  local arq, pos, tam = "codigos/" .. A.E.tipo .. ".bin", A.E.pos, A.E.tam
  A.R = abrir(function(p, n) return pacote.ler(arq, pos + p - 1, math.min(n, tam - p + 1)) end)
  if A.R.ar then
    local quer = A.E.k == "d" and 23 or 18
    if A.R.t0 > 45 then quer = A.E.k == "d" and 73 or 64 end
    local m, v, o, t = perto(A.R, modo_frio(A.R), 0, 0, quer)
    A.E.botao = A.E.k == "d" and L.b_power or t .. " °" .. (A.R.t0 > 45 and "F" or "C")
    on_draw()
    enviar_codigo(A.R, A.E.k == "d" and A.R.liga ~= NADA and A.R.liga or codigo(A.R, m, v, o, t))
  else
    local lig = LIGADO[A.E.tipo]
    local b1 = primeiro(A.R, A.E.k == "d" and DESLIGADO or lig)
    local b2 = A.E.k == "d" and primeiro(A.R, lig) or A.R.por[SEGUNDO[A.E.tipo]] and SEGUNDO[A.E.tipo]
    local b3 = A.E.rodada == 1 and b1 or b2 or b1
    A.E.botao = nome_botao(b3)
    on_draw()
    apertar(A.R, b3)
  end
  A.aceso, A.apaga_em = "ondas", sys.millis() + 250
  on_draw()
end

local function funcionou()
  if A.E.i == 0 then return end
  if A.E.rodada == 1 then
    local _, n = A.E.atual:gsub("%d+,%d+", "")
    if n > 1 then  -- vários controles têm esse código: outro botão separa um do outro
      A.E.rodada, A.E.grupo, A.E.n, A.E.i, A.E.botao = 2, A.E.atual, n, 0, nil
      return ir_para("teste")
    end
  end
  A.E.nome, A.E.novo = nome_aparelho(), true
  if ui.largura_texto(A.E.nome, 12) > 118 then A.E.nome = A.E.marca end
  return ir_para("nome")
end

T.teste = {
  desenhar = function(y0, y1)
    titulo(A.E.rodada == 1 and L["aponte_" .. A.E.tipo] or L.mais_um)
    imagem("ctl", 26, 49, 46, y0, y1)
    for r = 1, 3 do  -- as ondas do infravermelho
      local x, h, cor = 41 + 8 * r, 2 + 4 * r, A.aceso == "ondas" and C.destaque or TRILHO
      for k = 0, 2 do
        ui.linha(x + k, 49 - h, x + 4 + k, 49, cor)
        ui.linha(x + 4 + k, 49, x + k, 49 + h, cor)
      end
    end
    imagem(A.E.tipo, 106, 49, 60, y0, y1)
    local w = ui.texto(164, 24, tostring(A.E.i), { tamanho = 18 })
    escrever(L.de .. " " .. A.E.n, 168 + w, 30, false, C.secundario)
    ui.retangulo(164, 53, 64, 4, TRILHO, true, 2)
    if A.E.i > 0 then ui.retangulo(164, 53, math.max(4, 64 * A.E.i // A.E.n), 4, C.destaque, true, 2) end
    if A.E.botao then escrever(cortar(A.E.botao, 70, 12), 164, 61) end
    ui.linha(0, 79, 239, 79, LINHA)
    tecla { k = "enter", s = "Enter", x = 8, y = 84, w = 38 }
    escrever(A.E.i == 0 and L.mandar or L.proximo, 52, 85)
    if A.E.i > 1 then
      tecla { k = "esquerda", x = 8, y = 101, w = 38 }
      escrever(L.anterior, 52, 102)
    end
    if A.E.i > 0 then
      local lw = ui.largura_texto(L.funcionou, 12, true)
      ui.retangulo(222 - lw, 89, lw + 10, 20, C.destaque, true, 3)
      com_atalho(L.funcionou, 227 - lw, 92, true, C.branco, L.at_funcionou)
    end
  end,
  tecla = function(t)
    if t.tecla == "esc" or t.tecla == "del" then
      if A.E.rodada == 2 then
        A.E.rodada, A.E.i, A.E.botao = 1, 0, nil
        _, A.E.n = teste(A.E.k, 1)
        return ir_para("teste")
      end
      return ir_para("ligada", A.E.k == "d" and 1 or 2)
    elseif t.tecla == "enter" then
      if A.E.i < A.E.n then return testar(A.E.i + 1) end
      if A.E.rodada == 2 then
        if ui.popup { categoria = "decisao", titulo = L.acabou_t, mensagem = L.usar_primeiro } == "sim" then
          A.E.pos, A.E.tam = A.E.grupo:match("^(%d+),(%d+)")
          A.E.pos, A.E.tam = tonumber(A.E.pos), tonumber(A.E.tam)
          return funcionou()
        end
      else
        avisar("info", L.acabou_t, A.E.marca == "*" and L.acabou_todas or L.acabou)
      end
      A.E.i, A.E.botao = 0, nil
      return on_draw()
    elseif t.tecla == "esquerda" and A.E.i > 1 then
      return testar(A.E.i - 1)
    elseif t.tecla == "char" and t.char:lower() == L.at_funcionou then
      return funcionou()
    end
  end,
}

local function voltar_do_nome()
  if A.E.novo then return ir_para("teste") end
  return ir_para("opcoes")
end

local function salvar()
  local nome = A.E.nome:match("^%s*(.-)%s*$")
  if nome == "" then return end
  if not A.E.novo then
    A.controles[A.E.qual].nome = nome
    if not gravar() then avisar("erro", L.sem_cartao_t, L.sem_cartao) end
    return ir_para("casa", A.E.qual)
  end
  local id = 1
  for _, c in ipairs(A.controles) do id = math.max(id, c.id + 1) end
  A.R = nil
  if not pacote.copiar("codigos/" .. A.E.tipo .. ".bin", A.E.pos, A.E.tam, "c" .. id .. ".bin") then return avisar("erro", L.sem_cartao_t, L.sem_cartao) end
  -- O aparelho acabou de responder ao teste: está ligado
  A.controles[#A.controles + 1] = { id = id, tipo = A.E.tipo, nome = nome, ligado = true }
  if not gravar() then
    A.controles[#A.controles] = nil
    dados.apagar("c" .. id .. ".bin")
    return avisar("erro", L.sem_cartao_t, L.sem_cartao)
  end
  return ir_para("casa", #A.controles)
end

T.nome = {
  desenhar = function(y0, y1)
    titulo(A.E.novo and L.pronto or L.renomear)
    imagem(A.E.novo and A.E.tipo or A.controles[A.E.qual].tipo, 48, 63, 60, y0, y1)
    escrever(L.nome_controle, 98, 31)
    ui.retangulo(98, 49, 130, 22, C.branco, true)
    ui.retangulo(98, 49, 130, 22, C.destaque, false)
    local w = escrever(A.E.nome, 103, 53, false, C.preto)
    if A.E.foco == 1 then ui.retangulo(104 + w, 54, 1, 12, C.preto, true) end
    local lw = ui.largura_texto(L.salvar, 12, true)
    local vx = 230 - lw - 18 - ui.largura_texto(L.voltar, 12, true)
    escrever(L.salvar, 230 - lw, 97, true, C.destaque)
    escrever(L.voltar, vx, 97, true)
    if A.E.foco == 1 then seta(98, 60) else seta(A.E.foco == 2 and 230 - lw or vx, 105) end
  end,
  tecla = function(t)
    if t.tecla == "esc" then return voltar_do_nome() end
    if t.tecla == "enter" then
      if A.E.foco == 3 then return voltar_do_nome() end
      return salvar()
    end
    if t.tecla == "tab" then A.E.foco = A.E.foco % 3 + 1
    elseif t.tecla == "baixo" then A.E.foco = A.E.foco == 1 and 2 or A.E.foco
    elseif t.tecla == "cima" and A.E.foco > 1 then A.E.foco = 1
    elseif t.tecla == "esquerda" and A.E.foco == 2 then A.E.foco = 3
    elseif t.tecla == "direita" and A.E.foco == 3 then A.E.foco = 2
    elseif t.tecla == "del" then
      A.E.foco = 1
      if A.E.nome ~= "" then A.E.nome = A.E.nome:sub(1, utf8.offset(A.E.nome, -1) - 1) end
    elseif t.tecla == "char" or t.tecla == "espaco" then
      A.E.foco = 1
      local s = A.E.nome .. (t.tecla == "espaco" and " " or t.char)
      if ui.largura_texto(s, 12) <= 118 then A.E.nome = s end
    else return end
    on_draw()
    return true
  end,
}

return T
