#!/bin/bash
# assault.sh — Missao Especial v5.0.0
#
# Fixes v5.0.0:
#   + HP: usa rate-block para encontrar HP do jogador (nao do alvo)
#   + Repair a 20% HP
#   + Loop de combate mais robusto — nao sai se atk desaparece temporariamente
#   + fetch com path /company/ correcto em todos os links
#   + Debug de atk apos cada disparo

# ============================================================
# v6.0.0
#   + Recarga: grava a hora da ultima destruicao (20h) e so volta a tentar depois
#   + Plano de grupo (multi-contas): contas com poder < 2500 da mesma divisao
#     atacam juntas todos os dias as 10:45 (hora do jogo); o lider inicia
#   + Luta para antes do proximo evento (ASSAULT_STOP_BEFORE min)
#
# Config (config.cfg, com aspas):
#   ASSAULT_GROUP=y            plano de grupo ligado
#   ASSAULT_GROUP_TIME="10:45" hora do jogo
#   ASSAULT_GROUP_MAX_POWER=2500
#   ASSAULT_COOLDOWN_H=20
#   ASSAULT_GROUP_WAIT=150     s que o lider espera pelos membros
#   ASSAULT_GROUP_GRACE=6      min de tolerancia para conta atrasada
#   ASSAULT_STOP_BEFORE=1      min antes do proximo evento (0 desliga)
#   DIV_RANK="general"         (opcional) forca a patente desta conta
#   DIV_EXP=12345              (opcional) forca a experiencia desta conta
# ============================================================

ASSAULT_LAST_DESTROY=0   # epoch da ultima destruicao (so uma; a nova apaga a anterior)
ASSAULT_NEXT=0           # nao verificar antes deste epoch
ASSAULT_LAST_FIGHT=0     # epoch do fim da ultima luta
ASSAULT_GROUP_DAY=""     # dia (hora do jogo) em que o plano de grupo ja correu
ASSAULT_GROUP_ACTIVE=0
_AS_LOADED=0
_AS_PROBING=0
_AS_PUB_TS=0
_AS_DIVKEY=""
_AS_MSG_TS=0

_as_now() { echo "${AS_NOW_OVERRIDE:-$(date +%s)}"; }

_as_shared_dir() { echo "${WT_HOME:-$HOME/.wartank}/shared/assault"; }
_as_state_file() { echo "${TMP:-.}/assault_state"; }

_as_load_state() {
  [ "$_AS_LOADED" = "1" ] && return
  _AS_LOADED=1
  local f v
  f=$(_as_state_file)
  [ -f "$f" ] || return
  v=$(grep '^LAST_DESTROY=' "$f" | head -n1); ASSAULT_LAST_DESTROY="${v#LAST_DESTROY=}"
  v=$(grep '^NEXT=' "$f" | head -n1);         ASSAULT_NEXT="${v#NEXT=}"
  v=$(grep '^LAST_FIGHT=' "$f" | head -n1);   ASSAULT_LAST_FIGHT="${v#LAST_FIGHT=}"
  v=$(grep '^GROUP_DAY=' "$f" | head -n1);    ASSAULT_GROUP_DAY="${v#GROUP_DAY=}"
  [[ "$ASSAULT_LAST_DESTROY" =~ ^[0-9]+$ ]] || ASSAULT_LAST_DESTROY=0
  [[ "$ASSAULT_NEXT" =~ ^[0-9]+$ ]]         || ASSAULT_NEXT=0
  [[ "$ASSAULT_LAST_FIGHT" =~ ^[0-9]+$ ]]   || ASSAULT_LAST_FIGHT=0
}

_as_save_state() {
  printf 'LAST_DESTROY=%s\nNEXT=%s\nLAST_FIGHT=%s\nGROUP_DAY=%s\n' \
    "$ASSAULT_LAST_DESTROY" "$ASSAULT_NEXT" "$ASSAULT_LAST_FIGHT" "$ASSAULT_GROUP_DAY" \
    > "$(_as_state_file)"
}

