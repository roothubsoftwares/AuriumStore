-- Cadastrar um controle, segundo passo: mandar os códigos até o aparelho responder.
local A = ...
local cortar, escrever, com_atalho, seta, imagem, titulo = A.cortar, A.escrever, A.com_atalho, A.seta, A.imagem, A.titulo
local tecla, ir_para, andar, avisar, C, LINHA = A.tecla, A.ir_para, A.andar, A.avisar, A.C, A.LINHA
local TRILHO = A.TRILHO
A.sinal = A.sinal or A.programa("sinal")
local S = A.sinal
local abrir, codigo, perto, modo_frio, enviar_codigo, apertar = S.abrir, S.codigo, S.perto, S.modo_frio, S.enviar_codigo, S.apertar
local primeiro = S.primeiro
local NADA = 0xFFFF

local function nome_botao(n)
  return L["b_" .. n] or n
end

-- O botão que cada teste aperta. Os mesmos de LIGADO e SEGUNDO em codigos_ir.py.
local DESLIGADO = { "power", "on" }
local LIGADO = { tv = { "vol+", "mute" }, ar = { "temp+", "temp-", "mode" }, vent = { "speed", "speed+", "osc" },
  box = { "menu", "home", "ok" }, dvd = { "eject", "play", "menu" }, proj = { "menu", "source" } }
local SEGUNDO = { tv = "mute", box = "ok", dvd = "play", proj = "up", vent = "timer", ar = "mode" }

local T = {}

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

return T
