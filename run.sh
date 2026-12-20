#!/bin/bash
# run.sh — scheduler v1.8.0
#
# ALTERACOES v1.7.0:
#   + CW/DM/PvE sempre verificados (nao so quando ha apply/ataque)
#   + Se timer <= COMBAT_IMMINENT_SECS (5 min): salta manutencao e faz ciclo curto
#   + func_sleep: 8-12s quando ha batalha iminente; acorda cedo para PvP/Assault
#   + Reduz atraso de 1-2 min em batalhas curtas (~5 min)
#
# v1.6.0:
#   + Battle com horarios fixos a cada 40 min
#   + Slots: 00:00, 00:40, 01:20, ... | BATTLE_WINDOW | LAST_BATTLE_SLOT
#
# Ordem: cw/dm/pve (prioridade) > battle > missoes > buildings > convoy > company > assault > pvp

LAST_BATTLE_SLOT=""
BATTLE_WINDOW="${BATTLE_WINDOW:-3}"
# Flag: 1 se ha CW/DM/PvE a comecar em breve (salta manutencao pesada)
BATTLE_IMMINENT=0

func_sleep() {
  local m ps="" as="" w="" v
  # Se ha batalha iminente: ciclo muito curto
  if [ "${BATTLE_IMMINENT:-0}" = "1" ]; then
    _idle_wait 8
    return
  fi

  # Horarios fixos (PvP e plano de grupo do assault)
  # Janela 180s: acorda cedo para nao perder a sessao (esp. ultima do dia)
  [ "$FUNC_pvp" = "y" ] && ps=$(pvp_secs_to_slot 2>/dev/null)
  as=$(assault_secs_to_slot 2>/dev/null)
  for v in "$ps" "$as"; do
    if [ -n "$v" ] && [ "$v" -gt 0 ] 2>/dev/null && [ "$v" -le 180 ]; then
      if [ -z "$w" ] || [ "$v" -lt "$w" ]; then w="$v"; fi
    fi
  done
  if [ -n "$w" ]; then
    # Acorda 5s antes do slot exacto
    [ "$w" -gt 8 ] && w=$(( w - 5 ))
    echo "[run] a dormir ${w}s ate horario fixo (PvP/Assault)"
    _idle_wait "$w"
    return
  fi

  printf -v m '%(%M)T' -1
  m=$((10#$m))

  # Ciclos curtos perto dos slots de battle (xx:00, xx:20, xx:40)
  if [ "$m" -ge 55 ] || [ "$m" -le 2 ]; then
    _idle_wait 12
  elif [ "$m" -ge 15 ] && [ "$m" -le 22 ]; then
    _idle_wait 12
  elif [ "$m" -ge 35 ] && [ "$m" -le 42 ]; then
    _idle_wait 12
  else
    _idle_wait 45
  fi
}

_idle_wait() {
  local wait="$1" count=0
  if [ "$WT_WORKER" = "1" ]; then sleep "$wait"; return; fi
  while [ "$count" -lt "$wait" ]; do
    if read -r -t 1 cmd 2>/dev/null; then
      case "$cmd" in
        stop|exit|q|x) echo "a parar..."; exit 0 ;;
        config) config_menu; load_config ;;
        status) go_hangar ;;
      esac
    fi
    count=$(( count + 1 ))
  done
}