# ── Recarga: 20h depois da ultima destruicao ────────────────
_as_ready_epoch() {
  local last="$ASSAULT_LAST_DESTROY" shared f
  if [ -n "$_AS_DIVKEY" ]; then
    f="$(_as_shared_dir)/$_AS_DIVKEY/last_destroy"
    if [ -f "$f" ]; then
      shared=$(cat "$f" 2>/dev/null)
      [[ "$shared" =~ ^[0-9]+$ ]] && [ "$shared" -gt "$last" ] && last="$shared"
    fi
  fi
  [ "$last" -le 0 ] && { echo 0; return; }
  echo $(( last + ${ASSAULT_COOLDOWN_H:-20} * 3600 ))
}

_as_in_cooldown() {
  local now="$1" ready
  ready=$(_as_ready_epoch)
  if [ "$now" -lt "$ready" ]; then
    if [ $(( now - _AS_MSG_TS )) -ge 1800 ]; then
      _AS_MSG_TS="$now"
      echo "[assault] em recarga ate $(_pvp_date -d "@$ready" +%H:%M) (hora do jogo)"
    fi
    return 0
  fi
  return 1
}

# Grava a destruicao (apaga a anterior) — local e partilhado na divisao
_as_record_destroy() {
  local t="$1" f
  ASSAULT_LAST_DESTROY="$t"
  ASSAULT_NEXT=0
  _as_save_state
  if [ -n "$_AS_DIVKEY" ]; then
    f="$(_as_shared_dir)/$_AS_DIVKEY"
    mkdir -p "$f" && printf '%s\n' "$t" > "$f/last_destroy"
  fi
  echo "[assault] destruicao gravada: $(_pvp_date -d "@$t" '+%F %H:%M') — recarga ${ASSAULT_COOLDOWN_H:-20}h"
}

# Abrigo indisponivel (sem joinLink / estado desconhecido apos join)
_as_mark_unavailable() {
  local now
  now=$(_as_now)
  if [ "$ASSAULT_LAST_FIGHT" -gt 0 ] && [ $(( now - ASSAULT_LAST_FIGHT )) -lt 1800 ]; then
    # Acabamos de lutar e ja nao da para entrar => foi destruido na luta
    _as_record_destroy "$ASSAULT_LAST_FIGHT"
  else
    ASSAULT_NEXT=$(( now + 3600 ))
    _as_save_state
    echo "[assault] abrigo indisponivel — nova verificacao em 1h"
  fi
}

# Fim de luta: guarda a hora; no plano de grupo confirma logo se foi destruido
_assault_finish() {
  local shots="$1"
  if [ "${shots:-0}" -ge 1 ] 2>/dev/null; then
    ASSAULT_LAST_FIGHT=$(_as_now)
    _as_save_state
  fi
  if [ "$ASSAULT_GROUP_ACTIVE" = "1" ] && [ "$_AS_PROBING" = "0" ] && \
     [ "${shots:-0}" -ge 1 ] 2>/dev/null; then
    _AS_PROBING=1
    echo "[assault] a confirmar estado do abrigo"
    _assault_run
    _AS_PROBING=0
  fi
}

# Epoch limite da luta: proximo evento - ASSAULT_STOP_BEFORE (0 = sem limite)
_as_cap() {
  local stop="${ASSAULT_STOP_BEFORE:-1}" now day ev t best=""
  if ! [ "$stop" -gt 0 ] 2>/dev/null; then echo 0; return; fi
  now=$(_as_now)
  day=$(_pvp_date -d "@$now" +%F)
  for ev in $PVP_EVENTS; do
    t=$(_pvp_date -d "$day $ev" +%s 2>/dev/null) || continue
    [ "$t" -le "$now" ] && continue
    if [ -z "$best" ] || [ "$t" -lt "$best" ]; then best="$t"; fi
  done
  [ -n "$best" ] && echo $(( best - stop * 60 )) || echo 0
}

# ── Plano de grupo: informacao partilhada entre contas ───────
_as_rank_weight() {
  local r
  r=$(printf '%s' "$1" | tr 'A-Z' 'a-z' | sed 's/[íì]/i/g;s/[ãáâà]/a/g;s/[éê]/e/g;s/[óô]/o/g;s/ú/u/g;s/ç/c/g')
  case "$r" in
    *lider*|*leader*|*comandante*|*chefe*) echo 100 ;;
    *adjunto*|*vice*|*deputy*)             echo 90 ;;
    *general*)                             echo 80 ;;
    *coronel*)                             echo 70 ;;
    *major*)                               echo 60 ;;
    *capitao*)                             echo 50 ;;
    *tenente*)                             echo 40 ;;
    *sargento*)                            echo 30 ;;
    *cabo*)                                echo 20 ;;
    *soldado*|*recruta*|*novato*)          echo 10 ;;
    *)                                     echo 0 ;;
  esac
}

