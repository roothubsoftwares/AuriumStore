-- Ler um controle e mandar os códigos dele. O formato está em ferramentas/codigos_ir.py.
local NADA = 0xFFFF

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

return {
  abrir = abrir, codigo = codigo, perto = perto, modo_frio = modo_frio,
  enviar_codigo = enviar_codigo, apertar = apertar, primeiro = primeiro,
}
