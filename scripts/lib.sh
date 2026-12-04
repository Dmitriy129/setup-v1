#!/usr/bin/env bash

die() { printf 'Ошибка: %s\n' "$*" >&2; exit 1; }
log() { printf '[setup-v1] %s\n' "$*"; }

# Read dotenv as data. Never source user-editable .env into a root shell.
env_get() {
  local key=$1 file=${2:-.env}
  [[ -f "$file" ]] || return 0
  awk -v key="$key" 'index($0, key "=") == 1 { print substr($0, length(key) + 2); exit }' "$file"
}

env_set() {
  local key=$1 value=$2 file=$3
  if grep -q "^${key}=" "$file"; then
    awk -v key="$key" -v value="$value" 'index($0, key "=") == 1 {$0=key "=" value} {print}' "$file" > "$file.next"
    mv "$file.next" "$file"
  else
    printf '%s=%s\n' "$key" "$value" >> "$file"
  fi
}

valid_domain() {
  local domain=$1 label
  [[ "$domain" =~ ^[a-z0-9.-]+$ ]] || return 1
  [[ ${#domain} -le 253 && "$domain" == *.* && "$domain" != *..* ]] || return 1
  [[ ! "$domain" =~ ^[0-9.]+$ ]] || return 1
  case "$domain" in *.local|*.localhost|*.internal|*.home.arpa) return 1 ;; esac
  local labels=()
  IFS=. read -r -a labels <<< "$domain"
  [[ "$domain" != *. ]] || return 1
  for label in "${labels[@]}"; do
    [[ ${#label} -le 63 && "$label" =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]] || return 1
  done
}

has_module() { [[ ",$1," == *",$2,"* ]]; }

