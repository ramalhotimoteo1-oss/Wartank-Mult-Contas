#!/bin/bash
# tarefas.sh — Tarefas da divisao (Estado-maior / HQ) v1.0.0
#
# Rota: /company/hq
# Doa ouro a divisao (botao "Carregar no valor de 10").
# Cada clique = 10 ouro. Quantidade diaria configuravel por conta.
#
# Config (config.cfg):
#   FUNC_tarefas=y       activar (default y)
#   TAREFAS_DOAR_OURO=y  doar ouro diario
#   TAREFAS_OURO_QTD=10  total de ouro por dia (10, 20, 30, ...)
#                        = numero de cliques * 10
#
# Estado: $TMP/tarefas_state  (LAST_DAY=YYYY-MM-DD, DONATED=N)

_tarefas_state_file() { echo "${TMP:-.}/tarefas_state"; }

_tarefas_get() {
  grep "^$1=" "$(_tarefas_state_file)" 2>/dev/null | head -n1 | cut -d= -f2-
}

_tarefas_set() {
  local f k="$1" v="$2"
  f=$(_tarefas_state_file)
  touch "$f"
  if grep -q "^${k}=" "$f" 2>/dev/null; then
    sed -i "s|^${k}=.*|${k}=${v}|" "$f"
  else
    echo "${k}=${v}" >> "$f"
  fi
}

# Dia do jogo (usa PVP_TZ se existir, senao local)
_tarefas_today() {
  if type _pvp_date >/dev/null 2>&1; then
    _pvp_date +%F 2>/dev/null && return
  fi
  date +%F
}

tarefas_mode() {
  [ "${FUNC_tarefas:-y}" = "n" ] && return 0

  [ "${TAREFAS_DOAR_OURO:-y}" = "y" ] && _tarefas_doar_ouro
}

# Doa ouro no HQ da divisao (10 por clique)
_tarefas_doar_ouro() {
  local today last donated target clicks i link gold_have
  today=$(_tarefas_today)
  last=$(_tarefas_get LAST_DAY)
  donated=$(_tarefas_get DONATED)
  [[ "$donated" =~ ^[0-9]+$ ]] || donated=0

  # Novo dia: zera contagem
  if [ "$last" != "$today" ]; then
    donated=0
    _tarefas_set LAST_DAY "$today"
    _tarefas_set DONATED 0
  fi

  target="${TAREFAS_OURO_QTD:-10}"
  [[ "$target" =~ ^[0-9]+$ ]] || target=10
  # Arredonda para multiplos de 10
  [ "$target" -lt 10 ] && target=10
  target=$(( (target / 10) * 10 ))

  if [ "$donated" -ge "$target" ]; then
    echo "[tarefas] doacao diaria ja feita ($donated/$target ouro)"
    return 0
  fi

  clicks=$(( (target - donated) / 10 ))
  [ "$clicks" -lt 1 ] && return 0

  echo "[tarefas] a doar ouro na divisao ($donated/$target → +$(( clicks * 10 )))"

  fetch_page "/company/hq"
  if ! _session_active; then return; fi

  if ! grep -q '<title>Estado-maior da divisão</title>\|<title>.*divisão</title>\|<title>.*HQ</title>\|Estado-maior' \
     "$SRC" 2>/dev/null; then
    # tenta caminho alternativo
    fetch_page "/company/hq/"
    _session_active || return
  fi

  for i in $(seq 1 "$clicks"); do
    # Ouro disponivel na conta (barra superior)
    gold_have=$(grep -o -E 'gold\.png[^/]*/>[^0-9]*[0-9]+' "$SRC" 2>/dev/null \
      | grep -o -E '[0-9]+$' | head -n1)
    if [[ "$gold_have" =~ ^[0-9]+$ ]] && [ "$gold_have" -lt 10 ]; then
      echo "[tarefas] ouro insuficiente ($gold_have) — a parar"
      break
    fi

    link=$(grep -o -E \
      'hq\?[0-9]+-[0-9]+\.ILinkListener-hq-donate-link' \
      "$SRC" 2>/dev/null | head -n1)
    [ -z "$link" ] && \
      link=$(grep -o -E \
        '[^"]*ILinkListener-hq-donate-link' \
        "$SRC" 2>/dev/null | head -n1)

    if [ -z "$link" ]; then
      echo "[tarefas] botao de doacao nao encontrado (ja doou hoje ou pagina mudou)"
      break
    fi

    # Link pode ser relativo a /company/
    case "$link" in
      hq\?*|company/*) fetch_page "/company/$link" ;;
      /*) fetch_page "$link" ;;
      *)  fetch_page "/company/$link" ;;
    esac
    sleep_rand 400 800

    donated=$(( donated + 10 ))
    _tarefas_set DONATED "$donated"
    _tarefas_set LAST_DAY "$today"
    echo "[tarefas] doados 10 ouro (total hoje: $donated/$target)"

    # Se o botao desapareceu, acabou a quota do jogo
    if ! grep -q 'hq-donate-link' "$SRC" 2>/dev/null; then
      echo "[tarefas] doacao do dia esgotada no jogo"
      break
    fi
  done
}
