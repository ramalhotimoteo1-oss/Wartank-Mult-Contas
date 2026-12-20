Wartank-Mult-Contas
Bot automático multi-contas para wartank-pt.net, em Bash + curl.
Corre em Linux, WSL (Windows) e Termux (Android).

Automatiza batalhas, missões, PvP, PvE, guerra, disputa, escolta, base, divisão, Assault (abrigo), batalha de divisões, Squad Battle, doações ao HQ e recolha de moedas.

Requisitos
bash, curl, grep, sed, awk, base64
Ligação à Internet estável
Contas no servidor wartank-pt.net
# Debian/Ubuntu/WSL
sudo apt update && sudo apt install -y curl

# Termux
pkg install curl
Instalação rápida
git clone https://github.com/ramalhotimoteo1-oss/Wartank-Mult-Contas.git
cd Wartank-Mult-Contas
chmod +x *.sh
1. Adicionar contas
./setup.sh
# ou
./painel.sh
# opção 9 — Adicionar conta
As credenciais ficam em ~/.wartank/accounts.conf (permissões 600).
Cada conta tem pasta isolada: ~/.wartank/accounts/NOME/.

2. Iniciar
./play.sh              # todas as contas (em segundo plano)
./play.sh "NomeConta"  # só uma conta
./painel.sh            # painel de controlo (recomendado)
3. Parar
./stop.sh
./stop.sh "NomeConta"
./painel.sh            # opções 2 / 5
Painel de controlo
./painel.sh            # menu interactivo
./painel.sh status     # quadro uma vez
./painel.sh watch      # refresh automático
./painel.sh start|stop|restart [CONTA]
./painel.sh log CONTA
./painel.sh follow CONTA
Menu: start/stop/restart (todas ou uma), logs, add/remove conta, config, watch.

Quadro principal: Nome | Patente | Potência | Nível | Divisão
Quadro detalhe: ./painel.sh detalhe — combustível, XP, uptime, última acção.

Dados de patente/nível/poder vêm do hangar (~/.wartank/status/NOME.info), actualizados a cada ciclo.

Opcional — ícones de patente em pixel art:

# se existir icones.sh
export WT_PAINEL_ICON=arte
./painel.sh
Estrutura de pastas
~/Wartank-Mult-Contas/     # código do bot
~/.wartank/
  accounts.conf            # lista de contas (user|base64)
  status/
    NOME.pid
    NOME.status            # running | error | stopped
    NOME.info              # level, power, patente, divisão…
  accounts/NOME/
    config.cfg             # config por conta
    bot.log
    worker.out
    tmp/                   # cookies, estado, páginas HTML
  shared/assault/          # coordenação multi-conta do Abrigo
Módulos
Ficheiro	Função
wartank.sh	Motor principal — carrega módulos e ciclo
run.sh	Scheduler: prioridades, manutenção, sleeps
worker.sh / play.sh / stop.sh	Multi-conta
painel.sh / setup.sh	Controlo e gestão de contas
core.sh	HTTP, login helpers, fetch
login.sh	Autenticação
hangar.sh	Hangar + snapshot para o painel
battle.sh	Batalha normal (Adiante a combater)
moedas.sh	Recolha de moedas de coleção
pvp.sh	PvP em horários fixos (após eventos)
pve.sh	Batalhas históricas
cw.sh	Guerra de clã
dm.sh	Disputa (Deathmatch)
db.sh	Batalha de divisões (/bitva)
hazzle.sh	Squad / Team Battle (/hazzle)
assault.sh	Missão especial — Abrigo
company.sh	Divisão (missões do clã)
tarefas.sh	Doar ouro no Estado-maior (/company/hq)
convoy.sh	Escolta
base.sh	Base / edifícios
missions.sh	Missões e recompensas
combat_common.sh	Loop de combate partilhado
config.sh	Configuração e menu
Configuração
Por conta:

nano ~/.wartank/accounts/NOME/config.cfg
# ou: ./painel.sh → c) Config
Reinicia a conta depois de editar:

