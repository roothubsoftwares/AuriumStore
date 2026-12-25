-- Rádio Mundo: país, (estado,) cidade, rádio. As listas ficam em dados/, geradas por ferramentas/radios.py, que
-- explica o formato. A lista da tela fica na memória como texto, e cada linha só vira uma tabela na hora de
-- aparecer: 160 países em tabelas passavam dos 120 KB que o app pode usar. Quem toca é o sistema (radio.tocar):
-- a música continua com o app minimizado.

local C = ui.cores
local ESCURO = sys.tema() == "escuro"
local FAIXA = ui.cor(ESCURO and "#3D434A" or "#E6E6E6")
local LINHA = ui.cor(ESCURO and "#7B7D7B" or "#999999")
local TRILHO = ui.cor(ESCURO and "#525252" or "#C0C0C0")
local VERMELHO = ui.cor(ESCURO and "#FF7D7D" or "#BA0000")
local LINGUA = ({ pt = "pt", es = "es" })[sys.idioma()] or "en"
local CASA = { pt = "BR", es = "ES", en = "US" }  -- o país em foco na primeira vez

local CABEM, PASSO, TOPO, PE = 5, 16, 20, 102
local MAX_FAVORITAS = 60

-- tela: "paises", "estados", "cidades", "radios", "favoritas" ou "tocando"
local E = { tela = "paises", foco = 1, topo = 0 }
local texto, inicio = "", {}  -- a lista da tela: o arquivo e onde começa uma linha a cada 8
local total, antes_dela = 0, 0  -- quantos itens, e quantos vêm antes do arquivo (Favoritas)
local favoritas = {}  -- {nome, url, cidade}
local S = { estado = "parada", nivel = 0 }  -- o radio.estado() mais novo
local aviso, aviso_ate = nil, 0
local busca, busca_em = "", 0
local barras = { 0, 0, 0, 0 }
local na_tela = {}    -- o endereço da rádio de cada linha que está na tela

-- ==== Textos ===============================================================================

local function cortar(s, max, tam, neg)
  if ui.largura_texto(s, tam, neg) <= max then return s end
  while #s > 0 and ui.largura_texto(s .. "…", tam, neg) > max do
    s = s:sub(1, (utf8.offset(s, -1) or 1) - 1)
  end
  return s .. "…"
end

local function escrever(s, x, y, neg, cor, alinha, fundo)
  return ui.texto(x, y, s, { tamanho = 12, negrito = neg, cor = cor, alinha = alinha, fundo = fundo })
end

-- De À (C3 80) a ÿ (C3 BF), cada letra sem o acento
local PLANO = "aaaaaaaceeeeiiiidnooooo.ouuuuytsaaaaaaaceeeeiiiidnooooo.ouuuuyty"
local function plano(s)
  return (s:gsub("\xC3([\x80-\xBF])", function(c) return PLANO:sub(c:byte() - 127, c:byte() - 127) end):lower())
end

-- ==== Dados ================================================================================

