#!/bin/bash
# pvp.sh — PvP v5.0.1 (horarios FIXOS, iguais para todas as contas)
#
# SESSAO FIXA 1 min APOS O FIM de cada evento (disputa, guerra, pve):
#   inicio da sessao = inicio do evento + PVP_EVENT_LEN + PVP_AFTER minutos
#   Todas as contas usam o mesmo relogio (hora do jogo) => aplicam juntas.
#   O run.sh acorda cada conta exactamente no horario (ver pvp_secs_to_slot).
#
# QUOTA: PVP_QUOTA batalhas por periodo (manha / tarde / noite = 10 / 10 / 10)
#   manha : da 1a batalha do dia ate 12:00
#   tarde : 12:00 ate 18:00
#   noite : 18:00 ate 00:00
#
# REGRAS:
#   - nunca antes da primeira batalha do dia, nunca depois das 00:00 (jogo)
#   - nao inicia batalha a menos de PVP_STOP_BEFORE min do inicio de QUALQUER
#     evento e sai da batalha em curso nesse limite
#   - conta atrasada ate PVP_GRACE min ainda entra na sessao
#
# Configuravel no config.cfg (formato shell, com aspas):
#   PVP_TZ="Europe/Lisbon"   PVP_EVENTS="06:57 08:57 ..."
#   PVP_EVENT_LEN=10  PVP_AFTER=1  PVP_SESSION=3  PVP_QUOTA=10
#   PVP_STOP_BEFORE=5 PVP_GRACE=4  PVP_MORNING_END=12 PVP_AFTERNOON_END=18
#
# Disparo: 6s fixos | Repair: HP <= 30% | Manobra: quando recebe dano
# FILA: aplica -> espera 40s -> se nao iniciar, sai, 30s, tenta (max 3x)
# v5.0.1: restaurado (estava corrompido) + fila mais rapida

PVP_TZ="${PVP_TZ:-Europe/Lisbon}"
# PvE 06:57..21:57 | Disputa 11:20 15:20 21:20 | Guerra 18:20 (ou 19:20)
PVP_EVENTS="${PVP_EVENTS:-06:57 08:57 10:57 11:20 12:57 14:57 15:20 16:57 18:20 18:57 19:20 21:20 21:57}"
PVP_EVENT_LEN="${PVP_EVENT_LEN:-10}"     # duracao assumida de cada evento (min)
PVP_AFTER="${PVP_AFTER:-1}"              # min apos o fim do evento
PVP_QUOTA="${PVP_QUOTA:-10}"
PVP_SESSION="${PVP_SESSION:-3}"          # max de batalhas por sessao
PVP_STOP_BEFORE="${PVP_STOP_BEFORE:-5}"
PVP_GRACE="${PVP_GRACE:-4}"
PVP_MORNING_END="${PVP_MORNING_END:-12}"
PVP_AFTERNOON_END="${PVP_AFTERNOON_END:-18}"

PVP_DAY=""; PVP_PER=""; PVP_DONE=0; PVP_LAST=0
_PVP_LOADED=0
_PVP_TZ_OK=""

# ── Tempo (tudo derivado de um epoch; PVP_NOW_OVERRIDE so para testes) ──
_pvp_now() { echo "${PVP_NOW_OVERRIDE:-$(date +%s)}"; }

_pvp_date() {
  if [ -z "$_PVP_TZ_OK" ]; then
    local z
    z=$(TZ="$PVP_TZ" date +%Z 2>/dev/null)
    if [[ "$z" =~ ^[A-Z0-9+-]+$ ]]; then
      _PVP_TZ_OK=1
    else
      _PVP_TZ_OK=0
      log "pvp: fuso '$PVP_TZ' invalido neste sistema (instale tzdata) — a usar hora local" "WARN"
    fi
  fi
  if [ "$_PVP_TZ_OK" = "1" ]; then TZ="$PVP_TZ" date "$@"; else date "$@"; fi
}

