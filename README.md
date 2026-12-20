[README.md](https://github.com/user-attachments/files/36602129/README.md)
# Wartank-Mult-Contas

Bot automático **multi-contas** para [wartank-pt.net](https://wartank-pt.net), em Bash + curl.

Funciona em **Linux**, **WSL (Windows)** e **Termux (Android)**.

Automatiza: batalhas, missões, PvP, PvE, guerra, disputa, escolta, base, divisão, Assault (abrigo), batalha de divisões, Squad Battle, doações ao HQ e moedas de coleção.

---

## Índice

- [Requisitos](#requisitos)
- [Instalação](#instalação)
- [Uso rápido](#uso-rápido)
- [Painel](#painel)
- [Pastas](#pastas)
- [Módulos](#módulos)
- [Configuração](#configuração)
- [Prioridade do ciclo](#prioridade-do-ciclo)
- [Logs](#logs)
- [Actualizar](#actualizar)
- [Avisos](#avisos)

---

## Requisitos

- `bash`, `curl`, `grep`, `sed`, `awk`, `base64`
- Internet estável
- Conta(s) em wartank-pt.net

**Debian / Ubuntu / WSL**

```bash
sudo apt update && sudo apt install -y curl
```

**Termux**

```bash
pkg install curl
```

---

## Instalação

```bash
git clone https://github.com/ramalhotimoteo1-oss/Wartank-Mult-Contas.git
cd Wartank-Mult-Contas
chmod +x *.sh
```

### Adicionar contas

```bash
./setup.sh
```

Ou pelo painel (opção **9**):

```bash
./painel.sh
```

Credenciais em `~/.wartank/accounts.conf` (chmod 600).  
Cada conta: `~/.wartank/accounts/NOME/`.

---

## Uso rápido

**Iniciar todas**

```bash
./play.sh
```

**Iniciar uma**

```bash
./play.sh "NomeDaConta"
```

**Parar todas**

```bash
./stop.sh
```

**Parar uma**

```bash
./stop.sh "NomeDaConta"
```

**Intervalo entre arranques (ex.: 30 s)**

```bash
WT_STAGGER=30 ./play.sh
```

---

## Painel

Menu interactivo (recomendado no dia a dia):

```bash
./painel.sh
```

| Comando | Função |
|:--------|:-------|
| `./painel.sh` | Menu |
| `./painel.sh status` | Quadro uma vez |
| `./painel.sh watch` | Refresh automático |
| `./painel.sh start` | Inicia todas |
| `./painel.sh stop` | Para todas |
| `./painel.sh restart` | Reinicia todas |
| `./painel.sh start NOME` | Inicia uma |
| `./painel.sh stop NOME` | Para uma |
| `./painel.sh log NOME` | Últimas linhas do log |
| `./painel.sh follow NOME` | Log em tempo real |
| `./painel.sh detalhe` | Quadro com fuel / XP / uptime |

**Quadro principal:** Nome · Patente · Potência · Nível · Divisão

Dados vêm do hangar (`~/.wartank/status/NOME.info`), actualizados a cada ciclo.

**Ícones de patente** (se existir `icones.sh`):

```bash
export WT_PAINEL_ICON=arte
./painel.sh
```

---

## Pastas

```text
~/Wartank-Mult-Contas/          código do bot
~/.wartank/
  accounts.conf                 lista de contas
  status/
    NOME.pid
    NOME.status                 running | error | stopped
    NOME.info                   level, power, patente, divisão
  accounts/NOME/
    config.cfg                  config por conta
    bot.log
    worker.out
    tmp/                        cookies e estado
  shared/assault/               coordenação do Abrigo (multi-conta)
```

---

## Módulos

| Ficheiro | Função |
|:---------|:-------|
| `wartank.sh` | Motor principal |
| `run.sh` | Scheduler e prioridades |
| `worker.sh` / `play.sh` / `stop.sh` | Multi-conta |
| `painel.sh` / `setup.sh` | Controlo e contas |
| `core.sh` | HTTP / helpers |
| `login.sh` | Login |
| `hangar.sh` | Hangar + snapshot do painel |
| `battle.sh` | Batalha normal |
| `moedas.sh` | Moedas de coleção |
| `pvp.sh` | PvP (horários fixos) |
| `pve.sh` | Batalhas históricas |
| `cw.sh` | Guerra de clã |
| `dm.sh` | Disputa |
| `db.sh` | Batalha de divisões (`/bitva`) |
| `hazzle.sh` | Squad / Team Battle |
| `assault.sh` | Abrigo |
| `company.sh` | Divisão |
| `tarefas.sh` | Doar ouro no HQ |
| `convoy.sh` | Escolta |
| `base.sh` | Base |
| `missions.sh` | Missões |
| `combat_common.sh` | Combate partilhado |
| `config.sh` | Configuração |

---

## Configuração

Editar por conta:

```bash
nano ~/.wartank/accounts/NOME/config.cfg
```

Ou no painel → **c)** Config:

```bash
./painel.sh
```

Reiniciar a conta:

```bash
./stop.sh "NOME"
./play.sh "NOME"
```

### Ligar / desligar funções

Usa `y` ou `n`.

| Variável | Default | Descrição |
|:---------|:--------|:----------|
| `FUNC_battle` | y | Batalha normal |
| `FUNC_missions` | y | Missões |
| `FUNC_pvp` | y | PvP |
| `FUNC_pve` | y | PvE |
| `FUNC_cw` | y | Guerra |
| `FUNC_dm` | y | Disputa |
| `FUNC_convoy` | y | Escolta |
| `FUNC_buildings` | y | Base |
| `FUNC_assault` | y | Abrigo |
| `FUNC_company` | y | Divisão |
| `FUNC_db` | y | Batalha de divisões |
| `FUNC_hazzle` | y | Squad Battle |
| `FUNC_moedas` | y | Moedas |
| `FUNC_tarefas` | y | Doar ouro no HQ |

### Batalha normal

| Variável | Default | Descrição |
|:---------|:--------|:----------|
| `BATTLE_LA` | 3 | Segundos entre disparos |
| `BATTLE_SHOTS` | 9 | Disparos por sessão |
| `BATTLE_BURN_ALL` | n | Gastar todo o combustível |
| `FUEL_MIN` | 0 | Combustível mínimo |

### PvP

Sessões após os eventos do jogo (fuso `PVP_TZ`, default `Europe/Lisbon`).

| Variável | Default | Descrição |
|:---------|:--------|:----------|
| `PVP_TZ` | Europe/Lisbon | Fuso da hora do jogo |
| `PVP_QUOTA` | 10 | Batalhas por período |
| `PVP_SESSION` | 3 | Máx. por sessão |
| `PVP_GRACE` | 4 | Minutos de atraso aceites |

Ver plano do dia:

```bash
bash pvp_plano.sh
```

### Assault (Abrigo)

| Variável | Default | Descrição |
|:---------|:--------|:----------|
| `ASSAULT_GROUP` | y | Ataque em grupo |
| `ASSAULT_GROUP_TIME` | 10:45 | Hora do jogo |
| `ASSAULT_GROUP_MAX_POWER` | 2500 | Abaixo = conta fraca (só grupo) |
| `ASSAULT_COOLDOWN_H` | 20 | Horas após destruir o abrigo |
| `ASSAULT_GROUP_MIN` | 2 | Mínimo de membros |
| `ASSAULT_GROUP_WAIT` | 240 | Segundos a esperar o grupo |

### Hazzle (Squad Battle)

| Variável | Default | Descrição |
|:---------|:--------|:----------|
| `HAZZLE_MAX_BATTLES` | 5 | Limite diário |
| `HAZZLE_BUFF` | n | Buff Glória: n, 1, 2 ou 3 |

### Tarefas (ouro no HQ)

| Variável | Default | Descrição |
|:---------|:--------|:----------|
| `TAREFAS_DOAR_OURO` | y | Doar ouro |
| `TAREFAS_OURO_QTD` | 10 | Ouro por dia (10, 20, 30…) |

Contas que **não** gastam ouro — no `config.cfg`:

```text
FUNC_tarefas=n
```

ou:

```text
TAREFAS_DOAR_OURO=n
```

### DB (batalha de divisões)

Requer o ficheiro `db.sh` na pasta do bot.

| Variável | Default | Descrição |
|:---------|:--------|:----------|
| `DB_TIME` | 20:50 | Hora aproximada (jogo) |
| `DB_ENTER` | 90 | Segundos antes do início |
| `DB_IMMINENT` | 300 | Janela de ciclo curto |

### Moedas

| Variável | Default | Descrição |
|:---------|:--------|:----------|
| `MOEDAS_MAX` | 8 | Máx. recolhas por passagem |

---

## Prioridade do ciclo

1. PvP (se houver horário / grace)
2. CW / DM / PvE / Hazzle / DB (combate ou timer curto)
3. Assault em grupo (horário fixo)
4. Manutenção: batalha → missões → base → escolta → divisão → tarefas → assault
5. Sleep (curto se batalha iminente; acorda cedo para PvP / Assault)

---

## Logs

```bash
tail -f ~/.wartank/accounts/NOME/bot.log
```

```bash
./painel.sh log NOME
```

```bash
./painel.sh follow NOME
```

Prefixos úteis: `[battle]` `[pvp]` `[cw]` `[assault]` `[hazzle]` `[db]` `[tarefas]` `[moedas]` `[run]`

---

## Actualizar

```bash
cd ~/Wartank-Mult-Contas
./stop.sh
git pull
chmod +x *.sh
./play.sh
```

**Não apagues** ficheiros só da tua máquina, se existirem:

- `db.sh`
- `icones.sh`
- versões locais avançadas de `assault.sh` / `painel.sh`

---

## Dicas 24/7

1. Desactiva o sono / suspensão do PC.
2. Usa `WT_STAGGER=30 ./play.sh` se tiveres muitas contas.
3. Conta em erro: painel → restart, ou volta a gravar a password.
4. Após mudanças de config, reinicia só essa conta.

---

## Avisos

- Uso por tua conta e risco. Respeita as regras do jogo.
- Credenciais ficam no teu home (base64). Protege o sistema.
- O HTML do jogo muda; se um módulo falhar, guarda `tmp/*.html` e ajusta os padrões.

Não afiliado à Overmobile.