-- Um pedaço do arquivo, uma linha por item, com os campos separados por TAB.
local function abrir_lista(arquivo, ini, tam)
  arquivo = "dados/" .. arquivo
  texto = pacote.ler(arquivo, ini or 0, tam or pacote.tamanho(arquivo)) or ""
  local p, n = 1, 0
  while p < #texto do
    if n % 8 == 0 then inicio[#inicio + 1] = p end
    n = n + 1
    p = (texto:find("\n", p, true) or #texto) + 1
  end
  total = n + antes_dela
end

-- Onde começa a linha n do arquivo
local function comeco(n)
  local p = inicio[(n - 1) // 8 + 1]
  for _ = 1, (n - 1) % 8 do p = texto:find("\n", p, true) + 1 end
  return p
end

local function favorita(url)
  for i, f in ipairs(favoritas) do if f.url == url then return i end end
end

local function plural(n, um, varios) return n .. " " .. (tonumber(n) == 1 and um or varios) end

local function carregar()
  texto, inicio, total, antes_dela, na_tela = "", {}, 0, 0, {}
  collectgarbage()
  if E.tela == "paises" then
    antes_dela = 1
    abrir_lista("paises_" .. LINGUA .. ".txt")
  elseif E.tela == "estados" then abrir_lista("estados_" .. LINGUA .. ".txt", E.pais.ini, E.pais.tam)
  elseif E.tela == "cidades" then abrir_lista("cidades_" .. LINGUA .. ".txt", (E.estado or E.pais).ini, (E.estado or E.pais).tam)
  elseif E.tela == "radios" then abrir_lista("radios.txt", E.cidade.ini, E.cidade.tam)
  else total = #favoritas end
  E.foco = math.max(1, math.min(E.foco, total))
end

-- O item i da lista: {nome, extra, ...}, ou nil
local function item(i)
  if i < 1 or i > total then return end
  if E.tela == "favoritas" then return favoritas[i] end
  if i <= antes_dela then
    return { nome = L.favoritas, extra = #favoritas > 0 and tostring(#favoritas) or "", favoritas = true }
  end
  local a, b, c, d, e = texto:match("^([^\t\n]*)\t([^\t\n]*)\t?([^\t\n]*)\t?([^\t\n]*)\t?([^\n]*)", comeco(i - antes_dela))
  if E.tela == "radios" then return { nome = a, url = "http://" .. b } end
  local extra = ""
  local direto = E.tela == "estados" and e == "R"  -- "Outras rádios": sem cidade para escolher
  if E.tela == "cidades" or direto then extra = plural(b, L.radio, L.radios)
  elseif b ~= "0" then extra = plural(b, L.cidade, L.cidades) end
  return { nome = a, extra = extra, ini = tonumber(c), tam = tonumber(d), direto = direto, estados = E.tela == "paises" and e:sub(-2) == "\tE" }
end

-- ==== Desenho ==============================================================================

local function alvo(...) if ui.alvo then ui.alvo(...) end end

local function seta(x, cy)
  for i, w in ipairs { 1, 2, 3, 4, 4, 3, 2, 1 } do ui.retangulo(x - 8, cy - 5 + i, w, 1, C.texto, true) end
end

local function coracao(x, y, cor)
  ui.pixels(x, y, 9, ".##...##.####.####" .. ("#"):rep(18) .. ".#######...#####.....###.......#....", { ["#"] = cor })
end

-- As barras do som: 4, de 2 px, com o pé em y
local function nivel(x, y, alt, cor, fundo)
  ui.retangulo(x, y - alt, 11, alt, fundo, true)
  for i = 1, 4 do
    local h = math.max(1, barras[i] * alt // 100)
    ui.retangulo(x + (i - 1) * 3, y - h, 2, h, cor, true)
  end
end

local ERROS = { wifi = "erro_wifi", memoria = "erro_memoria", servidor = "erro_servidor", formato = "erro_servidor" }
local function ligada() return S.estado == "tocando" or S.estado == "conectando" or S.estado == "pausada" end

-- A linha de baixo: um aviso, o que toca, ou a dica da tela
local function rodape()
  if E.tela == "tocando" then return end
  ui.retangulo(0, PE, 240, 18, FAIXA, true)
  local x, s, cor = 8, nil, C.texto
  if aviso then s = aviso
  elseif S.estado == "tocando" then
    x = 24
    nivel(8, PE + 14, 10, C.destaque, FAIXA)
    s = S.titulo ~= "" and S.titulo or S.nome
  elseif S.estado == "conectando" then s = L.conectando:format(S.nome)
  elseif S.estado == "pausada" then s = L.pausada
  elseif S.estado == "erro" then s, cor = L[ERROS[S.erro] or "erro_servidor"], VERMELHO
  elseif E.tela == "radios" or E.tela == "favoritas" then s = L.dica_radios
  else s = L.dica_letra end
  escrever(cortar(s, 234 - x, 12), x, PE + 1, false, cor, nil, FAIXA)
  if S.estado == "tocando" then alvo(0, PE, 240, 18, 30) end
end

local function linha(i)
  local k = i - E.topo - 1
  if k < 0 or k >= CABEM then return end
  local y = TOPO + k * PASSO
  ui.retangulo(0, y, 230, PASSO, C.fundo, true)
  local it = item(i)
  na_tela[k + 1] = it and it.url or false
  if not it then return end
  local foco, x, fim = i == E.foco, 14, 226
  if it.favoritas then coracao(14, y + 4, C.destaque); x = 28 end
  if it.url then
    if S.url == it.url and ligada() then nivel(215, y + 12, 9, C.destaque, C.fundo); fim = 210 end
    if E.tela ~= "favoritas" and favorita(it.url) then coracao(fim - 9, y + 4, C.destaque); fim = fim - 13 end
  elseif it.extra ~= "" then
    fim = fim - escrever(it.extra, fim, y, false, C.secundario, "direita") - 6
  end
  escrever(cortar(it.nome, fim - x, 12, foco), x, y, foco)
  if foco then seta(14, y + 7) end
  alvo(0, y, 230, PASSO, k + 1)
end

local function rolagem()
  if total <= CABEM then return end
  local h = CABEM * PASSO
  local a = math.max(8, h * CABEM // total)
  ui.retangulo(233, TOPO, 3, h, TRILHO, true, 1)
  ui.retangulo(233, TOPO + (h - a) * E.topo // (total - CABEM), 3, a, C.texto, true, 1)
end

local function linhas()
  for k = 1, CABEM do linha(E.topo + k) end
  if total == 0 then escrever(L.vazia, 120, 48, false, C.secundario, "centro") end
end

-- Põe o foco na tela. true = a lista rolou.
local function rolar()
  local t = E.topo
  if E.foco <= t then t = E.foco - 1 elseif E.foco > t + CABEM then t = E.foco - CABEM end
  t = math.max(0, math.min(t, total - CABEM))
  local mudou = t ~= E.topo
  E.topo = t
  return mudou
end

local function caminho()
  local s, extra = L.paises, nil
  local pais = E.pais and E.pais.nome .. (E.estado and "/" .. E.estado.nome or "")
  if E.tela == "estados" then s = E.pais.nome
  elseif E.tela == "cidades" then s = pais
  elseif E.tela == "radios" then
    s = pais .. "/" .. E.cidade.nome
    if ui.largura_texto(s, 12, true) > 230 then s = "…/" .. E.cidade.nome end
  elseif E.tela == "favoritas" then s = L.favoritas end
  if E.tela ~= "paises" then alvo(0, 0, 240, 15, "esc") end
  escrever(cortar(s, 230, 12, true), 4, 0, true)
  ui.linha(0, 15, 239, 15, LINHA)
end

-- Quebra o texto em até 'n' linhas
local function quebrar(s, max, tam, neg, n)
  local t, atual = {}, ""
  for p in s:gmatch("%S+") do
    local junto = atual == "" and p or atual .. " " .. p
    if atual ~= "" and ui.largura_texto(junto, tam, neg) > max and #t < n - 1 then
      t[#t + 1] = atual
      atual = p
    else atual = junto end
  end
  t[#t + 1] = cortar(atual, max, tam, neg)
  return t
end

local GRANDE_X, GRANDE_Y = 14, 98
local antes_grande = {}
local function barras_grandes(tudo)
  for i = 1, 24 do
    -- cada coluna segue uma das 4 barras, mais baixa nas pontas
    local meio = 1 - math.abs(i - 12.5) / 16
    local h = S.estado == "tocando" and math.max(2, math.floor(barras[(i * 7) % 4 + 1] * meio * 24 / 100)) or 2
    if tudo or h ~= antes_grande[i] then
      local x = GRANDE_X + (i - 1) * 9
      ui.retangulo(x, GRANDE_Y - 26, 6, 26 - h, C.fundo, true)
      ui.retangulo(x, GRANDE_Y - h, 6, h, C.destaque, true)
      antes_grande[i] = h
    end
  end
end

local function desenhar_tocando()
  ui.limpar()
  alvo(0, 0, 240, 60, "esc")
  local x = 14
  if favorita(S.url) then coracao(14, 6, C.destaque); x = 28 end
  if ui.largura_texto(S.nome, 18) <= 226 - x then ui.texto(x, 1, S.nome, { tamanho = 18 })
  else ui.texto(x, 4, cortar(S.nome, 226 - x, 14, true), { tamanho = 14, negrito = true }) end
  escrever(cortar(E.lugar or "", 212, 12), 14, 23, false, C.secundario)
  local s = S.titulo
  if S.estado == "conectando" then s = L.conectando_so
  elseif S.estado == "pausada" then s = L.pausada
  elseif S.estado == "erro" then s = L[ERROS[S.erro] or "erro_servidor"]
  elseif S.estado == "parada" then s = L.parada end
  for i, l in ipairs(quebrar(s or "", 212, 12, true, 2)) do
    escrever(l, 14, 40 + (i - 1) * 14, true, S.estado == "erro" and VERMELHO or C.texto)
  end
  barras_grandes(true)
  escrever(L.dica_tocando, 14, 102, false, C.secundario)
  escrever(aviso or (radio.volume() .. "%"), 226, 102, true, nil, "direita")
end

function on_draw()
  if E.tela == "tocando" then return desenhar_tocando() end
  ui.limpar()
  rolar()
  caminho()
  linhas()
  rolagem()
  rodape()
end

local function dizer(s)
  aviso, aviso_ate = s, sys.millis() + 1800
  if E.tela == "tocando" then desenhar_tocando() else rodape() end
end

-- ==== Ações ================================================================================

-- Cada tela lembra o lugar em que estava, para o Esc voltar a ele.
local function abrir(tela)
  E.volta = { tela = E.tela, foco = E.foco, topo = E.topo, volta = E.volta }
  E.tela, E.foco, E.topo = tela, 1, 0
  busca = ""
  if tela ~= "tocando" then carregar() end
  on_draw()
end

local function voltar()
  local v = E.volta
  if not v then
    if ligada() and ui.popup { categoria = "decisao", titulo = L.app, mensagem = L.sair } ~= "sim" then return end
    sys.fechar()
    return
  end
  E.tela, E.foco, E.topo, E.volta = v.tela, v.foco, v.topo, v.volta
  busca = ""
  carregar()
  on_draw()
end

local function ouvir(it)
  local lugar = it.cidade or (E.cidade.nome .. ", " .. E.pais.nome)
  if S.url == it.url and ligada() then return abrir("tocando") end
  E.lugar = lugar
  radio.tocar(it.url, it.nome)
  S = radio.estado()
  on_draw()
end

-- Espaço: para, ou volta a tocar a última
local function parar_ou_tocar()
  if ligada() then radio.parar()
  elseif S.url and S.url ~= "" then radio.tocar(S.url, S.nome)
  else return end
  S = radio.estado()
  on_draw()
end

local function favoritar()
  local it = item(E.foco)
  if E.tela == "tocando" then it = { nome = S.nome, url = S.url, cidade = E.lugar } end
  if not it or not it.url or it.url == "" then return end
  local i = favorita(it.url)
  if i then table.remove(favoritas, i)
  elseif #favoritas >= MAX_FAVORITAS then return dizer(L.cheias)
  else favoritas[#favoritas + 1] = { nome = it.nome, url = it.url, cidade = it.cidade or (E.cidade.nome .. ", " .. E.pais.nome) } end
  dados.gravar("favoritas.json", json.codificar(favoritas))
  if E.tela == "favoritas" then carregar() end
  on_draw()
  dizer(i and L.tirou or L.pos)
end

local function andar(d)
  local antes = E.foco
  E.foco = math.max(1, math.min(E.foco + d, total))
  if E.foco == antes then return end
  if rolar() then
    linhas()
    rolagem()
  else linha(antes); linha(E.foco) end
end

-- Digitar pula para o primeiro nome que começa assim ("s", "sa", "sao"...)
local function pular(c)
  local agora = sys.millis()
  if agora - busca_em > 1500 then busca = "" end
  busca, busca_em = busca .. plano(c), agora
  for tentativa = 1, 2 do
    local p, i = 1, antes_dela
    while p < #texto do
      i = i + 1
      if plano(texto:sub(p, p + 2 * #busca)):sub(1, #busca) == busca then
        dizer(busca:upper() .. "…")
        return andar(i - E.foco)
      end
      p = (texto:find("\n", p, true) or #texto) + 1
    end
    busca = plano(c)
  end
  dizer(L.nada:format(c:upper()))
end

local function enter()
  local it = item(E.foco)
  if not it then return end
  if it.favoritas then abrir("favoritas")
  elseif E.tela == "paises" then
    E.pais, E.estado = { nome = it.nome, ini = it.ini, tam = it.tam }, nil
    abrir(it.estados and "estados" or "cidades")
  elseif E.tela == "estados" and not it.direto then
    E.estado = { nome = it.nome, ini = it.ini, tam = it.tam }
    abrir("cidades")
  elseif E.tela == "cidades" or it.direto then
    if it.direto then E.estado = nil end
    E.cidade = { nome = it.nome, ini = it.ini, tam = it.tam }
    abrir("radios")
  else ouvir(it) end
end

local function volume(d)
  dizer(L.volume:format(radio.volume(radio.volume() + d)))
end

function on_key(t)
  local k, c = t.tecla, t.char
  if t.ctrl or t.alt then return end
  if k == "clique" then
    if t.direito then voltar()
    elseif t.alvo == 30 then abrir("tocando")
    elseif E.topo + t.alvo <= total then andar(E.topo + t.alvo - E.foco); enter() end
    return
  end
  if k == "espaco" then
    if busca ~= "" and sys.millis() - busca_em < 1500 then return pular(" ") end  -- "nova zel..."
    parar_ou_tocar()
  elseif k == "char" and (c == "-" or c == "_") then volume(-10)
  elseif k == "char" and (c == "=" or c == "+") then volume(10)
  elseif E.tela == "tocando" then
    if k == "cima" then volume(10); return true
    elseif k == "baixo" then volume(-10)
    elseif k == "esc" or k == "del" or k == "esquerda" or k == "enter" then voltar()
    elseif c and c:lower() == "f" then favoritar() end
  elseif k == "cima" then
    if E.foco > 1 then andar(-1); return true end
  elseif k == "baixo" then andar(1)
  elseif k == "enter" or k == "direita" then if not t.repetida then enter() end
  elseif k == "del" and E.tela == "favoritas" then favoritar()
  elseif k == "esc" or k == "del" or k == "esquerda" then
    if k ~= "esquerda" or E.volta then voltar() end
  elseif c and (E.tela == "radios" or E.tela == "favoritas") then
    c = c:lower()
    if c == "f" then favoritar() elseif c == "t" and ligada() then abrir("tocando") end
  elseif c and c:match("%a") then pular(c) end
end

function on_tick(ms)
  if aviso and ms > aviso_ate then
    aviso = nil
    if E.tela == "tocando" then desenhar_tocando() else rodape() end
  end
  local antes = S
  local novo = radio.estado()
  if novo.url == "" then novo.url, novo.nome = antes.url or "", antes.nome or "" end
  S = novo
  for i = 1, 4 do
    local quer = S.estado == "tocando" and math.min(100, S.nivel * math.random(35, 125) // 100) or 0
    barras[i] = quer > barras[i] and quer or math.max(quer, barras[i] - 18)
  end
  if S.estado ~= antes.estado or S.titulo ~= antes.titulo or S.url ~= antes.url then
    if E.tela == "tocando" then return desenhar_tocando() end
    linhas()
    rodape()
  elseif S.estado == "tocando" then
    if E.tela == "tocando" then barras_grandes(false)
    else
      if not aviso then nivel(8, PE + 14, 10, C.destaque, FAIXA) end
      for k = 1, CABEM do
        if na_tela[k] == S.url then nivel(215, TOPO + (k - 1) * PASSO + 12, 9, C.destaque, C.fundo) end
      end
    end
  end
end

-- ==== Ciclo de vida ========================================================================

local function comecar()
  local f = dados.ler("favoritas.json")
  favoritas = f and json.decodificar(f) or {}
  S = radio.estado()
end

collectgarbage("incremental", 110, 200)  -- limpa sempre: a rádio precisa da memória

function on_start()
  comecar()
  carregar()
  local p = texto:find("\t" .. CASA[LINGUA] .. "%f[\t\n]") or 1
  E.foco = antes_dela + 1
  for _ in texto:sub(1, p):gmatch("\n") do E.foco = E.foco + 1 end
  E.topo = E.foco - 3
end

function on_resume(e)
  comecar()
  -- Os lugares das listas mudam com o idioma: volta ao começo.
  if e.lingua ~= LINGUA or not e.tela then return on_start() end
  E = e
  if S.url == "" and e.url then S.url, S.nome = e.url, e.nome end
  if E.tela ~= "tocando" then carregar() end
end

function on_suspend()
  E.lingua, E.url, E.nome = LINGUA, S.url, S.nome
  return E, ligada() and L.resumo:format(S.nome) or nil
end
