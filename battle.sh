#!/bin/bash
# battle.sh — Adiante a Combater v2.0.0
# HTML real confirmado — fluxo completo de 6 disparos
#
# FLUXO:
#   /battle → opponents-N-attackLink2 "Disparar"
#   → disparo → lastOpponentPanel-attackLink2 "Acabar de matar"
#   → disparo → lastOpponentPanel-attackLink2 "Destruir"
#   → disparo → opponents-N-attackLink2 "Disparar" (novo ciclo)
#
# REGEX UNIVERSAL: battle?X-X.ILinkListener-*-attackLink2
#   Cobre todos os estados sem logica condicional
#   SRC nao e recarregado apos disparo — resposta ja tem proximo link
#
# COMBUSTIVEL:
#   Cada disparo ~29-30 combustivel
#   3 inimigos = 9 disparos = 270 combustivel
#   Combustivel=0: /battle mostra inimigos mas NAO dispara
#   Estrategia: BATTLE_SHOTS=9 (3 inimigos), depois esperar recarga
#
# v2.0.0
#   MODO GASTAR TUDO  (BATTLE_BURN_ALL=y)
#     Em cada slot de battle dispara sem limite de disparos ate o combustivel
#     acabar. Para antes do proximo evento (PvE/disputa/guerra), do proximo
#     horario fixo de PvP e do plano de grupo do assault (BURN_STOP_BEFORE min).
#     Ignora a regra do gasto comum.
#   REGRA DO GASTO COMUM  (FUEL_RULE=y) — so a batalha normal
#     Antes de gastar o comum (BATTLE_SHOTS) anota o combustivel (ex.: 35000).
#     So volta a gastar quando combustivel >= anotado + FUEL_RULE_STEP (300).
#     Serve para o combustivel acumular em vez de ser sempre drenado.
#
# Config (config.cfg):
#   BATTLE_BURN_ALL=n  FUEL_RULE=n  FUEL_RULE_STEP=300
#   BURN_SHOT_COST=30  BURN_STOP_BEFORE=2  BURN_MAX_MIN=180

# ── Combustivel: leitura ─────────────────────────────────────
_battle_fuel_from_page() {
  local f
  f=$(grep -o -E 'fuel\.png[^/]*/>[^0-9]*[0-9]+' "$SRC" 2>/dev/null \
    | grep -o -E '[0-9]+$' | head -n1)
  [ -z "$f" ] && f=$(grep -A1 'title="Combustível"' "$SRC" 2>/dev/null \
    | grep -o -E '[0-9]+' | head -n1)
  echo "$f"
}

# Le o combustivel real no hangar (resultado em _BURN_REAL; sem subshell)
_battle_fuel_hangar() {
  fetch_page "/angar"
  _BURN_REAL=$(_battle_fuel_from_page)
  [[ "$_BURN_REAL" =~ ^[0-9]+$ ]] && FUEL_CURRENT="$_BURN_REAL"
}

# Epoch limite do burn: menor entre proximo evento, proximo slot fixo de PvP,
# plano de grupo do assault e BURN_MAX_MIN — menos BURN_STOP_BEFORE min
_battle_cap_epoch() {
  local stop="${BURN_STOP_BEFORE:-2}" now day ev t best s
  now=$(date +%s)
  best=$(( now + ${BURN_MAX_MIN:-180} * 60 ))
  day=$(_pvp_date -d "@$now" +%F)
  for ev in $PVP_EVENTS; do
    t=$(_pvp_date -d "$day $ev" +%s 2>/dev/null) || continue
    [ "$t" -le "$now" ] && continue
    [ "$t" -lt "$best" ] && best="$t"
  done
  s=$(pvp_secs_to_slot 2>/dev/null)
  if [[ "$s" =~ ^[0-9]+$ ]] && [ "$s" -gt 0 ]; then
    t=$(( now + s )); [ "$t" -lt "$best" ] && best="$t"
  fi
  s=$(assault_secs_to_slot 2>/dev/null)
  if [[ "$s" =~ ^[0-9]+$ ]] && [ "$s" -gt 0 ]; then
    t=$(( now + s )); [ "$t" -lt "$best" ] && best="$t"
  fi
  echo $(( best - stop * 60 ))
}

# ── Regra do gasto comum (so batalha normal) ─────────────────
_fuel_state_file() { echo "${TMP:-.}/fuel_state"; }

# 0 = pode gastar | 1 = aguarda o combustivel subir
_fuel_rule_ok() {
  [ "${FUEL_RULE:-n}" = "y" ] || return 0
  [ "${BATTLE_BURN_ALL:-n}" = "y" ] && return 0
  local f r
  f=$(_fuel_state_file)
  [ -f "$f" ] || return 0
  r=$(grep '^RESUME_AT=' "$f" | head -n1); r="${r#RESUME_AT=}"
  [[ "$r" =~ ^[0-9]+$ ]] || return 0
  [ "$r" -le 0 ] && return 0
  if [ "${FUEL_CURRENT:-0}" -ge "$r" ] 2>/dev/null; then return 0; fi
  echo "[battle] regra combustivel: ${FUEL_CURRENT:-?}/$r — aguarda"
  return 1
}

# Depois de gastar: anota o nivel de antes + STEP (burn limpa a regra)
_fuel_rule_arm() {
  local f target
  f=$(_fuel_state_file)
  if [ "${BATTLE_BURN_ALL:-n}" = "y" ]; then
    printf 'RESUME_AT=0\n' > "$f"; return 0
  fi
  [ "${FUEL_RULE:-n}" = "y" ] || return 0
  [[ "$BATTLE_FUEL_BEFORE" =~ ^[0-9]+$ ]] || return 0
  target=$(( BATTLE_FUEL_BEFORE + ${FUEL_RULE_STEP:-300} ))
  printf 'RESUME_AT=%s\n' "$target" > "$f"
  echo "[battle] regra combustivel: proxima batalha com combustivel >= $target"
}

