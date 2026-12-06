#!/bin/bash
# pvp_plano.sh — mostra os horarios fixos do PvP de hoje
BOT_DIR="$(cd "$(dirname "$0")" && pwd)"
log() { :; }
[ -f "$BOT_DIR/config.cfg" ] && . "$BOT_DIR/config.cfg"
[ -n "$1" ] && [ -f "$1" ] && . "$1"     # opcional: ./pvp_plano.sh ~/.wartank/accounts/Timo/config.cfg
. "$BOT_DIR/pvp.sh"
pvp_print_plan
