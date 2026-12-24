-- Cadastrar um controle, primeiro passo: o tipo do aparelho e a marca.
local A = ...
local cortar, escrever, seta, imagem, titulo, tecla = A.cortar, A.escrever, A.seta, A.imagem, A.titulo, A.tecla
local rolagem, topo, ir_para, andar, C, LINHA = A.rolagem, A.topo, A.ir_para, A.andar, A.C, A.LINHA

local TIPOS = { "tv", "ar", "vent", "box", "dvd", "proj" }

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
      A.alvo(cx - 24, cy - 18, 48, 36, i)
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
      A.alvo(8, y, 222, 16, t + l)
      escrever(cortar(marcas:match("[^\t]+", achadas[t + l]), 190, 12, f), 30, y, f)
      if f then seta(30, y + 8) end
    end
    if n == 0 then escrever(L.nao_achei, 30, 41, false, C.secundario) end
    rolagem(41, 60, n, 4, t)
    ui.linha(0, 104, 239, 104, LINHA)
    A.alvo(8, 105, 222, 15, n + 1)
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

return T
