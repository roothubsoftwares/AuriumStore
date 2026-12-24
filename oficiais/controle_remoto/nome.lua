-- O nome do controle: o último passo de cadastrar, e também o Renomear.
local A = ...
local escrever, seta, imagem, titulo, tecla, gravar = A.escrever, A.seta, A.imagem, A.titulo, A.tecla, A.gravar
local ir_para, avisar, C = A.ir_para, A.avisar, A.C

local T = {}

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
    A.alvo(230 - lw - 4, 94, lw + 8, 20, 2)
    A.alvo(vx - 4, 94, 226 - lw - vx, 20, 3)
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
