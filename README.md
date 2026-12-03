# Wartank-Mult-Contas

Bot automático multi-contas para **wartank-pt.net**, em Bash/curl. Corre em Linux e WSL (Windows). Também funciona no Termux (Android).

Automatiza batalhas, missões, PvP, PvE, guerra de clã, disputa, escolta, base, divisão e Assault. Cada conta corre em processo próprio, com cookies, configuração e log isolados.

---

## Índice

1. [Requisitos](#1--requisitos)
2. [Instalar](#2--instalar)
3. [Adicionar contas](#3--adicionar-contas)
4. [Iniciar, estado e parar](#4--iniciar-estado-e-parar)
5. [Configuração](#5--configuração)
6. [Logs](#6--logs)
7. [Estrutura de dados](#7--estrutura-de-dados)
8. [Modo conta única](#8--modo-conta-única)
9. [Actualizar](#9--actualizar)
10. [Resolver problemas](#10--resolver-problemas)
11. [Doações](#11--doações)

---

## 1 — Requisitos

Linux ou WSL com: `bash`, `curl`, `grep`, `sed`, `awk`, `base64`, `git`.

No WSL (Ubuntu/Debian):

```bash
sudo apt update && sudo apt install -y curl git
```

O bot não usa interface gráfica: tudo corre no terminal do WSL.

---

## 2 — Instalar

```bash
cd ~
git clone https://github.com/ramalhotimoteo1-oss/Wartank-Mult-Contas.git
cd Wartank-Mult-Contas
chmod +x *.sh
```

Instala dentro do sistema de ficheiros do WSL (`~`), não em `/mnt/c/...`. Em `/mnt/c` o `chmod` e a velocidade de disco são piores.

---

## 3 — Adicionar contas

```bash
./setup.sh
```

Menu:

| Opção | Acção                                  |
|-------|----------------------------------------|
| 1     | Adicionar ou actualizar uma conta      |
| 2     | Remover uma conta                      |
| 3     | Configurar uma conta (menu de opções)  |
| 0     | Sair                                   |

A password não aparece enquanto escreves. As contas ficam em `~/.wartank/accounts.conf` (permissão 600), no formato `USUARIO|base64(login=...&password=...)`. Base64 não é encriptação: protege contra leitura casual, não contra quem tem acesso ao teu utilizador do sistema.

O username pode ter espaços (ex.: `Omega Prime`), mas não `|` nem `/`. Nos comandos, usa aspas: `./play.sh "Omega Prime"`.

---

## 4 — Iniciar, estado e parar

| O que fazer                     | Comando                  |
|---------------------------------|--------------------------|
| Iniciar todas as contas         | `./play.sh`              |
| Iniciar só uma                  | `./play.sh USUARIO`      |
| Ver estado                      | `./play.sh --status`     |
| Parar todas                     | `./stop.sh`              |
| Parar só uma                    | `./stop.sh USUARIO`      |

O `./play.sh` lança cada conta em segundo plano, com 20 segundos de intervalo entre elas (evita vários logins ao mesmo tempo). Para mudar o intervalo:

```bash
WT_STAGGER=40 ./play.sh
```

Se uma conta já estiver a correr, é ignorada. Se um worker falhar (por exemplo login recusado ou rede em baixo), reinicia sozinho com espera crescente: 30s, 60s, 90s, até 10 minutos. A espera volta a zero depois de 10 minutos de funcionamento estável.

Estados em `--status`: `running`, `error` (à espera de reinício), `stopped`/parada.

---

## 5 — Configuração

Cada conta tem o seu `config.cfg` em `~/.wartank/accounts/USUARIO/config.cfg`. Na primeira execução é copiado do `config.cfg` da pasta do bot (se existir) ou criado com valores padrão.

Editar por menu: `./setup.sh` → opção 3. Ou editar o ficheiro:

```bash
nano ~/.wartank/accounts/USUARIO/config.cfg
```

Reinicia a conta depois de editar (`./stop.sh USUARIO` e `./play.sh USUARIO`).

Opções principais:

```
FUNC_battle=y          Batalha normal
FUNC_missions=y        Recolha de missões
FUNC_pvp=y             PvP (horários fixos 05:23, 11:23, 21:23)
FUNC_pve=y             Batalhas históricas
FUNC_cw=y              Guerra de clã
FUNC_dm=y              Disputa (Deathmatch)
FUNC_convoy=y          Escolta
FUNC_buildings=y       Recolha da base
FUNC_assault=y         Assault (Abrigo)
FUNC_company=y         Missões da divisão

BATTLE_LA=3            Segundos entre disparos (batalha normal)
BATTLE_SHOTS=9         Disparos por sessão (9 = 3 inimigos)
FUEL_MIN=0             Combustível mínimo
ASSAULT_MIN_MEMBERS=1  Membros mínimos para iniciar o Assault
```

---

## 6 — Logs

```bash
tail -f ~/.wartank/accounts/USUARIO/bot.log
```

Últimas 50 linhas:

```bash
tail -50 ~/.wartank/accounts/USUARIO/bot.log
```

Procurar erros:

```bash
grep -i "erro" ~/.wartank/accounts/USUARIO/bot.log
```

O log é cortado automaticamente para as últimas 500 linhas a cada arranque do bot. Saída do próprio worker em `worker.out` na mesma pasta.

---

## 7 — Estrutura de dados

```
~/.wartank/
  accounts.conf              contas (chmod 600)
  status/USUARIO.pid         PID do worker
  status/USUARIO.status      running | error | stopped
  accounts/USUARIO/
    config.cfg               configuração da conta
    bot.log                  log da conta
    worker.out               saída do worker
    tmp/                     cookies, credenciais, páginas temporárias
```

Para usar outra pasta de dados: `WT_HOME=/caminho ./play.sh`.

---

## 8 — Modo conta única

Sem `accounts.conf`, ainda podes correr uma conta em primeiro plano, com login interactivo:

```bash
./play.sh --single
```

Os dados ficam em `.tmp/` dentro da pasta do bot.

---

## 9 — Actualizar

```bash
./stop.sh
git pull
chmod +x *.sh
./play.sh
```

As contas e configurações em `~/.wartank` não são afectadas.

---

## 10 — Resolver problemas

**Conta fica em `error` / reinicia em loop:** vê o log da conta. Causa mais comum: username ou password errados. Volta a correr `./setup.sh` opção 1 para a actualizar.

**`conta 'X' nao existe`:** confirma o nome em `./setup.sh` (maiúsculas contam).

**Conta "já a correr" mas não faz nada:** `./stop.sh USUARIO` e `./play.sh USUARIO`.

**Processos soltos:** `./stop.sh` sem argumento também termina qualquer `wartank.sh` solto.

**Erro de certificado (curl):** instala os certificados do sistema:

```bash
sudo apt install -y ca-certificates
```

**Bot não combate:** combustível baixo, ou `FUNC_battle=n` no `config.cfg` da conta.

**Sessão expira com frequência:** o bot reconecta sozinho; após 3 falhas seguidas o worker sai e é reiniciado com espera.

**Notebook em suspensão:** o WSL pára quando o Windows suspende. Nas opções de energia do Windows, desactiva a suspensão enquanto o bot corre.

---

## 11 — Doações

Se o bot te for útil e quiseres apoiar o desenvolvimento:

**PayPal / contacto:** `ramirosh015@gmail.com`

---

**Repositório:** [github.com/ramalhotimoteo1-oss/Wartank-Mult-Contas](https://github.com/ramalhotimoteo1-oss/Wartank-Mult-Contas)
