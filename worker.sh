#!/bin/bash
# worker.sh — Executa o bot para UMA conta (chamado pelo play.sh)
# Uso: ./worker.sh USUARIO

BOT_DIR="$(cd "$(dirname "$0")" && pwd)"
WT_HOME="${WT_HOME:-$HOME/.wartank}"
ACCOUNTS="$WT_HOME/accounts.conf"
USERNAME="$1"

[ -n "$USERNAME" ] || { echo "uso: worker.sh USUARIO"; exit 1; }

creds=$(U="$USERNAME" awk -F'|' '$1==ENVIRON["U"]{print $2; exit}' "$ACCOUNTS" 2>/dev/null)
[ -n "$creds" ] || { echo "conta '$USERNAME' nao encontrada em $ACCOUNTS"; exit 1; }

ACC_DIR="$WT_HOME/accounts/$USERNAME"
STATUS_DIR="$WT_HOME/status"
mkdir -p "$ACC_DIR/tmp" "$STATUS_DIR"
chmod 700 "$ACC_DIR" 2>/dev/null

PID_FILE="$STATUS_DIR/${USERNAME}.pid"
STATUS_FILE="$STATUS_DIR/${USERNAME}.status"
LOG="$ACC_DIR/bot.log"

_is_worker() {
  [ -n "$1" ] && [ -r "/proc/$1/cmdline" ] && tr '\0' ' ' < "/proc/$1/cmdline" | grep -q 'worker\.sh'
}

# Evita duas instancias da mesma conta
if [ -f "$PID_FILE" ] && _is_worker "$(cat "$PID_FILE")"; then
  echo "conta '$USERNAME' ja esta a correr (PID $(cat "$PID_FILE"))"
  exit 1
fi
echo $$ > "$PID_FILE"

# Credenciais da conta (mesmo formato do core.sh: base64 de login=..&password=..)
_prepare() {
  mkdir -p "$ACC_DIR/tmp" "$STATUS_DIR"
  printf '%s' "$creds" > "$ACC_DIR/tmp/cript_file"
  chmod 600 "$ACC_DIR/tmp/cript_file"
}
_prepare

# Config por conta (copia a global como base, se existir)
if [ ! -f "$ACC_DIR/config.cfg" ] && [ -f "$BOT_DIR/config.cfg" ]; then
  cp "$BOT_DIR/config.cfg" "$ACC_DIR/config.cfg"
fi

export WT_WORKER=1
export WT_HOME
export WT_ACCOUNT="$USERNAME"
export WT_TMP="$ACC_DIR/tmp"
export WT_CONFIG="$ACC_DIR/config.cfg"
export LOG_FILE="$LOG"

child=""
_stop() {
  echo "stopped" > "$STATUS_FILE"
  [ -n "$child" ] && kill -TERM "$child" 2>/dev/null
  rm -f "$PID_FILE"
  exit 0
}
trap _stop TERM INT HUP

fails=0
while true; do
  _prepare   # recria pasta/credenciais se foram apagadas
  echo "running" > "$STATUS_FILE"
  start=$(date +%s)
  bash "$BOT_DIR/wartank.sh" >> "$LOG" 2>&1 &
  child=$!
  wait "$child"
  code=$?
  child=""
  [ "$code" -eq 0 ] && { echo "stopped" > "$STATUS_FILE"; break; }

  # Execucao longa (>10 min) = estava saudavel, zera o backoff
  [ $(( $(date +%s) - start )) -gt 600 ] && fails=0
  fails=$(( fails + 1 ))
  wait_s=$(( fails * 30 ))
  [ "$wait_s" -gt 600 ] && wait_s=600
  echo "error" > "$STATUS_FILE"
  printf '[%(%F %T)T] [worker] bot encerrou (cod %s). Reinicio em %ss (falha %s)\n' \
    -1 "$code" "$wait_s" "$fails" >> "$LOG"
  sleep "$wait_s" &
  child=$!
  wait "$child"
  child=""
done

rm -f "$PID_FILE"