# Publica (a cada 5 min) divisao, patente, nivel e se a conta e "fraca"
_as_publish_info() {
  local now f divname key rank rankw weak name slug dir lvl
  now=$(_as_now)
  [ $(( now - _AS_PUB_TS )) -lt 300 ] && return 0
  f="$TMP/company_page.html"
  [ -s "$f" ] || return 0

  divname=$(grep -o -E 'class="green2"[^>]*>[^<]+' "$f" | sed 's/.*">//' | head -n1)
  [ -z "$divname" ] && return 0
  key="$(printf '%s' "$divname" | tr -c 'A-Za-z0-9' '_' | cut -c1-24)_$(printf '%s' "$divname" | cksum | cut -d' ' -f1)"

  rank="${DIV_RANK:-}"
  if [ -z "$rank" ] && [ -n "$PLAYER_ID" ]; then
    rank=$(grep -o -E "ID ${PLAYER_ID}\)[ ,]*[^<(]{2,25}" "$f" | head -n1 \
      | sed -E "s/^ID ${PLAYER_ID}\)[ ,]*//")
  fi
  rankw=$(_as_rank_weight "$rank")

  weak=0
  if [[ "$TANK_POWER" =~ ^[0-9]+$ ]] && \
     [ "$TANK_POWER" -lt "${ASSAULT_GROUP_MAX_POWER:-2500}" ]; then weak=1; fi
  [ "$FUNC_assault" = "y" ] || weak=0
  [ "${ASSAULT_GROUP:-y}" = "y" ] || weak=0

  name="${WT_ACCOUNT:-${PLAYER_ID:-conta}}"
  slug=$(printf '%s' "$name" | tr -c 'A-Za-z0-9_.-' '_')
  lvl="${DIV_EXP:-${PLAYER_LEVEL:-0}}"
  dir="$(_as_shared_dir)/$key"
  mkdir -p "$dir" || return 0
  printf 'TS=%s\nNAME=%s\nWEAK=%s\nRANKW=%s\nRANK=%s\nEXP=%s\nPOWER=%s\n' \
    "$now" "$name" "$weak" "$rankw" "$rank" "$lvl" "${TANK_POWER:-}" > "$dir/$slug.info"
  _AS_DIVKEY="$key"
  _AS_PUB_TS="$now"
}