# ── Slot actual de battle (HH:MM) ou vazio se fora da janela ──
_battle_current_slot() {
  local h m total slot_min slot_h slot_m diff
  printf -v h '%(%H)T' -1
  printf -v m '%(%M)T' -1
  h=$((10#$h)); m=$((10#$m))
  total=$(( h * 60 + m ))

  slot_min=$(( (total / 40) * 40 ))
  diff=$(( total - slot_min ))

  [ "$diff" -ge "$BATTLE_WINDOW" ] && { echo ""; return; }

  slot_h=$(( slot_min / 60 ))
  slot_m=$(( slot_min % 60 ))
  printf '%02d:%02d' "$slot_h" "$slot_m"
}

# _fuel_rule_ok / _fuel_rule_arm vivem em battle.sh

_can_battle() {
  [ "$FUNC_battle" = "n" ] && return 1

  local slot
  slot=$(_battle_current_slot)

  if [ -z "$slot" ]; then
    local h m total next nh nm
    printf -v h '%(%H)T' -1
    printf -v m '%(%M)T' -1
    h=$((10#$h)); m=$((10#$m))
    total=$(( h * 60 + m ))
    next=$(( (total / 40 + 1) * 40 ))
    [ "$next" -ge 1440 ] && next=0
    nh=$(( next / 60 ))
    nm=$(( next % 60 ))
    echo "[battle] fora de horario — proximo $(printf '%02d:%02d' "$nh" "$nm")"
    return 1
  fi

  if [ "$LAST_BATTLE_SLOT" = "$slot" ]; then
    echo "[battle] ja feito neste slot ($slot)"
    return 1
  fi

  local fuel="${FUEL_CURRENT:-0}"
  if [ -z "$fuel" ] || [ "$fuel" -eq 0 ] 2>/dev/null; then
    echo "[battle] combustivel zero"
    return 1
  fi
  if [ "$fuel" -lt 90 ] 2>/dev/null; then
    echo "[battle] combustivel insuficiente ($fuel/90) — slot $slot"
    return 1
  fi

  # Regra do gasto comum (FUEL_RULE) — implementada em battle.sh
  _fuel_rule_ok || return 1
  BATTLE_FUEL_BEFORE="$fuel"

  echo "[battle] ok — slot $slot | combustivel $fuel"
  return 0
}

_can_convoy() {
  [ "$FUNC_convoy" = "n" ] && return 1
  return 0
}

# Le timer de uma pagina de batalha (segundos). Vazio se nao houver.
# Nao bloqueia — so informa o scheduler.
_peek_battle_timer() {
  local page="$1" pattern="$2" secs
  fetch_page "$page"
  _session_active || { echo ""; return; }
  secs=$(battle_timer_secs "$pattern" 2>/dev/null)
  echo "${secs:-}"
}

# Verifica CW / DM / PvE SEMPRE (nao depende de haver apply visivel).
# Define BATTLE_IMMINENT=1 se timer curto ou combate activo.
# Retorna 0 se entrou em combate / ficou a espera do timer curto.
_check_battles() {
  BATTLE_IMMINENT=0
  local imminent="${COMBAT_IMMINENT_SECS:-300}"
  local secs entered=0

  # ── DB (Batalha de Divisões /bitva) — prioridade alta ──
  if [ "${FUNC_db:-n}" = "y" ] && type db_check >/dev/null 2>&1; then
    db_check
  fi

  # ── CW ──
  if [ "$FUNC_cw" = "y" ]; then
    fetch_page "/cw"
    if _session_active; then
      if grep -q 'currentControl-buttons-attackRegularShellLink' "$SRC" 2>/dev/null; then
        echo "[run] guerra: combate activo"
        BATTLE_IMMINENT=1
        cw_check_and_apply
        entered=1
      else
        secs=$(battle_timer_secs "Start in" 2>/dev/null)
        if [ -n "$secs" ] && [ "$secs" -gt 0 ] 2>/dev/null; then
          if [ "$secs" -le "$imminent" ]; then
            echo "[run] guerra em ${secs}s — prioridade"
            BATTLE_IMMINENT=1
            cw_check_and_apply
            entered=1
          else
            echo "[run] guerra em $(( secs / 60 )) min — ciclo normal"
          fi
        elif grep -q 'currentOverview-apply' "$SRC" 2>/dev/null; then
          echo "[run] guerra: apply disponivel"
          cw_check_and_apply
          entered=1
        fi
      fi
    fi
  fi

  # ── DM ──
  if [ "$FUNC_dm" = "y" ]; then
    fetch_page "/dm"
    if _session_active; then
      if grep -q 'currentControl-buttons-attackRegularShellLink' "$SRC" 2>/dev/null; then
        echo "[run] disputa: combate activo"
        BATTLE_IMMINENT=1
        dm_check_and_apply
        entered=1
      else
        secs=$(battle_timer_secs "ate o inicio" 2>/dev/null)
        if [ -n "$secs" ] && [ "$secs" -gt 0 ] 2>/dev/null; then
          if [ "$secs" -le "$imminent" ]; then
            echo "[run] disputa em ${secs}s — prioridade"
            BATTLE_IMMINENT=1
            dm_check_and_apply
            entered=1
          else
            echo "[run] disputa em $(( secs / 60 )) min — ciclo normal"
          fi
        elif grep -q 'currentOverview-apply' "$SRC" 2>/dev/null; then
          echo "[run] disputa: apply disponivel"
          dm_check_and_apply
          entered=1
        fi
      fi
    fi
  fi

  # ── PvE ──
  if [ "$FUNC_pve" = "y" ]; then
    fetch_page "/pve"
    if _session_active; then
      if grep -q 'currentControl-attackRegularShellLink' "$SRC" 2>/dev/null; then
        echo "[run] pve: combate activo"
        BATTLE_IMMINENT=1
        pve_check_and_apply
        entered=1
      else
        secs=$(battle_timer_secs "ate o inicio" 2>/dev/null)
        if [ -n "$secs" ] && [ "$secs" -gt 0 ] 2>/dev/null; then
          if [ "$secs" -le "$imminent" ]; then
            echo "[run] pve em ${secs}s — prioridade"
            BATTLE_IMMINENT=1
            pve_check_and_apply
            entered=1
          else
            echo "[run] pve em $(( secs / 60 )) min — ciclo normal"
          fi
        elif grep -q 'currentOverview-apply' "$SRC" 2>/dev/null; then
          echo "[run] pve: apply disponivel"
          pve_check_and_apply
          entered=1
        fi
      fi
    fi
  fi

  # ── Hazzle (Squad/Team Battle) — prioridade se combate/inscricao ──
  if [ "${FUNC_hazzle:-y}" = "y" ]; then
    fetch_page "/hazzle"
    if _session_active && grep -qE \
      'attackRegularShellLink|ILinkListener-[^"]*apply|ILinkListener-[^"]*register|ILinkListener-[^"]*join' \
      "$SRC" 2>/dev/null; then
      echo "[run] hazzle disponivel"
      BATTLE_IMMINENT=1
      hazzle_check_and_apply
    fi
  fi

  return 0
}

_maintenance() {
  # 1. Batalha normal — so nos horarios fixos
  if _can_battle; then
    adiante_a_combate
    _fuel_rule_arm
    LAST_BATTLE_SLOT=$(_battle_current_slot)
  fi

  # 2. Missoes
  [ "$FUNC_missions" = "y" ] && collect_all_rewards

  # 3. Base
  [ "$FUNC_buildings" = "y" ] && base_mode

  # 4. Escolta
  if _can_convoy; then
    convoy_mode
  fi

  # 5. Divisao
  [ "$FUNC_company" = "y" ] && company_func

  # 5c. Tarefas (doar ouro no Estado-maior)
  [ "${FUNC_tarefas:-y}" = "y" ] && tarefas_mode

  # 5b. Batalha de Divisões (db /bitva)
  if [ "${FUNC_db:-n}" = "y" ] && type db_check >/dev/null 2>&1; then
    db_check
  fi

  # 6. Assault
  [ "$FUNC_assault" = "y" ] && assault_mode

  # 7. Missoes especiais pessoais (Squad/Team Battle)
  [ "${FUNC_hazzle:-y}" = "y" ] && hazzle_mode
}

# Manutencao leve quando ha batalha iminente (nao perde tempo)
_maintenance_light() {
  # Ainda faz battle normal se estiver no slot (rapido)
  if _can_battle; then
    adiante_a_combate
    _fuel_rule_arm
    LAST_BATTLE_SLOT=$(_battle_current_slot)
  fi
  # Assault so se nao for grupo (grupo ja tratado no tick)
  [ "$FUNC_assault" = "y" ] && assault_mode
}

start() {
  go_hangar
  if [ "${BATTLE_IMMINENT:-0}" = "1" ]; then
    echo "[run] batalha iminente — manutencao leve"
    _maintenance_light
  else
    _maintenance
  fi
  go_hangar
  func_sleep
}

_check_pvp_time() {
  [ "$FUNC_pvp" = "y" ] || return 1
  local h
  printf -v h '%(%H)T' -1
  [ "$((10#$h))" -eq "${FUNC_pvp_hour:-21}" ] && return 0
  return 1
}

wartank_play() {
  require_login || return

  # PvP PRIMEIRO no ciclo: se ha slot/grace, entra ja (sem 1-2 min de manutencao)
  # Se nao ha slot, pvp_mode retorna em <1s
  [ "$FUNC_pvp" = "y" ] && pvp_mode

  # CW / DM / PvE
  _check_battles
  assault_group_tick
  start
}

