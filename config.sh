#!/bin/bash
# config.sh — Configuracao v1.3.0

CONFIG_FILE="${WT_CONFIG:-${BOT_DIR}/config.cfg}"

default_config() {
  cat > "$CONFIG_FILE" << 'EOF'
FUNC_battle=y
FUNC_missions=y
FUNC_special_missions=y
FUNC_pvp=y
FUNC_pvp_hour=21
FUNC_pve=y
FUNC_cw=y
FUNC_dm=y
FUNC_convoy=y
FUNC_buildings=y
FUNC_assault=y
FUNC_hazzle=y
HAZZLE_MAX_BATTLES=5
HAZZLE_BUFF=n
FUNC_moedas=y
MOEDAS_MAX=8
FUNC_company=y
FUNC_tarefas=y
TAREFAS_DOAR_OURO=y
TAREFAS_OURO_QTD=10
FUNC_db=y
DB_TIME=20:50
DB_POLL=600
DB_IMMINENT=300
DB_ENTER=90
BATTLE_LA=3
BATTLE_SHOTS=9
BATTLE_TIMEOUT=600
PVE_RELOAD=6
PVE_TIMEOUT=600
FUEL_MIN=0
ASSAULT_MIN_MEMBERS=1
BATTLE_BURN_ALL=n
FUEL_RULE=n
FUEL_RULE_STEP=300
EOF
  echo "[config] criado: $CONFIG_FILE"
}

load_config() {
  CONFIG_FILE="${WT_CONFIG:-${BOT_DIR}/config.cfg}"
  if [ ! -f "$CONFIG_FILE" ]; then
    echo "[config] nao encontrado, a criar..."
    default_config
  fi
  # shellcheck disable=SC1090
  . "$CONFIG_FILE"
}

set_config() {
  local key="$1" value="$2"
  CONFIG_FILE="${WT_CONFIG:-${BOT_DIR}/config.cfg}"
  if grep -q "^${key}=" "$CONFIG_FILE" 2>/dev/null; then
    sed -i "s|^${key}=.*|${key}=${value}|" "$CONFIG_FILE"
  else
    echo "${key}=${value}" >> "$CONFIG_FILE"
  fi
}

config_menu() {
  load_config
  while true; do
    clear
    echo "=== Configuracoes ==="
    echo "1) Batalha:      $FUNC_battle"
    echo "2) Missoes:      $FUNC_missions"
    echo "3) PvP hora:     $FUNC_pvp_hour"
    echo "4) PvE:          $FUNC_pve"
    echo "5) Guerra:       $FUNC_cw"
    echo "6) Disputa:      $FUNC_dm"
    echo "7) Escolta:      $FUNC_convoy"
    echo "8) Base:         $FUNC_buildings"
    echo "9) BATTLE_LA:    ${BATTLE_LA}s"
    echo "0) BATTLE_SHOTS: $BATTLE_SHOTS"
    echo "a) Gastar tudo:  ${BATTLE_BURN_ALL:-n}"
    echo "b) Regra comb.:  ${FUEL_RULE:-n} (+${FUEL_RULE_STEP:-300})"
    echo "ENTER) Sair"
    read -r -n 1 opt
    case "$opt" in
      1) echo; echo "batalla (y/n):"; read -r v; set_config "FUNC_battle" "$v" ;;
      2) echo; echo "missoes (y/n):"; read -r v; set_config "FUNC_missions" "$v" ;;
      3) echo; echo "pvp hora (0-23):"; read -r v; set_config "FUNC_pvp_hour" "$v" ;;
      4) echo; echo "pve (y/n):"; read -r v; set_config "FUNC_pve" "$v" ;;
      5) echo; echo "guerra (y/n):"; read -r v; set_config "FUNC_cw" "$v" ;;
      6) echo; echo "disputa (y/n):"; read -r v; set_config "FUNC_dm" "$v" ;;
      7) echo; echo "escolta (y/n):"; read -r v; set_config "FUNC_convoy" "$v" ;;
      8) echo; echo "base (y/n):"; read -r v; set_config "FUNC_buildings" "$v" ;;
      9) echo; echo "LA segundos:"; read -r v; set_config "BATTLE_LA" "$v" ;;
      0) echo; echo "disparos (9=3 inimigos):"; read -r v; set_config "BATTLE_SHOTS" "$v" ;;
      a) echo; echo "gastar todo o combustivel (y/n):"; read -r v; set_config "BATTLE_BURN_ALL" "$v" ;;
      b) echo; echo "regra do gasto comum (y/n):"; read -r v; set_config "FUEL_RULE" "$v" ;;
      "") break ;;
    esac
    load_config
    sleep 0.3s
  done
}
