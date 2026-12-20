#!/bin/bash
# moedas.sh — Colecao de moedas v1.1.0
#
# Moedas dao potencia ao tanque. Cada moeda exige EXP; colecao = 8 moedas.
# O botao aparece na pagina /battle apos vitoria + EXP, por exemplo:
#   battle?148-8.ILinkListener-coinWithExchange-root-exchangeLink
#
# Se o botao reaparecer (nova colecao), clica de novo ate desaparecer.
#
# Config:
#   FUNC_moedas=y
#   MOEDAS_MAX=8

# Recolhe se o link ja estiver no HTML actual (apos um disparo/vitoria)
moedas_collect_if_present() {
  [ "${FUNC_moedas:-y}" = "n" ] && return 0
  grep -q "coinWithExchange" "$SRC" 2>/dev/null || return 0
  _moedas_click_loop
}

# Garante pagina de combate e recolhe
moedas_collect() {
  [ "${FUNC_moedas:-y}" = "n" ] && return 0

  if ! grep -q "coinWithExchange" "$SRC" 2>/dev/null; then
    if ! grep -q '<title>Combate</title>' "$SRC" 2>/dev/null; then
      fetch_page "/battle"
      _session_active || return 0
    fi
  fi
  grep -q "coinWithExchange" "$SRC" 2>/dev/null || return 0
  _moedas_click_loop
}

_moedas_click_loop() {
  local max="${MOEDAS_MAX:-8}"
  local collected=0
  local link

  while [ "$collected" -lt "$max" ]; do
    link=$(grep -o -E \
      'battle\?[0-9]+-[0-9]+\.ILinkListener-coinWithExchange-root-exchangeLink' \
      "$SRC" 2>/dev/null | head -n1)

    [ -z "$link" ] && \
      link=$(grep -o -E \
        'battle\?[0-9]+-[0-9]+\.ILinkListener-[^"]*coinWithExchange[^"]*' \
        "$SRC" 2>/dev/null | head -n1)

    [ -z "$link" ] && break

    echo "[moedas] a recolher moeda ($(( collected + 1 )))"
    fetch_page "/$link"
    sleep_rand 300 600
    collected=$(( collected + 1 ))
  done

  [ "$collected" -gt 0 ] && echo "[moedas] recolhidas: $collected"
  return 0
}