./stop.sh "NOME" && ./play.sh "NOME"
Interruptores principais (y / n)
Variável	Default	Descrição
FUNC_battle	y	Batalha normal
FUNC_missions	y	Missões
FUNC_pvp	y	PvP horários fixos
FUNC_pve	y	PvE
FUNC_cw	y	Guerra
FUNC_dm	y	Disputa
FUNC_convoy	y	Escolta
FUNC_buildings	y	Base
FUNC_assault	y	Abrigo
FUNC_company	y	Divisão
FUNC_db	y	Batalha de divisões
FUNC_hazzle	y	Squad Battle
FUNC_moedas	y	Moedas de coleção
FUNC_tarefas	y	Tarefas / doar ouro HQ
Batalha normal
Variável	Default	Descrição
BATTLE_LA	3	Segundos entre disparos
BATTLE_SHOTS	9	Disparos por sessão (9 ≈ 3 inimigos)
BATTLE_BURN_ALL	n	Gastar todo o combustível
FUEL_MIN	0	Combustível mínimo
FUEL_RULE	n	Regra de gasto comum
PvP
Horários derivados dos eventos (hora do jogo, fuso PVP_TZ, default Europe/Lisbon).
Sessão ≈ 1 min após o fim de cada evento (disputa / guerra / PvE).

Variável	Default	Descrição
PVP_TZ	Europe/Lisbon	Fuso da hora do jogo
PVP_QUOTA	10	Batalhas por período (manhã/tarde/noite)
PVP_SESSION	3	Máx. batalhas por sessão
PVP_GRACE	4	Minutos de atraso ainda aceites
Ver plano do dia:

bash pvp_plano.sh
Assault (Abrigo)
Variável	Default	Descrição
ASSAULT_GROUP	y	Plano de grupo multi-conta
ASSAULT_GROUP_TIME	10:45	Hora do jogo para ataque em grupo
ASSAULT_GROUP_MAX_POWER	2500	Abaixo disto = conta “fraca” (só em grupo)
ASSAULT_COOLDOWN_H	20	Horas reais após destruir o abrigo
ASSAULT_GROUP_MIN	2	Mínimo de membros para iniciar
ASSAULT_GROUP_WAIT	240	Segundos a esperar pelo grupo
ASSAULT_MIN_MEMBERS	1	Lobby solo (contas fortes)
Contas fracas (< 2500 poder) só atacam no horário de grupo; o líder (patente/exp) inicia.

Hazzle (Squad Battle)
Variável	Default	Descrição
HAZZLE_MAX_BATTLES	5	Limite diário
HAZZLE_BUFF	n	Buff com Glória: n / 1 / 2 / 3
Tarefas (doar ouro no HQ)
Variável	Default	Descrição
TAREFAS_DOAR_OURO	y	Activar doação
TAREFAS_OURO_QTD	10	Ouro por dia (10, 20, 30…)
Contas que não devem gastar ouro: FUNC_tarefas=n ou TAREFAS_DOAR_OURO=n.

DB (batalha de divisões)
Variável	Default	Descrição
DB_TIME	20:50	Hora aproximada (hora do jogo)
DB_ENTER	90	Segundos antes do início para entrar em espera
DB_IMMINENT	300	Janela de ciclo curto
(Requer db.sh na pasta do bot.)

Moedas
Variável	Default	Descrição
MOEDAS_MAX	8	Máx. cliques por passagem
Prioridade do ciclo
PvP (se houver slot / grace)
CW / DM / PvE / Hazzle / DB (combate ou timer curto)
Assault grupo (tick no horário fixo)
Manutenção: batalha normal → missões → base → escolta → divisão → tarefas → assault → hazzle
Sleep (curto se batalha iminente; acorda cedo para PvP/Assault)
Logs
tail -f ~/.wartank/accounts/NOME/bot.log
./painel.sh log NOME
./painel.sh follow NOME
Prefixos úteis: [battle], [pvp], [cw], [assault], [hazzle], [db], [tarefas], [moedas], [run].

Dicas 24/7 (notebook / WSL)
Evitar suspensão do PC (energia / “sono”).
Intervalo entre arranque de contas: WT_STAGGER=30 ./play.sh
Conta em erro: ./painel.sh → restart, ou regravar password no setup.
Após git pull, chmod +x *.sh e reiniciar workers.
Actualizar
cd ~/Wartank-Mult-Contas
./stop.sh
git pull
chmod +x *.sh
./play.sh
Ficheiros locais que podes ter só na máquina (não no repo antigo): db.sh, icones.sh, versões avançadas de assault.sh / painel.sh — não os apagues ao actualizar.

Avisos
Uso por tua conta e risco. Respeita as regras do jogo.
Credenciais ficam em texto ofuscado (base64) no teu home — protege o sistema.
O HTML do jogo muda; se um módulo falhar, guarda a página (tmp/*.html) e ajusta os padrões.
Licença / crédito
Projecto comunitário para automação pessoal em wartank-pt.net.
Não afiliado à Overmobile.
