#!/bin/bash
# hazzle.sh — Missoes Especiais Pessoais (Squad Battle / Team Battle) v1.0.0
#
# Rota: /hazzle
# Evento activo actual: Squad Battle (5v5) ou Team Battle (15v15)
#
# Regras do jogo:
#   - Inscricao abre ~10 min antes do inicio
#   - Maximo 5 batalhas por dia
#   - Objectivo ranking (ex.: 2500 pts) para bonus de EXP
#   - Se te inscreveres e nao fores seleccionado, nao ha batalha
#
# Config (config.cfg):
#   FUNC_hazzle=y          activar (default y)
#   HAZZLE_MAX_BATTLES=5   limite diario
#   HAZZLE_BUFF=n          comprar buff com Gloria (n/1/2/3 = nenhum/+50/+100/+150)

hazzle_mode() {
  [ "${FUNC_hazzle:-y}" = "n" ] && return 0
  hazzle_check_and_apply
}

hazzle_check_and_apply() {
  [ "${FUNC_hazzle:-y}" = "n" ] && return 0

  fetch_page "/hazzle"
  if ! _session_active; then return; fi

  local title attended max_b left rating buff
  title=$(grep -o -E '<title>[^<]+' "$SRC" | sed 's/<title>//' | head -n1)
  attended=$(grep -o -E 'Battles attended: [0-9]+' "$SRC" \
    | grep -o -E '[0-9]+' | head -n1)
  [ -z "$attended" ] && \
    attended=$(grep -o -E 'Batalhas: [0-9]+' "$SRC" | grep -o -E '[0-9]+' | head -n1)
  max_b="${HAZZLE_MAX_BATTLES:-5}"
  left=$(grep -o -E 'Time left: [0-9]{2}:[0-9]{2}:[0-9]{2}' "$SRC" | head -n1)
  rating=$(grep -o -E 'rating\.png[^0-9]*[0-9]+' "$SRC" \
    | grep -o -E '[0-9]+' | head -n1)

  echo "[hazzle] ${title:-evento} | batalhas ${attended:-?}/$max_b | ${left:-?} | rank ${rating:-?}"

  # Limite diario
  if [[ "$attended" =~ ^[0-9]+$ ]] && [ "$attended" -ge "$max_b" ]; then
    echo "[hazzle] limite diario atingido ($attended/$max_b)"
    return 0
  fi

  # Estado 1: combate activo
  if grep -qE 'hazzle\?[0-9]+-[0-9]+\.ILinkListener[^"]*attackRegularShellLink|currentControl-buttons-attackRegularShellLink' \
     "$SRC" 2>/dev/null; then
    echo "[hazzle] combate activo"
    _hazzle_fight
    return
  fi

  # Estado 2: contagem / preparacao (varios idiomas)
  if wait_battle_timer "hazzle" "/hazzle" "Start in" \
     "attackRegularShellLink" "_hazzle_fight"; then
    return
  fi
  if wait_battle_timer "hazzle" "/hazzle" "ate o inicio" \
     "attackRegularShellLink" "_hazzle_fight"; then
    return
  fi
  if wait_battle_timer "hazzle" "/hazzle" "Time left:" \
     "attackRegularShellLink" "_hazzle_fight"; then
    # Time left e do EVENTO (horas), nao da batalha — so espera se for curto
    :
  fi

  # Estado 3: inscricao disponivel
  local apply_link
  apply_link=$(grep -o -E \
    'hazzle\?[0-9]+-[0-9]+\.ILinkListener-[^"]*apply[^"]*' \
    "$SRC" 2>/dev/null | head -n1)
  [ -z "$apply_link" ] && \
    apply_link=$(grep -o -E \
      'hazzle\?[0-9]+-[0-9]+\.ILinkListener-[^"]*register[^"]*' \
      "$SRC" 2>/dev/null | head -n1)
  [ -z "$apply_link" ] && \
    apply_link=$(grep -o -E \
      'hazzle\?[0-9]+-[0-9]+\.ILinkListener-[^"]*join[^"]*' \
      "$SRC" 2>/dev/null | head -n1)
  # Fallback: botao verde/activo com texto de inscricao na mesma zona
  if [ -z "$apply_link" ]; then
    if grep -qiE 'Inscrever|Aplicar|Apply|Register|Participar' "$SRC" 2>/dev/null; then
      apply_link=$(grep -o -E \
        'hazzle\?[0-9]+-[0-9]+\.ILinkListener-[^"]+' \
        "$SRC" 2>/dev/null \
        | grep -viE 'refresh|logout|buff|hazzle[123]Link|footer' \
        | head -n1)
    fi
  fi

  if [ -n "$apply_link" ]; then
    echo "[hazzle] a inscrever: $apply_link"
    fetch_page "/$apply_link"
    sleep_rand 500 900

    if grep -qE 'attackRegularShellLink' "$SRC" 2>/dev/null; then
      _hazzle_fight
      return
    fi
    # Pode ficar em fila / espera de selecao
    if wait_battle_timer "hazzle" "/hazzle" "Start in" \
       "attackRegularShellLink" "_hazzle_fight"; then
      return
    fi
    echo "[hazzle] inscrito — a aguardar selecao/inicio"
    return
  fi

  # Buff opcional (Gloria) — so se configurado e ainda inactivo
  _hazzle_buff_optional

  # Sem inscricao aberta
  if [ -n "$left" ]; then
    echo "[hazzle] sem inscricao aberta agora (${left})"
  else
    echo "[hazzle] sem acao disponivel"
  fi
}

# Buff com Gloria: HAZZLE_BUFF=1|2|3 (+50/+100/+150)
_hazzle_buff_optional() {
  local level="${HAZZLE_BUFF:-n}"
  [[ "$level" =~ ^[123]$ ]] || return 0

  # Ja activo?
  if grep -qiE 'Força de combate: ativa|Combat power: active|ativa' "$SRC" 2>/dev/null \
     && ! grep -qiE 'não ativa|nao ativa|not active|inactive' "$SRC" 2>/dev/null; then
    return 0
  fi

  local link
  link=$(grep -o -E \
    "hazzle\\?[0-9]+-[0-9]+\\.ILinkListener-view-buffs-inactive-hazzle${level}Link-link" \
    "$SRC" 2>/dev/null | head -n1)
  [ -z "$link" ] && return 0

  echo "[hazzle] a activar buff nivel $level (Gloria)"
  fetch_page "/$link"
  sleep_rand 400 700
}

_hazzle_fight() {
  # Combate em /hazzle — manobra se existir, HP first
  combat_loop "hazzle" "y" "first"
}