# Membros do grupo (contas fracas, mesma divisao, info recente): rankw<TAB>exp<TAB>nome
_as_members() {
  [ -n "$_AS_DIVKEY" ] || return 0
  local now fi ts weak rw ex nm
  now=$(_as_now)
  for fi in "$(_as_shared_dir)/$_AS_DIVKEY"/*.info; do
    [ -f "$fi" ] || continue
    ts=$(grep '^TS=' "$fi" | head -n1);     ts="${ts#TS=}"
    weak=$(grep '^WEAK=' "$fi" | head -n1); weak="${weak#WEAK=}"
    [[ "$ts" =~ ^[0-9]+$ ]] || continue
    [ $(( now - ts )) -le 1200 ] || continue
    [ "$weak" = "1" ] || continue
    rw=$(grep '^RANKW=' "$fi" | head -n1);  rw="${rw#RANKW=}"
    ex=$(grep '^EXP=' "$fi" | head -n1);    ex="${ex#EXP=}"
    nm=$(grep '^NAME=' "$fi" | head -n1);   nm="${nm#NAME=}"
    printf '%s\t%s\t%s\n' "${rw:-0}" "${ex:-0}" "$nm"
  done
}

# Lider: maior patente > maior experiencia > nome
_as_leader() {
  _as_members | sort -t$'\t' -k1,1nr -k2,2nr -k3,3 | head -n1 | cut -f3
}

# Esta conta faz parte de um grupo (fraca + pelo menos 1 parceira)?
_as_group_eligible() {
  [ "${ASSAULT_GROUP:-y}" = "y" ] || return 1
  [ -n "$_AS_DIVKEY" ] || return 1
  local me n
  me="${WT_ACCOUNT:-${PLAYER_ID:-conta}}"
  _as_members | cut -f3 | grep -qxF -- "$me" || return 1
  n=$(_as_members | wc -l)
  [ "$n" -ge 2 ]
}

_as_group_slot_epoch() {
  local now="$1" day
  day=$(_pvp_date -d "@$now" +%F)
  _pvp_date -d "$day ${ASSAULT_GROUP_TIME:-10:45}" +%s
}

# Segundos ate ao plano de grupo (vazio se nao aplicavel) — usado no func_sleep
assault_secs_to_slot() {
  [ "$FUNC_assault" = "y" ] || return 0
  _as_group_eligible || return 0
  _as_load_state
  local now slot day
  now=$(_as_now)
  day=$(_pvp_date -d "@$now" +%F)
  [ "$ASSAULT_GROUP_DAY" = "$day" ] && return 0
  slot=$(_as_group_slot_epoch "$now")
  [ "$slot" -gt "$now" ] && echo $(( slot - now ))
}

# Chamado a cada ciclo (antes da manutencao): publica info e dispara o plano de grupo
assault_group_tick() {
  [ "$FUNC_assault" = "y" ] || return 0
  [ "${ASSAULT_GROUP:-y}" = "y" ] || return 0
  _as_load_state
  _as_publish_info
  _as_group_eligible || return 0

  local now day slot grace leader n
  now=$(_as_now)
  day=$(_pvp_date -d "@$now" +%F)
  slot=$(_as_group_slot_epoch "$now")
  grace=$(( ${ASSAULT_GROUP_GRACE:-6} * 60 ))
  [ "$now" -ge "$slot" ] && [ $(( now - slot )) -lt "$grace" ] || return 0
  [ "$ASSAULT_GROUP_DAY" = "$day" ] && return 0

  ASSAULT_GROUP_DAY="$day"
  _as_save_state

  if _as_in_cooldown "$now"; then return 0; fi

  leader=$(_as_leader)
  n=$(_as_members | wc -l)
  echo "[assault-grupo] ${ASSAULT_GROUP_TIME:-10:45} | membros: $n | lider: $leader"
  ASSAULT_GROUP_ACTIVE=1
  _AS_PROBING=0
  _assault_run
  ASSAULT_GROUP_ACTIVE=0
}

# ── Modo normal (manutencao): contas fortes ou sem parceiras ──
assault_mode() {
  [ "$FUNC_assault" = "n" ] && return 0
  _as_load_state
  local now
  now=$(_as_now)

  _as_in_cooldown "$now" && return 0
  [ "$now" -lt "$ASSAULT_NEXT" ] && return 0

  # Conta fraca com parceiras: so ataca no horario fixo do grupo
  _as_group_eligible && return 0

  ASSAULT_GROUP_ACTIVE=0
  _assault_run
}

_assault_run() {
  echo "[assault] verificar"

  fetch_page "/company/assault"
  if ! _session_active; then return; fi

  # Debug: guarda pagina e mostra links
  cp "$SRC" "$TMP/assault_page.html" 2>/dev/null
  echo "[assault] pagina guardada em $TMP/assault_page.html"
  echo "[assault] links encontrados:"
  grep -o -E 'assault\?[^"]+' "$SRC" | head -10 | sed 's/^/  /'

  # Estado 1: combate activo
  if grep -q 'control-buttons-attackRegularShellLink' "$SRC" 2>/dev/null; then
    echo "[assault] estado: combate"
    _assault_fight; return
  fi

  # Estado 2: contagem regressiva
  if grep -q 'control-banner-refresh' "$SRC" 2>/dev/null; then
    echo "[assault] estado: contagem"
    _assault_wait_countdown; return
  fi

  # Estado 3: lobby
  if grep -q 'overview-startBattleLink\|overview-refreshLink\|overview-unapplyLink' \
     "$SRC" 2>/dev/null; then
    echo "[assault] estado: lobby"
    _assault_lobby; return
  fi

  # Estado 4: lista de missoes
  if grep -q 'allAssaults-assaults' "$SRC" 2>/dev/null; then
    _assault_join; return
  fi

  echo "[assault] sem missao disponivel"
}

# ── Join: entra no Abrigo (por imagem Blindage.png) ──────────
_assault_join() {
  local join_link

  # Blindage.png = imagem do Abrigo Subterraneo (ASCII, sem problemas de encoding)
  join_link=$(grep -B1 'Blindage' "$SRC" 2>/dev/null \
    | grep -o -E \
      'assault\?[0-9]+-[0-9]+\.ILinkListener-allAssaults-assaults-[0-9]+-joinLink' \
    | head -n1)

  # Fallback: ultimo joinLink da lista (Abrigo e sempre o ultimo)
  [ -z "$join_link" ] && \
    join_link=$(grep -o -E \
      'assault\?[0-9]+-[0-9]+\.ILinkListener-allAssaults-assaults-[0-9]+-joinLink' \
      "$SRC" | tail -n1)

  if [ -z "$join_link" ]; then
    echo "[assault] sem joinLink"
    echo "[assault] links: $(grep -o -E 'assault\?[^"]+' "$SRC" | head -5 | tr '\n' ' ')"
    _as_mark_unavailable
    return
  fi

  echo "[assault] a entrar: $join_link"
  fetch_page "/company/$join_link"
  sleep_rand 1000 1500

  # Debug apos join
  cp "$SRC" "$TMP/assault_after_join.html" 2>/dev/null
  echo "[assault] links apos join:"
  grep -o -E 'assault\?[^"]+' "$SRC" | head -10 | sed 's/^/  /'

  # Re-detecta estado (5 tentativas)
  local tries=0
  while [ "$tries" -lt 5 ]; do
    if grep -q 'control-buttons-attackRegularShellLink' "$SRC" 2>/dev/null; then
      echo "[assault] estado: combate"; _assault_fight; return
    elif grep -q 'control-banner-refresh' "$SRC" 2>/dev/null; then
      echo "[assault] estado: contagem"; _assault_wait_countdown; return
    elif grep -q 'overview-startBattleLink\|overview-refreshLink\|overview-unapplyLink' \
         "$SRC" 2>/dev/null; then
      echo "[assault] estado: lobby"; _assault_lobby; return
    fi
    tries=$(( tries + 1 ))
    echo "[assault] aguarda ($tries/5): $(grep -o -E 'assault\?[^"]+' "$SRC" | head -2 | tr '\n' ' ')"
    sleep 3s
    fetch_page "/company/assault"
  done
  echo "[assault] estado desconhecido apos join"
  _as_mark_unavailable
}

# ── Lobby: aguarda membros e inicia ──────────────────────────
# ── Lobby do plano de grupo: o lider espera os membros e inicia ──
_assault_lobby_group() {
  local me leader expected now wait_s start_at fallback_at hard
  me="${WT_ACCOUNT:-${PLAYER_ID:-conta}}"
  leader=$(_as_leader)
  expected=$(_as_members | wc -l)
  now=$(_as_now)
  wait_s="${ASSAULT_GROUP_WAIT:-150}"
  start_at=$(( now + wait_s ))
  fallback_at=$(( start_at + 60 ))
  hard=$(( now + wait_s + 240 ))
  local am_leader=0 last_cur=""
  [ "$leader" = "$me" ] && am_leader=1
  echo "[assault-grupo] lobby | lider: $leader | esperados: $expected | eu lider: $am_leader"

  while [ "$(_as_now)" -lt "$hard" ]; do
    if grep -q 'control-buttons-attackRegularShellLink' "$SRC" 2>/dev/null; then
      echo "[assault-grupo] combate iniciado"; _assault_fight; return
    fi
    if grep -q 'control-banner-refresh' "$SRC" 2>/dev/null; then
      echo "[assault-grupo] contagem"; _assault_wait_countdown; return
    fi

    local members cur start_link ref t
    members=$(grep -o -E 'Tanquistas: [0-9]+ de [0-9]+' "$SRC" | head -n1)
    cur=$(echo "$members" | grep -o -E '[0-9]+' | head -n1)
    start_link=$(grep -o -E \
      'assault\?[0-9]+-[0-9]+\.ILinkListener-overview-startBattleLink' \
      "$SRC" | head -n1)
    t=$(_as_now)

    if [ -n "$start_link" ]; then
      if [ "$am_leader" = "1" ] && \
         { [ "${cur:-0}" -ge "$expected" ] 2>/dev/null || [ "$t" -ge "$start_at" ]; }; then
        echo "[assault-grupo] lider inicia (${cur:-?}/$expected)"
      elif [ "$am_leader" = "0" ] && [ "$t" -ge "$fallback_at" ]; then
        echo "[assault-grupo] lider ausente — a iniciar (${cur:-?}/$expected)"
      else
        start_link=""
      fi
      if [ -n "$start_link" ]; then
        fetch_page "/company/$start_link"
        sleep_rand 1000 2000
        if grep -q 'control-buttons-attackRegularShellLink' "$SRC" 2>/dev/null; then
          _assault_fight
        elif grep -q 'control-banner-refresh' "$SRC" 2>/dev/null; then
          _assault_wait_countdown
        fi
        return
      fi
    fi

    if [ "${cur:-0}" != "$last_cur" ]; then
      echo "[assault-grupo] aguarda (${cur:-0}/$expected)"
      last_cur="${cur:-0}"
    fi
    ref=$(grep -o -E \
      'assault\?[0-9]+-[0-9]+\.ILinkListener-overview-refreshLink' \
      "$SRC" | head -n1)
    [ -n "$ref" ] && fetch_page "/company/$ref" || fetch_page "/company/assault"
    sleep 5s
  done

  echo "[assault-grupo] timeout — a rejeitar"
  local unapply
  unapply=$(grep -o -E \
    'assault\?[0-9]+-[0-9]+\.ILinkListener-overview-unapplyLink' \
    "$SRC" | head -n1)
  [ -n "$unapply" ] && fetch_page "/company/$unapply"
}

_assault_lobby() {
  if [ "$ASSAULT_GROUP_ACTIVE" = "1" ]; then _assault_lobby_group; return; fi
  local min_members="${ASSAULT_MIN_MEMBERS:-1}"
  local timeout=$(( $(date +%s) + 180 ))
  echo "[assault] lobby — min membros: $min_members"

  while [ "$(date +%s)" -lt "$timeout" ]; do
    local objective members current_members start_link ref

    objective=$(grep -o -E 'Objetivo: [^<]+' "$SRC" | sed 's/Objetivo: //' | head -n1)
    members=$(grep -o -E 'Tanquistas: [0-9]+ de [0-9]+' "$SRC" | head -n1)
    current_members=$(echo "$members" | grep -o -E '[0-9]+' | head -n1)
    start_link=$(grep -o -E \
      'assault\?[0-9]+-[0-9]+\.ILinkListener-overview-startBattleLink' \
      "$SRC" | head -n1)

    echo "[assault] ${objective:-?} | ${members:-?}"

    if [ -n "$current_members" ] && \
       [ "$current_members" -ge "$min_members" ] 2>/dev/null; then
      if [ -n "$start_link" ]; then
        echo "[assault] $current_members membros — a iniciar"
        fetch_page "/company/$start_link"
        sleep_rand 1000 2000
        if grep -q 'control-buttons-attackRegularShellLink' "$SRC" 2>/dev/null; then
          _assault_fight
        elif grep -q 'control-banner-refresh' "$SRC" 2>/dev/null; then
          _assault_wait_countdown
        fi
        return
      fi
    else
      echo "[assault] aguarda membros (${current_members:-0}/$min_members)"
    fi

    ref=$(grep -o -E \
      'assault\?[0-9]+-[0-9]+\.ILinkListener-overview-refreshLink' \
      "$SRC" | head -n1)
    [ -n "$ref" ] && fetch_page "/company/$ref"
    sleep 15s
  done

  echo "[assault] timeout — a rejeitar"
  local unapply
  unapply=$(grep -o -E \
    'assault\?[0-9]+-[0-9]+\.ILinkListener-overview-unapplyLink' \
    "$SRC" | head -n1)
  [ -n "$unapply" ] && fetch_page "/company/$unapply"
}

# ── Contagem regressiva ───────────────────────────────────────
_assault_wait_countdown() {
  local timeout=$(( $(date +%s) + 60 ))
  echo "[assault] contagem regressiva..."
  while [ "$(date +%s)" -lt "$timeout" ]; do
    if grep -q 'control-buttons-attackRegularShellLink' "$SRC" 2>/dev/null; then
      echo "[assault] combate iniciado"; _assault_fight; return
    fi
    local countdown
    countdown=$(grep -o -E 'ficam [0-9]+ segundo' "$SRC" \
      | grep -o -E '[0-9]+' | head -n1)
    echo "[assault] ${countdown:-?}s..."
    local ref
    ref=$(grep -o -E \
      'assault\?[0-9]+-[0-9]+\.ILinkListener-control-banner-refresh' \
      "$SRC" | head -n1)
    [ -n "$ref" ] && fetch_page "/company/$ref" || fetch_page "/company/assault"
    sleep 3s
  done
  echo "[assault] timeout na contagem"
}

# ── HP do jogador no assault ──────────────────────────────────
# O alvo (Abrigo) tem HP como percentagem (ex: 59%)
# O jogador tem HP como numero absoluto (ex: 2876)
# Identificado pela classe rate-block no td adjacente
_assault_get_hp() {
  local hp
  # Apanha o value-block que segue um td com rate-block (painel do jogador)
  hp=$(grep -A5 'rate-block' "$SRC" 2>/dev/null \
    | grep -o -E '<span><span>[0-9]+' \
    | grep -o -E '[0-9]+' | tail -n1)

  # Fallback: qualquer numero > 100 num value-block (HP real, nao percentagem)
  [ -z "$hp" ] && \
    hp=$(grep -o -E '<span><span>[0-9]+</span>' "$SRC" \
      | grep -o -E '[0-9]+' \
      | awk '$1+0 > 100' | head -n1)

  echo "$hp"
}

# ── Loop de combate ───────────────────────────────────────────
_assault_fight() {
  local shots=0
  local timeout=$(( $(date +%s) + 600 ))
  local cap
  cap=$(_as_cap)
  if [ "$cap" -gt 0 ] && [ "$cap" -lt "$timeout" ]; then
    timeout="$cap"
    echo "[assault] luta limitada ao proximo evento ($(_pvp_date -d "@$cap" +%H:%M))"
  fi
  local hp_max=""
  local last_repair=0
  local repair_retry=5
  local repair_threshold=20
  local miss=0  # contador de vezes sem link de ataque

  hp_max=$(_assault_get_hp)
  echo "[assault] combate | HP max: ${hp_max:-?}"

  while [ "$(date +%s)" -lt "$timeout" ]; do
    _session_active || { echo "[assault] sessao perdida"; break; }

    local atk repair
    atk=$(grep -o -E \
      'assault\?[0-9]+-[0-9]+\.ILinkListener-control-buttons-attackRegularShellLink' \
      "$SRC" | head -n1)
    repair=$(grep -o -E \
      'assault\?[0-9]+-[0-9]+\.ILinkListener-control-buttons-repairLink' \
      "$SRC" | head -n1)

    # Sem atk — verifica se e fim real ou delay do servidor
    if [ -z "$atk" ]; then
      miss=$(( miss + 1 ))
      if [ "$miss" -ge 3 ]; then
        echo "[assault] sem link de ataque (3x) — fim"
        break
      fi
      echo "[assault] sem atk ($miss/3) — a recarregar"
      sleep 3s
      fetch_page "/company/assault"
      continue
    fi
    miss=0  # reset se encontrou atk

    # HP do jogador
    local hp_now
    hp_now=$(_assault_get_hp)
    [ -z "$hp_max" ] && [ -n "$hp_now" ] && hp_max="$hp_now"

    local now=$(date +%s)
    local since_repair=$(( now - last_repair ))
    local hp_pct=""

    if [ -n "$hp_now" ] && [ "${hp_max:-0}" -gt 0 ] 2>/dev/null; then
      hp_pct=$(awk -v n="$hp_now" -v m="$hp_max" \
        'BEGIN{printf"%.0f",n/m*100}' 2>/dev/null)
    else
      echo "[assault] AVISO: HP nao detectado"
    fi

    # REPAIR: HP <= 20%, tenta de 5 em 5s
    if [ -n "$hp_pct" ] && \
       [ "$hp_pct" -le "$repair_threshold" ] && \
       [ "$since_repair" -ge "$repair_retry" ] 2>/dev/null; then
      last_repair=$now
      if [ -n "$repair" ]; then
        echo "[assault] REPAIR HP: $hp_now (${hp_pct}%)"
        fetch_page_fast "/company/$repair"; continue
      else
        echo "[assault] repair indisponivel"
      fi
    fi

    # DISPARO: 6s fixos
    sleep 6s
    fetch_page_fast "/company/$atk"
    shots=$(( shots + 1 ))
    echo "[assault] #${shots} | HP: ${hp_now:-?} (${hp_pct:-?}%)"

  done

  echo "[assault] fim: $shots disparos"
  _assault_finish "$shots"
  go_hangar
}
