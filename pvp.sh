#!/bin/bash
# pvp.sh — PvP v4.0.0
#
# QUOTA DIARIA: 30 batalhas = 10 manha + 10 tarde + 10 noite (hora do JOGO).
#   manha : da 1a batalha do dia (primeiro evento) ate 12:00
#   tarde : 12:00 ate 18:00
#   noite : 18:00 ate 00:00
# As batalhas sao espalhadas pelo periodo, em sessoes de PVP_SESSION batalhas
# com intervalos variaveis (aleatorios), entre os eventos.
#
# REGRAS:
#   - nunca antes da primeira batalha/evento do dia
#   - nunca depois das 00:00 (hora do jogo)
#   - nao inicia batalha a menos de PVP_STOP_BEFORE min do inicio de QUALQUER
#     evento e sai da batalha em curso nesse limite
#   - guerra/disputa/pve tem prioridade (o run.sh trata-os antes do PvP)
#   - quota nao usada num periodo nao passa para o seguinte
#
# Configuravel no config.cfg da conta (formato shell, com aspas):
#   PVP_TZ="Europe/Lisbon"          # fuso do JOGO (confirme)
#   PVP_EVENTS="06:57 08:57 ..."    # horas de inicio dos eventos (hora do jogo)
#   PVP_QUOTA=10                    # batalhas por periodo
#   PVP_SESSION=2                   # batalhas por sessao
#   PVP_STOP_BEFORE=5               # minutos antes de qualquer evento
#   PVP_MORNING_END=12  PVP_AFTERNOON_END=18
#
# Disparo: 6s fixos | Repair: HP <= 30% | Manobra: quando recebe dano
# FILA: aplica -> espera 50s -> se nao iniciar, sai, 1 min, tenta (max 3x)

PVP_TZ="${PVP_TZ:-Europe/Lisbon}"
# PvE 06:57..21:57 | Disputa 11:20 15:20 21:20 | Guerra 18:20 (ou 19:20)
PVP_EVENTS="${PVP_EVENTS:-06:57 08:57 10:57 11:20 12:57 14:57 15:20 16:57 18:20 18:57 19:20 21:20 21:57}"
PVP_QUOTA="${PVP_QUOTA:-10}"
PVP_SESSION="${PVP_SESSION:-2}"
PVP_STOP_BEFORE="${PVP_STOP_BEFORE:-5}"
PVP_MORNING_END="${PVP_MORNING_END:-12}"
PVP_AFTERNOON_END="${PVP_AFTERNOON_END:-18}"

PVP_DAY=""; PVP_PER=""; PVP_DONE=0; PVP_NEXT=0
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

# epoch -> minutos do dia (hora do jogo)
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

# Periodo actual: m | t | n | vazio (fora do horario permitido)
_pvp_period() {
  local now="$1" mnow first
  mnow=$(_pvp_minute "$now")
  first=$(_pvp_first_event_min)
  if   [ "$mnow" -lt "$first" ]; then echo ""
  elif [ "$mnow" -lt $(( PVP_MORNING_END * 60 )) ]; then echo "m"
  elif [ "$mnow" -lt $(( PVP_AFTERNOON_END * 60 )) ]; then echo "t"
  else echo "n"
  fi
}

# Epoch em que o periodo termina
_pvp_period_end() {
  local now="$1" per="$2" day
  day=$(_pvp_date -d "@$now" +%F)
  case "$per" in
    m) _pvp_date -d "$day ${PVP_MORNING_END}:00" +%s ;;
    t) _pvp_date -d "$day ${PVP_AFTERNOON_END}:00" +%s ;;
    *) _pvp_date -d "$day +1 day" +%s ;;
  esac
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
  v=$(grep '^NEXT=' "$f" | head -n1); PVP_NEXT="${v#NEXT=}"
  [[ "$PVP_DONE" =~ ^[0-9]+$ ]] || PVP_DONE=0
  [[ "$PVP_NEXT" =~ ^[0-9]+$ ]] || PVP_NEXT=0
}

_pvp_save_state() {
  printf 'DAY=%s\nPER=%s\nDONE=%s\nNEXT=%s\n' \
    "$PVP_DAY" "$PVP_PER" "$PVP_DONE" "$PVP_NEXT" > "$(_pvp_state_file)"
}

# Proxima sessao: 50%-90% do intervalo medio que sobra no periodo (variavel)
_pvp_schedule_next() {
  local now="$1" per="$2" pend left sessions avail gap
  pend=$(_pvp_period_end "$now" "$per")
  left=$(( PVP_QUOTA - PVP_DONE ))
  [ "$left" -le 0 ] && { PVP_NEXT="$pend"; return; }
  sessions=$(( (left + PVP_SESSION - 1) / PVP_SESSION ))
  avail=$(( pend - now - 600 ))
  [ "$avail" -lt 120 ] && avail=120
  gap=$(( avail / sessions * (50 + RANDOM % 41) / 100 ))
  [ "$gap" -lt 120 ] && gap=120
  PVP_NEXT=$(( now + gap ))
}

pvp_mode() {
  [ "$FUNC_pvp" = "n" ] && return 0
  _pvp_load_state

  local now per day cutoff
  now=$(_pvp_now)
  per=$(_pvp_period "$now")
  [ -z "$per" ] && return 0
  day=$(_pvp_date -d "@$now" +%F)

  # Novo dia ou novo periodo: zera contagem e sorteia a 1a sessao
  if [ "$day" != "$PVP_DAY" ] || [ "$per" != "$PVP_PER" ]; then
    PVP_DAY="$day"; PVP_PER="$per"; PVP_DONE=0
    PVP_NEXT=$(( now + RANDOM % 600 ))
    _pvp_save_state
    echo "[pvp] periodo $per ($day) — quota $PVP_QUOTA"
  fi

  [ "$PVP_DONE" -ge "$PVP_QUOTA" ] && return 0
  [ "$now" -lt "$PVP_NEXT" ] && return 0

  cutoff=$(_pvp_cutoff "$now")
  [ "$now" -ge "$cutoff" ] && return 0

  echo "[pvp] sessao ($per) | feitas $PVP_DONE/$PVP_QUOTA"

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

      if _pvp_wait_start 50; then
        entered=1
        break
      else
        echo "[pvp] batalha nao iniciou — a sair"
        _pvp_leave
        echo "[pvp] aguarda 60s"
        sleep 60s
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

  now=$(_pvp_now)
  if [ "$fought" -eq 0 ]; then
    PVP_NEXT=$(( now + 300 ))     # nada feito: tenta de novo em 5 min
  else
    _pvp_schedule_next "$now" "$per"
  fi
  _pvp_save_state
  echo "[pvp] proxima sessao ~$(_pvp_date -d "@$PVP_NEXT" +%H:%M) (hora do jogo)"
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
