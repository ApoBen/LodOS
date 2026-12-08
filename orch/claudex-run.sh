#!/usr/bin/env bash
# usage: claudex-run.sh <profile_func_suffix e.g. claude_zai> <claude args...>  (keys stay in ~/.claudex/profiles/*/.env)
p=$1; shift; source "$HOME/.claudex/generated/aliases.sh"; [ -f "$HOME/.claudex/local-aliases.sh" ] && source "$HOME/.claudex/local-aliases.sh"; "__claudex_run_$p" "$@"
