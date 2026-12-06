#!/bin/bash
# stop.sh — Para workers.  ./stop.sh [USUARIO]

WT_HOME="${WT_HOME:-$HOME/.wartank}"
STATUS_DIR="$WT_HOME/status"
# PID so conta se for mesmo um worker (evita PID reaproveitado pelo sistema)
_is_worker() {
  [ -n "$1" ] && [ -r "/proc/$1/cmdline" ] && tr '\0' ' ' < "/proc/$1/cmdline" | grep -q 'worker\.sh'
}

only="$1"
stopped=0

for pid_file in "$STATUS_DIR"/*.pid; do
  [ -f "$pid_file" ] || continue
  acc=$(basename "$pid_file" .pid)
  [ -n "$only" ] && [ "$acc" != "$only" ] && continue
  pid=$(cat "$pid_file")
  if _is_worker "$pid"; then
    pkill -TERM -P "$pid" 2>/dev/null   # filhos (wartank.sh)
    kill -TERM "$pid" 2>/dev/null
    for _ in 1 2 3 4 5; do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    if kill -0 "$pid" 2>/dev/null; then
      pkill -KILL -P "$pid" 2>/dev/null
      kill -KILL "$pid" 2>/dev/null
    fi
    echo "stopped" > "$STATUS_DIR/${acc}.status"
    echo "  parada: $acc (PID $pid)"
    stopped=$((stopped+1))
  fi
  rm -f "$pid_file"
done

# Modo --single / processos soltos (so quando parar tudo)
[ -z "$only" ] && pkill -f "wartank.sh" 2>/dev/null
echo "  $stopped worker(s) parado(s)."
