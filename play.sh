#!/bin/bash
# play.sh — Inicia o bot
#   ./play.sh            todas as contas de ~/.wartank/accounts.conf (em segundo plano)
#   ./play.sh USUARIO    apenas uma conta
#   ./play.sh --single   modo antigo, uma conta, em primeiro plano (sem accounts.conf)
#   ./play.sh --status   mostra estado das contas

BOT_DIR="$(cd "$(dirname "$0")" && pwd)"
WT_HOME="${WT_HOME:-$HOME/.wartank}"
ACCOUNTS="$WT_HOME/accounts.conf"
STAGGER="${WT_STAGGER:-20}"   # segundos entre o arranque de cada conta

chmod +x "$BOT_DIR"/*.sh 2>/dev/null
command -v termux-wake-lock >/dev/null 2>&1 && termux-wake-lock 2>/dev/null

# PID so conta se for mesmo um worker (evita PID reaproveitado pelo sistema)
_is_worker() {
  [ -n "$1" ] && [ -r "/proc/$1/cmdline" ] && tr '\0' ' ' < "/proc/$1/cmdline" | grep -q 'worker\.sh'
}

status() {
  [ -s "$ACCOUNTS" ] || { echo "  sem contas"; return; }
  local u pid st
  while IFS='|' read -r u _; do
    [ -z "$u" ] && continue
    pid=$(cat "$WT_HOME/status/$u.pid" 2>/dev/null)
    st=$(cat "$WT_HOME/status/$u.status" 2>/dev/null)
    if _is_worker "$pid"; then
      printf "  %-20s %-8s PID %-7s %s\n" "$u" "${st:-running}" "$pid" \
        "$(tail -n1 "$WT_HOME/accounts/$u/bot.log" 2>/dev/null | cut -c1-60)"
    else
      printf "  %-20s parada\n" "$u"
    fi
  done < "$ACCOUNTS"
}

start_one() {
  local u="$1" p
  p=$(cat "$WT_HOME/status/$u.pid" 2>/dev/null)
  if _is_worker "$p"; then echo "  ja a correr: $u"; return; fi
  mkdir -p "$WT_HOME/accounts/$u"
  nohup bash "$BOT_DIR/worker.sh" "$u" >> "$WT_HOME/accounts/$u/worker.out" 2>&1 &
  echo "  iniciada: $u (PID $!)"
}

single() {
  while true; do
    bash "$BOT_DIR/wartank.sh"
    code=$?
    [ "$code" -eq 0 ] && { echo "  Bot parado."; break; }
    echo "  Bot encerrou (cod $code). A reiniciar em 10s... Ctrl+C para cancelar."
    sleep 10
  done
}

case "$1" in
  --status)
  if [ -f "$BOT_DIR/painel.sh" ]; then bash "$BOT_DIR/painel.sh" status; else status; fi
  exit 0 ;;
  --single) single; exit 0 ;;
esac

if [ -n "$1" ]; then
  U="$1" awk -F'|' '$1==ENVIRON["U"]{f=1} END{exit !f}' "$ACCOUNTS" 2>/dev/null || { echo "  conta '$1' nao existe. Use ./setup.sh"; exit 1; }
  start_one "$1"
  exit 0
fi

if [ ! -s "$ACCOUNTS" ]; then
  echo "  Nenhuma conta configurada. Use ./setup.sh (ou ./play.sh --single)."
  exit 1
fi

n=0
while IFS='|' read -r u _; do
  [ -z "$u" ] && continue
  pid=$(cat "$WT_HOME/status/$u.pid" 2>/dev/null)
  if _is_worker "$pid"; then
    echo "  ja a correr: $u"; continue
  fi
  [ "$n" -gt 0 ] && sleep "$STAGGER"
  start_one "$u"
  n=$((n+1))
done < "$ACCOUNTS"

echo ""
echo "  Logs:   $WT_HOME/accounts/<usuario>/bot.log"
echo "  Estado: ./play.sh --status   |   Parar: ./stop.sh"
