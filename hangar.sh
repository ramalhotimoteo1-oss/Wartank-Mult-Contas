#!/bin/bash
# hangar.sh — v1.7.0
# go_hangar: hangar + snapshot para o painel multi-contas
#
# .info inclui: LEVEL POWER RANK XP FUEL GOLD SILVER ID
#               PATENTE PATENTE_N PATENTE_ON DIVISAO SIDE

go_hangar() {
  fetch_page "/angar"

  if grep -q '<title>Hangar</title>' "$SRC" 2>/dev/null; then
    _parse_hangar_info
    return 0
  fi

  if grep -q 'showSigninLink\|IFormSubmitListener-loginForm' "$SRC" 2>/dev/null; then
    echo "[hangar] sessao perdida — a reconectar"
    _do_login
    fetch_page "/angar"
    _parse_hangar_info
  fi

  return 0
}

# Mapa: /images/side/(empire|federation)/N.png → nome da patente
_rank_name_from_n() {
  case "$1" in
    0) echo "Cadete" ;;
    1) echo "Soldado" ;;
    2) echo "Sargento" ;;
    3) echo "Alferes" ;;
    4) echo "Capitao" ;;
    5) echo "Marechal" ;;   # Major no Império / Marechal na Fed — unificado
    6) echo "Ten.Coronel" ;;
    7) echo "Coronel" ;;
    *) echo "" ;;
  esac
}

_parse_hangar_info() {
  FUEL_CURRENT=$(grep -o -E 'fuel\.png[^/]*/>[^0-9]*[0-9]+' "$SRC" \
    | grep -o -E '[0-9]+$' | head -n1)
  GOLD=$(grep -o -E 'gold\.png[^/]*/>[^0-9]*[0-9]+' "$SRC" \
    | grep -o -E '[0-9]+$' | head -n1)
  SILVER=$(grep -o -E 'silver\.png[^/]*/>[^0-9]*[0-9]+' "$SRC" \
    | grep -o -E '[0-9]+$' | head -n1)
  PLAYER_LEVEL=$(grep -o -E 'level=[0-9]+' "$SRC" \
    | grep -o -E '[0-9]+' | head -n1)
  PLAYER_ID=$(grep -o -E 'user=[0-9]+' "$SRC" \
    | grep -o -E '[0-9]+' | head -n1)
  TANK_POWER=$(grep -o -E 'Potência de tanque: [0-9]+' "$SRC" \
    | grep -o -E '[0-9]+' | head -n1)
  [ -z "$TANK_POWER" ] && \
    TANK_POWER=$(grep -o -E 'Potencia de tanque: [0-9]+' "$SRC" \
      | grep -o -E '[0-9]+' | head -n1)
  XP_PCT=$(grep -o -E '"scale" style="width:[0-9]+' "$SRC" \
    | grep -o -E '[0-9]+$' | head -n1)

  # ── Patente via icone /images/side/(empire|federation)/N.png ──
  PLAYER_SIDE=""
  PLAYER_RANK_N=""
  PLAYER_RANK=""
  local side_url
  side_url=$(grep -o -E '/images/side/(empire|federation)/[0-9]+\.png' "$SRC" \
    | head -n1)
  if [ -n "$side_url" ]; then
    PLAYER_SIDE=$(echo "$side_url" | grep -o -E 'empire|federation')
    PLAYER_RANK_N=$(echo "$side_url" | grep -o -E '[0-9]+' | tail -n1)
    PLAYER_RANK=$(_rank_name_from_n "$PLAYER_RANK_N")
    # Ajuste Império: 5 = Major
    if [ "$PLAYER_SIDE" = "empire" ] && [ "$PLAYER_RANK_N" = "5" ]; then
      PLAYER_RANK="Major"
    fi
  fi
  # Fallback: texto no HTML
  if [ -z "$PLAYER_RANK" ]; then
    PLAYER_RANK=$(grep -o -E \
      'class="(leader|general|officer|soldier|newbie|rank)[^>]*>[^<]+' \
      "$SRC" | sed 's/.*">//' | head -n1)
  fi

  # ── Divisao (company) — varios padroes do HTML ──
  PLAYER_DIV=""
  PLAYER_DIV=$(grep -o -E 'class="green2"[^>]*>[^<]+' "$SRC" \
    | sed 's/.*">//' | head -n1)
  [ -z "$PLAYER_DIV" ] && \
    PLAYER_DIV=$(grep -o -E '/company[^"]*"[^>]*>[^<]{2,40}' "$SRC" \
      | sed 's/.*>//' | head -n1)
  # limpa ruido
  PLAYER_DIV=$(printf '%s' "$PLAYER_DIV" | sed 's/^ *//;s/ *$//' | tr -d '\r')
  case "$PLAYER_DIV" in
    Anúncio*|Anuncio*|"") PLAYER_DIV="" ;;
  esac

  # Online no jogo (nao e o estado do worker — assume 1 se hangar ok)
  PLAYER_ONLINE=1

  _display_status
  _info_write
}