_pvp_minute() {
  local hm
  hm=$(_pvp_date -d "@$1" +%H:%M)
  echo $(( 10#${hm%%:*} * 60 + 10#${hm##*:} ))
}

_pvp_first_event_min() {
  local ev best=1440 m
  for ev in $PVP_EVENTS; do
    m=$(( 10#${ev%%:*} * 60 + 10#${ev##*:} ))
    [ "$m" -lt "$best" ] && best="$m"
  done
  echo "$best"
}

# Periodo de um instante: m | t | n | vazio (antes da 1a batalha)
_pvp_period() {
  local mnow first
  mnow=$(_pvp_minute "$1")
  first=$(_pvp_first_event_min)
  if   [ "$mnow" -lt "$first" ]; then echo ""
  elif [ "$mnow" -lt $(( PVP_MORNING_END * 60 )) ]; then echo "m"
  elif [ "$mnow" -lt $(( PVP_AFTERNOON_END * 60 )) ]; then echo "t"
  else echo "n"
  fi
}

# Slots fixos do dia (epochs ordenados): fim de cada evento + PVP_AFTER
_pvp_slots() {
  local day="$1" ev t
  for ev in $PVP_EVENTS; do
    t=$(_pvp_date -d "$day $ev" +%s 2>/dev/null) || continue
    echo $(( t + (PVP_EVENT_LEN + PVP_AFTER) * 60 ))
  done | sort -n
}

# Epoch limite: min(proximo evento - PVP_STOP_BEFORE, 00:00 do jogo)
_pvp_cutoff() {
  local now="$1" day ev t best="" midnight
  day=$(_pvp_date -d "@$now" +%F)
  midnight=$(_pvp_date -d "$day +1 day" +%s)
  for ev in $PVP_EVENTS; do
    t=$(_pvp_date -d "$day $ev" +%s 2>/dev/null) || continue
    [ "$t" -le "$now" ] && continue
    if [ -z "$best" ] || [ "$t" -lt "$best" ]; then best="$t"; fi
  done
  if [ -n "$best" ]; then
    best=$(( best - PVP_STOP_BEFORE * 60 ))
    [ "$best" -lt "$midnight" ] && { echo "$best"; return; }
  fi
  echo "$midnight"
}

# Segundos ate ao proximo slot (vazio se nao ha mais hoje) — usado pelo run.sh
pvp_secs_to_slot() {
  [ "$FUNC_pvp" = "y" ] || return 0
  local now day s
  now=$(_pvp_now)
  day=$(_pvp_date -d "@$now" +%F)
  for s in $(_pvp_slots "$day"); do
    if [ "$s" -gt "$now" ]; then echo $(( s - now )); return; fi
  done
}

# Tabela do plano do dia
pvp_print_plan() {
  local now day s per cutoff room
  now=$(_pvp_now)
  day=$(_pvp_date -d "@$now" +%F)
  echo "PvP — plano de $day (hora do jogo, $PVP_TZ)"
  echo "evento dura ${PVP_EVENT_LEN} min; sessao ${PVP_AFTER} min depois; max ${PVP_SESSION} batalhas/sessao; quota ${PVP_QUOTA}/periodo"
  for s in $(_pvp_slots "$day"); do
    per=$(_pvp_period "$s")
    cutoff=$(_pvp_cutoff "$s")
    room=$(( (cutoff - s) / 60 ))
    printf '  %s  periodo=%s  limite=%s  (%s min disponiveis)\n' \
      "$(_pvp_date -d "@$s" +%H:%M)" "${per:-?}" "$(_pvp_date -d "@$cutoff" +%H:%M)" "$room"
  done
}

# ── Estado persistente (sobrevive a reinicio do worker) ─────
_pvp_state_file() { echo "${TMP:-.}/pvp_state"; }

_pvp_load_state() {
  [ "$_PVP_LOADED" = "1" ] && return
  _PVP_LOADED=1
  local f v
  f=$(_pvp_state_file)
  [ -f "$f" ] || return
  v=$(grep '^DAY=' "$f" | head -n1); PVP_DAY="${v#DAY=}"
  v=$(grep '^PER=' "$f" | head -n1); PVP_PER="${v#PER=}"
  v=$(grep '^DONE=' "$f" | head -n1); PVP_DONE="${v#DONE=}"
  v=$(grep '^LAST=' "$f" | head -n1); PVP_LAST="${v#LAST=}"
  [[ "$PVP_DONE" =~ ^[0-9]+$ ]] || PVP_DONE=0
  [[ "$PVP_LAST" =~ ^[0-9]+$ ]] || PVP_LAST=0
}

_pvp_save_state() {
  printf 'DAY=%s\nPER=%s\nDONE=%s\nLAST=%s\n' \
    "$PVP_DAY" "$PVP_PER" "$PVP_DONE" "$PVP_LAST" > "$(_pvp_state_file)"
}

pvp_mode() {
  [ "$FUNC_pvp" = "n" ] && return 0
  _pvp_load_state

  local now day slot="" s per cutoff
  now=$(_pvp_now)
  day=$(_pvp_date -d "@$now" +%F)

  # Slot em curso: ja passou, dentro da tolerancia
  for s in $(_pvp_slots "$day"); do
    if [ "$s" -le "$now" ] && [ $(( now - s )) -lt $(( PVP_GRACE * 60 )) ]; then
      slot="$s"
    fi
  done
  [ -z "$slot" ] && return 0
  [ "$slot" -le "$PVP_LAST" ] && return 0

  per=$(_pvp_period "$slot")
  [ -z "$per" ] && return 0

  # Novo dia ou periodo: zera a contagem
  if [ "$day" != "$PVP_DAY" ] || [ "$per" != "$PVP_PER" ]; then
    PVP_DAY="$day"; PVP_PER="$per"; PVP_DONE=0
    echo "[pvp] periodo $per ($day) — quota $PVP_QUOTA"
  fi

  PVP_LAST="$slot"
  _pvp_save_state

  if [ "$PVP_DONE" -ge "$PVP_QUOTA" ]; then
    echo "[pvp] quota do periodo ($per) completa"
    return 0
  fi

  echo "[pvp] sessao $(_pvp_date -d "@$slot" +%H:%M) ($per) | feitas $PVP_DONE/$PVP_QUOTA"

  local fought=0
  while [ "$fought" -lt "$PVP_SESSION" ] && [ "$PVP_DONE" -lt "$PVP_QUOTA" ]; do
    now=$(_pvp_now)
    cutoff=$(_pvp_cutoff "$now")
    if [ "$now" -ge "$cutoff" ]; then
      echo "[pvp] limite (evento proximo ou 00:00) — a parar"
      break
    fi

    # Tenta entrar — max 3 tentativas
    local tries=0 entered=0
    while [ "$tries" -lt 3 ] && [ "$(_pvp_now)" -lt "$cutoff" ]; do
      tries=$(( tries + 1 ))
      echo "[pvp] tentativa $tries/3"

      if ! _pvp_join; then
        echo "[pvp] sem joinLink"
        break
      fi

      if _pvp_wait_start 40; then
        entered=1
        break
      else
        echo "[pvp] batalha nao iniciou — a sair"
        _pvp_leave
        echo "[pvp] aguarda 60s"
        sleep 30s
      fi
    done

    [ "$entered" -eq 1 ] || { echo "[pvp] sem batalha"; break; }

    _pvp_fight "$cutoff"
    fought=$(( fought + 1 ))
    PVP_DONE=$(( PVP_DONE + 1 ))
    _pvp_save_state
    echo "[pvp] batalhas ($per): $PVP_DONE/$PVP_QUOTA"
    sleep 3s
  done

  s=$(pvp_secs_to_slot)
  echo "[pvp] sessao concluida ($fought batalha(s))${s:+ | proximo slot em $(( s / 60 )) min}"
}

_pvp_join() {
  fetch_page "/pvp"
  if ! _session_active; then return 1; fi

  # joinLink — dois padroes possiveis
  local join
  join=$(grep -o -E \
    'pvp[^"]*\?[0-9]+-[0-9]+\.ILinkListener-joinLink' \
    "$SRC" | head -n1)

  [ -z "$join" ] && return 1

  echo "[pvp] a aplicar: $join"
  fetch_page "$join"
  sleep_rand 500 800
  return 0
}

_pvp_wait_start() {
  local max_wait="$1"
  local elapsed=0
  echo "[pvp] a aguardar inicio (max ${max_wait}s)..."

  while [ "$elapsed" -lt "$max_wait" ]; do
    # Batalha activa?
    if grep -q 'attackRegularShellLink' "$SRC" 2>/dev/null; then
      echo "[pvp] batalha iniciada!"
      return 0
    fi

    # Refresh na fila
    local ref
    ref=$(grep -o -E \
      'pvp[^"]*\?[0-9]+-[0-9]+\.ILinkListener-refreshLink' \
      "$SRC" | head -n1)
    [ -n "$ref" ] && fetch_page "$ref" || fetch_page "/pvp"

    sleep 5s
    elapsed=$(( elapsed + 5 ))
  done

  return 1
}

_pvp_leave() {
  local escape
  escape=$(grep -o -E \
    'pvp[^"]*\?[0-9]+-[0-9]+\.ILinkListener-escapeLink' \
    "$SRC" | head -n1)
  [ -n "$escape" ] && fetch_page "$escape" && sleep 2s
}

_pvp_fight() {
  local cutoff="${1:-0}" cut=0
  local shots=0
  local timeout=$(( $(date +%s) + 600 ))
  if [ "$cutoff" -gt 0 ] && [ "$cutoff" -lt "$timeout" ]; then
    timeout="$cutoff"; cut=1
  fi
  local hp_max=""
  local last_repair=0
  local last_maneuver=0
  local repair_threshold=30

  echo "[pvp] em combate"

  while [ "$(date +%s)" -lt "$timeout" ]; do
    _session_active || break

    local atk repair maneuver escape
    atk=$(grep -o -E \
      'pvp[^"]*\?[0-9]+-[0-9]+\.ILinkListener-attackRegularShellLink' \
      "$SRC" | head -n1)
    repair=$(grep -o -E \
      'pvp[^"]*\?[0-9]+-[0-9]+\.ILinkListener-repairLink' \
      "$SRC" | head -n1)
    maneuver=$(grep -o -E \
      'pvp[^"]*\?[0-9]+-[0-9]+\.ILinkListener-maneuverLink' \
      "$SRC" | head -n1)
    escape=$(grep -o -E \
      'pvp[^"]*\?[0-9]+-[0-9]+\.ILinkListener-escapeLink' \
      "$SRC" | head -n1)

    # Fim de batalha
    [ -z "$atk" ] && [ -z "$escape" ] && {
      echo "[pvp] batalha terminou ($shots disparos)"
      break
    }

    # HP via funcao unificada (value-block — pvp usa mesmo padrao que assault)
    local hp_now
    hp_now=$(get_player_hp "value-block")
    [ -z "$hp_max" ] && [ -n "$hp_now" ] && hp_max="$hp_now"

    local now=$(date +%s)
    local since_repair=$(( now - last_repair ))
    local since_maneuver=$(( now - last_maneuver ))

    local hp_pct=""
    if [ -n "$hp_now" ] && [ "${hp_max:-0}" -gt 0 ] 2>/dev/null; then
      hp_pct=$(awk -v n="$hp_now" -v m="$hp_max" \
        'BEGIN{printf"%.0f",n/m*100}' 2>/dev/null)
    elif [ -z "$hp_now" ]; then
      echo "[pvp] AVISO: HP nao detectado"
    fi

    # REPAIR: HP <= 30%, tenta de 5 em 5s
    if [ -n "$hp_pct" ] && \
       [ "$hp_pct" -le "$repair_threshold" ] && \
       [ "$since_repair" -ge 5 ] 2>/dev/null; then
      last_repair=$now
      if [ -n "$repair" ]; then
        echo "[pvp] REPAIR HP: $hp_now (${hp_pct}%)"
        fetch_page_fast "$repair"
        continue
      fi
    fi

    # ── MANOBRA: apos receber dano ────────────────────────────
    if [ -n "$maneuver" ] && [ "$since_maneuver" -ge 20 ] 2>/dev/null; then
      if grep -q 'causou-lhe danos' "$SRC" 2>/dev/null; then
        echo "[pvp] manobra"
        fetch_page_fast "$maneuver"
        last_maneuver=$now
        continue
      fi
    fi

    # ── DISPARO: 6s fixos ─────────────────────────────────────
    [ -z "$atk" ] && { sleep 1s; continue; }
    sleep 6s
    fetch_page_fast "$atk"
    shots=$(( shots + 1 ))
    echo "[pvp] #${shots} | HP: ${hp_now:-?} (${hp_pct:-?}%)"

  done

  if [ "$cut" -eq 1 ] && [ "$(date +%s)" -ge "$timeout" ]; then
    echo "[pvp] limite do proximo evento — a sair da batalha"
    _pvp_leave
  fi

  echo "[pvp] fim: $shots disparos"
}