adiante_a_combate() {
  [ "$FUNC_battle" = "n" ] && return 0

  echo "[battle] inicio"

  fetch_page "/battle"

  if ! grep -q '<title>Combate</title>' "$SRC" 2>/dev/null; then
    echo "[battle] pagina invalida: $(grep -o '<title>[^<]*</title>' "$SRC" 2>/dev/null)"
    return 0
  fi

  local la="${BATTLE_LA:-3}"
  local target_shots="${BATTLE_SHOTS:-9}"
  local timeout=$(( $(date +%s) + ${BATTLE_TIMEOUT:-600} ))
  local total_shots=0
  local ATK_LINK

  # Modo gastar tudo
  local burn=0 cost="${BURN_SHOT_COST:-30}" fuel_est="" stale=0 prev_link="" cap pf
  if [ "${BATTLE_BURN_ALL:-n}" = "y" ]; then
    burn=1
    cap=$(_battle_cap_epoch)
    if [ $(( cap - $(date +%s) )) -lt 180 ]; then
      echo "[battle] burn adiado — evento/horario fixo muito proximo"
      go_hangar
      return 0
    fi
    target_shots=1000000
    timeout="$cap"
    fuel_est="${FUEL_CURRENT:-}"
    echo "[battle] MODO GASTAR TUDO | combustivel ${fuel_est:-?} | ate $(_pvp_date -d "@$cap" +%H:%M) (hora do jogo)"
  else
    echo "[battle] meta: $target_shots disparos | LA: ${la}s"
  fi

  while [ "$total_shots" -lt "$target_shots" ] && [ "$(date +%s)" -lt "$timeout" ]; do

    _session_active || { echo "[battle] sessao perdida"; break; }

    # Fora da pagina de combate
    if ! grep -q '<title>Combate</title>' "$SRC" 2>/dev/null; then
      echo "[battle] saiu do combate"
      break
    fi

    # Regex universal — cobre Disparar, Acabar de matar, Destruir
    ATK_LINK=$(grep -o -E \
      'battle\?[0-9]+-[0-9]+\.ILinkListener-[^"]+attackLink2' \
      "$SRC" | head -n1)

    if [ -z "$ATK_LINK" ]; then
      echo "[battle] sem link — reload"
      fetch_page "/battle"
      ATK_LINK=$(grep -o -E \
        'battle\?[0-9]+-[0-9]+\.ILinkListener-[^"]+attackLink2' \
        "$SRC" | head -n1)
      [ -z "$ATK_LINK" ] && { echo "[battle] sem link apos reload"; break; }
    fi

    # Burn: link repetido = a pagina nao avanca (combustivel esgotado?)
    if [ "$burn" = "1" ]; then
      if [ "$ATK_LINK" = "$prev_link" ]; then stale=$(( stale + 1 )); else stale=0; fi
      prev_link="$ATK_LINK"
      if [ "$stale" -ge 3 ]; then
        _battle_fuel_hangar
        if [[ "$_BURN_REAL" =~ ^[0-9]+$ ]] && [ "$_BURN_REAL" -ge "$cost" ]; then
          echo "[battle] burn: pagina parada mas ha combustivel ($_BURN_REAL) — a recarregar"
          fuel_est="$_BURN_REAL"; stale=0; prev_link=""
          fetch_page "/battle"
          continue
        fi
        echo "[battle] burn: combustivel esgotado (${_BURN_REAL:-?})"
        break
      fi
    fi

    sleep "${la}s"
    fetch_page "$ATK_LINK"
    sleep_rand 200 400
    total_shots=$(( total_shots + 1 ))

    # Moeda pode aparecer logo apos vitoria + EXP — recolher antes do proximo disparo
    moedas_collect_if_present 2>/dev/null || true

    if [ "$burn" = "1" ]; then
      pf=$(_battle_fuel_from_page)
      if [[ "$pf" =~ ^[0-9]+$ ]]; then
        fuel_est="$pf"
      elif [[ "$fuel_est" =~ ^[0-9]+$ ]]; then
        fuel_est=$(( fuel_est - cost ))
      fi
      [ $(( total_shots % 10 )) -eq 0 ] && \
        echo "[battle] burn #$total_shots | combustivel ~${fuel_est:-?}"

      if [[ "$fuel_est" =~ ^[0-9]+$ ]] && [ "$fuel_est" -lt "$cost" ]; then
        # Confirma no hangar antes de parar (a estimativa pode errar)
        _battle_fuel_hangar
        if [[ "$_BURN_REAL" =~ ^[0-9]+$ ]] && [ "$_BURN_REAL" -ge $(( cost * 2 )) ]; then
          fuel_est="$_BURN_REAL"; stale=0; prev_link=""
          fetch_page "/battle"
        else
          echo "[battle] burn: combustivel esgotado (${_BURN_REAL:-?})"
          break
        fi
      fi
    else
      echo "[battle] disparo $total_shots/$target_shots"
    fi
    # NAO recarrega /battle — SRC ja tem proximo link

  done

  if [ "$burn" = "1" ] && [ "$(date +%s)" -ge "$timeout" ]; then
    echo "[battle] burn: limite do proximo evento/horario fixo"
  fi
  echo "[battle] fim: $total_shots disparos"

  # Moedas: botao pode aparecer apos EXP do combate
  moedas_collect 2>/dev/null || true

  go_hangar
}