# Snapshot para o painel (~/.wartank/status/USER.info)
_info_write() {
  local dir f name
  dir="${WT_HOME:-$HOME/.wartank}/status"
  mkdir -p "$dir" 2>/dev/null
  name="${WT_ACCOUNT:-${ACC:-}}"
  [ -z "$name" ] && return 0
  f="$dir/${name}.info"
  {
    echo "LEVEL=${PLAYER_LEVEL:-}"
    echo "POWER=${TANK_POWER:-}"
    echo "RANK=${PLAYER_RANK:-}"
    echo "XP=${XP_PCT:-}"
    echo "FUEL=${FUEL_CURRENT:-}"
    echo "GOLD=${GOLD:-}"
    echo "SILVER=${SILVER:-}"
    echo "ID=${PLAYER_ID:-}"
    echo "PATENTE=${PLAYER_RANK:-}"
    echo "PATENTE_N=${PLAYER_RANK_N:-}"
    echo "PATENTE_ON=${PLAYER_ONLINE:-1}"
    echo "DIVISAO=${PLAYER_DIV:-}"
    echo "SIDE=${PLAYER_SIDE:-}"
    printf 'TS=%(%H:%M:%S)T\n' -1
  } > "$f" 2>/dev/null
}

_display_status() {
  local h m
  printf -v h '%(%H)T' -1
  printf -v m '%(%M)T' -1

  [ "$WT_WORKER" = "1" ] || clear

  echo ""
  echo "  ┌─────────────────────────────────────────┐"
  printf "  │  %-38s│\n" "wartank-pt.net  |  ${h}:${m}"
  echo "  ├─────────────────────────────────────────┤"
  printf "  │  %-38s│\n" "${ACC:-Jogador}"
  printf "  │  Nivel: %-5s  ID: %-23s│\n" \
    "${PLAYER_LEVEL:-?}" "${PLAYER_ID:-?}"
  [ -n "$PLAYER_RANK" ] && \
    printf "  │  Patente: %-30s│\n" "${PLAYER_RANK}"
  [ -n "$PLAYER_DIV" ] && \
    printf "  │  Divisao: %-30s│\n" "${PLAYER_DIV:0:30}"
  [ -n "$XP_PCT" ] && \
    printf "  │  Exp: %-34s│\n" "${XP_PCT}%"
  echo "  ├─────────────────────────────────────────┤"
  printf "  │  Combustivel: %-26s│\n" "${FUEL_CURRENT:-?}"
  printf "  │  Potencia:    %-26s│\n" "${TANK_POWER:-?}"
  printf "  │  Ouro:        %-26s│\n" "${GOLD:-?}"
  printf "  │  Prata:       %-26s│\n" "${SILVER:-?}"
  echo "  └─────────────────────────────────────────┘"
  echo ""
}

has_fuel() {
  local min_fuel="${1:-${FUEL_MIN:-0}}"
  [ -z "$FUEL_CURRENT" ] && return 0
  [ "$FUEL_CURRENT" -le "$min_fuel" ] 2>/dev/null && return 1
  return 0
}

hangar_status() {
  go_hangar
}
