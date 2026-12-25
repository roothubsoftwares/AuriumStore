# Aurium Store

A loja de apps do [**Aurium OS**](https://github.com/roothubsoftwares/Aurium), o sistema operacional para o M5Stack Cardputer. Ela já vem no aparelho: você escolhe um app, ele baixa pelo Wi-Fi e abre numa janela, sem apagar o que já está lá.

Todos os apps são gratuitos, funcionam sem internet depois de instalados (menos o Rádio Mundo, que toca rádios ao vivo) e têm o código aberto aqui.

> **Fase de testes.** O Aurium OS ainda não tem uma versão pronta para baixar, e os pacotes são assinados com uma chave de teste. Os apps são testados no Cardputer clássico; no Cardputer-Adv, ainda não.

## Os apps

| | App | O que faz |
|:---:|---|---|
| <img src="oficiais/controle_remoto/loja/1.png" width="240" alt="Controle remoto"> | **Controle remoto** | Controla TV, ar-condicionado, ventilador, box, DVD e projetor pelo infravermelho. Traz os códigos de centenas de marcas. Precisa de um cartão SD |
| <img src="oficiais/radio_mundo/loja/1.png" width="240" alt="Rádio Mundo"> | **Rádio Mundo** | Mais de 5.600 rádios ao vivo de 160 países, por país, estado e cidade. Continua tocando com outros apps abertos. Precisa de Wi-Fi e do Aurium 0.0.14 |
| <img src="oficiais/raptor/loja/2.png" width="240" alt="Raptor"> | **Raptor** | Suba o rio com um caça, atire e não fique sem combustível |
| <img src="oficiais/formula_gt/loja/2.png" width="240" alt="Fórmula GT"> | **Fórmula GT** | Ultrapasse todos antes de o tempo acabar, com sol, neve, noite e neblina |
| <img src="oficiais/encaixe/loja/2.png" width="240" alt="Encaixe"> | **Encaixe** | Gire as peças de vidro e complete as linhas |
| <img src="oficiais/faxina/loja/2.png" width="240" alt="Faxina"> | **Faxina** | Um robô aspirador contra os gatos da casa |
| <img src="oficiais/pipoca/loja/2.png" width="240" alt="Pipoca"> | **Pipoca** | Estoure pipoca e limpe a despensa dos bichos |
| <img src="oficiais/dado/loja/1.png" width="240" alt="Dado"> | **Dado** | Joga de 1 a 3 dados de seis faces |

## Instalar um app

**Pelo Cardputer** (o caminho normal):

1. Conecte o Wi-Fi (**Opt + W**) e abra a **Loja**.
2. Escolha o app e aperte **Instalar**.
3. Escolha onde: a memória interna ou o cartão SD.

**Pelo computador:** o [Aurium Remote](https://github.com/roothubsoftwares/AuriumRemote) mostra a loja no Windows e instala pelo cabo USB ou pela rede. O Cardputer pergunta antes de aceitar.

**Pelo cartão SD:** baixe o arquivo `.aup` nos [Releases](https://github.com/roothubsoftwares/AuriumStore/releases), copie para a pasta `instalar` do cartão e abra o **Instalador de pacotes** no Cardputer.

Nos três casos é preciso uma conta de administrador. O aparelho confere a assinatura do pacote e recusa o que foi alterado.

Ainda não tem o Aurium? Comece por [Instalar o Aurium OS](https://github.com/roothubsoftwares/Aurium/blob/main/docs/INSTALAR.md).

## Criar um app

O guia [Criar apps](https://github.com/roothubsoftwares/Aurium/blob/main/docs/CRIAR-APPS.md) vai do primeiro app em Lua até como pedir para uma IA escrever o seu. Os apps daqui servem de exemplo: o código é MIT.

### Criar um pacote

O `.aup` é o app num arquivo só. Para gerar um, é preciso o Python 3.12 ou mais novo:

```powershell
git clone https://github.com/roothubsoftwares/AuriumStore.git
cd AuriumStore
pip install -r requirements.txt
python ferramentas/loja.py validar oficiais/dado
python ferramentas/loja.py empacotar oficiais/dado
```

Troque `oficiais/dado` pela pasta do seu app. Além do código, a ferramenta exige um ícone de 144×144 e a pasta `loja/`, com o texto e as fotos da tela; as regras estão no [formato do pacote](docs/FORMATO.md). O arquivo sai em `saida/pacotes/`, **sem assinatura**: para instalar, ligue o modo desenvolvedor no Cardputer.

### Publicar o seu app na loja

Apps de outras pessoas ainda não estão abertos. O plano está em [`terceiros/README.md`](terceiros/README.md).

## Pastas

| Pasta | Conteúdo |
|---|---|
| `oficiais/` | código dos apps, uma pasta por app |
| `terceiros/` | as regras previstas para apps de outras pessoas |
| `catalogo/` | o catálogo assinado que o aparelho lê, com ícones e fotos |
| `ferramentas/` | `loja.py`, que confere, empacota e assina, e os testes |
| `docs/` | [formato do pacote e do catálogo](docs/FORMATO.md) |

Os pacotes prontos ficam nos [Releases](https://github.com/roothubsoftwares/AuriumStore/releases), não no git.

<details>
<summary><b>Publicar uma versão (mantenedor)</b></summary>

1. Aumentar a `versao` no `manifest.json` do app. A ferramenta recusa um pacote que mudou sem mudar de versão.
2. Gerar e assinar tudo: `python ferramentas/loja.py catalogo --chave <chave.pem>`. A chave fica fora deste repositório.
3. Criar o release `<id>-<versao>` com o `.aup` de `saida/pacotes/`.
4. Só depois, copiar `saida/catalogo/` para `catalogo/` e fazer o push, para o catálogo nunca apontar para um arquivo que não existe.

</details>

## Licença

MIT, para a ferramenta e os apps oficiais. Ver [`LICENSE`](LICENSE). Os códigos de infravermelho têm licença própria: [`LICENCAS.txt`](oficiais/controle_remoto/codigos/LICENCAS.txt).
