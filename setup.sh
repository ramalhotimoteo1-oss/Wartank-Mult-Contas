#!/bin/bash
# setup.sh — Gerir contas (multi-contas)
# Contas em ~/.wartank/accounts.conf  (USUARIO|base64(login=..&password=..))

BOT_DIR="$(cd "$(dirname "$0")" && pwd)"
WT_HOME="${WT_HOME:-$HOME/.wartank}"
ACCOUNTS="$WT_HOME/accounts.conf"
mkdir -p "$WT_HOME/accounts" "$WT_HOME/status"
touch "$ACCOUNTS"; chmod 600 "$ACCOUNTS"

# Busca/remocao por nome exato (aceita espacos e simbolos; sem regex)
has_account() { U="$1" awk -F'|' '$1==ENVIRON["U"]{f=1} END{exit !f}' "$ACCOUNTS"; }
del_account() { U="$1" awk -F'|' '$1!=ENVIRON["U"]' "$ACCOUNTS" > "$ACCOUNTS.new" && mv "$ACCOUNTS.new" "$ACCOUNTS"; chmod 600 "$ACCOUNTS"; }

# PID so conta se for mesmo um worker (evita PID reaproveitado pelo sistema)
_is_worker() {
  [ -n "$1" ] && [ -r "/proc/$1/cmdline" ] && tr '\0' ' ' < "/proc/$1/cmdline" | grep -q 'worker\.sh'
}

list_accounts() {
  if [ ! -s "$ACCOUNTS" ]; then echo "  (nenhuma conta)"; return; fi
  local i=0 u st pid
  while IFS='|' read -r u _; do
    [ -z "$u" ] && continue
    i=$((i+1))
    st="parada"
    pid=$(cat "$WT_HOME/status/$u.pid" 2>/dev/null)
    _is_worker "$pid" && st="a correr (PID $pid)"
    printf "  %d) %-20s %s\n" "$i" "$u" "$st"
  done < "$ACCOUNTS"
}

add_account() {
  local u p
  printf "  Username: "; read -r u
  [ -z "$u" ] && { echo "  username vazio"; return; }
  case "$u" in *"|"*|*"/"*) echo "  username nao pode ter | ou /"; return;; esac
  printf "  Password: "; read -r -s p; echo
  [ -z "$p" ] && { echo "  password vazia"; return; }
  del_account "$u"
  printf '%s|%s\n' "$u" "$(printf '%s' "login=${u}&password=${p}" | base64 -w 0)" >> "$ACCOUNTS"
  rm -f "$WT_HOME/accounts/$u/tmp/cookies.txt"
  echo "  conta '$u' guardada"
}

remove_account() {
  local u
  printf "  Username a remover: "; read -r u
  [ -z "$u" ] && return
  has_account "$u" || { echo "  nao existe"; return; }
  "$BOT_DIR/stop.sh" "$u" >/dev/null 2>&1   # para o worker antes de apagar
  del_account "$u"
  printf "  Apagar tambem logs/config da conta? (y/n): "; read -r a
  [ "$a" = "y" ] && rm -rf "$WT_HOME/accounts/$u"
  echo "  removida"
}

config_account() {
  local u
  printf "  Username: "; read -r u
  has_account "$u" || { echo "  nao existe"; return; }
  mkdir -p "$WT_HOME/accounts/$u"
  local cfg="$WT_HOME/accounts/$u/config.cfg"
  [ -f "$cfg" ] || { [ -f "$BOT_DIR/config.cfg" ] && cp "$BOT_DIR/config.cfg" "$cfg"; }
  WT_CONFIG="$cfg" WT_WORKER=0 bash -c '. "'"$BOT_DIR"'/config.sh"; [ -f "$CONFIG_FILE" ] || default_config; config_menu'
}

while true; do
  clear
  echo ""
  echo "  Wartank Bot — Contas"
  echo ""
  list_accounts
  echo ""
  echo "  1) Adicionar/atualizar conta"
  echo "  2) Remover conta"
  echo "  3) Configurar conta"
  echo "  0) Sair"
  echo ""
  printf "  Opcao: "; read -r -n 1 o || exit 0; echo
  case "$o" in
    1) add_account ;;
    2) remove_account ;;
    3) config_account ;;
    0) exit 0 ;;
  esac
  [ "$o" != "0" ] && { printf "\n  Enter para continuar..."; read -r _ || exit 0; }
done
