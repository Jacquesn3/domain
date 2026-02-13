#!/usr/bin/env bash
set -euo pipefail

# Script: zimbra_versions.sh
# Objet: afficher la version Zimbra installée avec plusieurs méthodes de fallback.

usage() {
  cat <<'USAGE'
Usage: ./zimbra_versions.sh [--json] [--quiet]

Options:
  --json   Sortie JSON.
  --quiet  N'affiche que la/les valeur(s) de version trouvée(s).
  -h, --help  Affiche cette aide.
USAGE
}

json=false
quiet=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --json) json=true ;;
    --quiet) quiet=true ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Option inconnue: $1" >&2; usage; exit 1 ;;
  esac
  shift
done

have_cmd() {
  command -v "$1" >/dev/null 2>&1
}

installed_user=""
if id -u zimbra >/dev/null 2>&1; then
  installed_user="zimbra"
fi

declare -a versions=()

# Méthode 1: zmcontrol -v (la plus fiable)
if [[ -n "$installed_user" ]] && have_cmd su; then
  if out=$(su - "$installed_user" -c 'zmcontrol -v' 2>/dev/null); then
    # Exemple attendu: "Release 10.0.8_GA_1234.RHEL8_64_20250101010101 RHEL8_64 FOSS edition."
    v=$(awk '{print $2}' <<<"$out" || true)
    if [[ -n "${v:-}" ]]; then
      versions+=("$v")
    fi
  fi
fi

if [[ ${#versions[@]} -eq 0 ]] && have_cmd zmcontrol; then
  if out=$(zmcontrol -v 2>/dev/null); then
    v=$(awk '{print $2}' <<<"$out" || true)
    [[ -n "${v:-}" ]] && versions+=("$v")
  fi
fi

# Méthode 2: version.txt de Zimbra
if [[ ${#versions[@]} -eq 0 && -r /opt/zimbra/.install_history ]]; then
  # .install_history contient des traces d'installation, on extrait la dernière version de type x.y.z
  if v=$(grep -Eo '[0-9]+\.[0-9]+\.[0-9]+(_[A-Z]+_[0-9]+)?' /opt/zimbra/.install_history | tail -1); then
    [[ -n "${v:-}" ]] && versions+=("$v")
  fi
fi

if [[ ${#versions[@]} -eq 0 && -r /opt/zimbra/version.txt ]]; then
  if v=$(head -n1 /opt/zimbra/version.txt | tr -d '\r'); then
    [[ -n "${v:-}" ]] && versions+=("$v")
  fi
fi

# Méthode 3: package manager (rpm/dpkg)
if [[ ${#versions[@]} -eq 0 ]] && have_cmd rpm; then
  if rpm -q zimbra-core >/dev/null 2>&1; then
    v=$(rpm -q --qf '%{VERSION}-%{RELEASE}\n' zimbra-core 2>/dev/null || true)
    [[ -n "${v:-}" ]] && versions+=("$v")
  fi
fi

if [[ ${#versions[@]} -eq 0 ]] && have_cmd dpkg-query; then
  if dpkg-query -W -f='${Version}\n' zimbra-core >/dev/null 2>&1; then
    v=$(dpkg-query -W -f='${Version}\n' zimbra-core 2>/dev/null || true)
    [[ -n "${v:-}" ]] && versions+=("$v")
  fi
fi

if [[ ${#versions[@]} -eq 0 ]]; then
  if $json; then
    printf '{"found":false,"versions":[]}\n'
  elif $quiet; then
    exit 1
  else
    echo "Aucune version Zimbra détectée sur cette machine." >&2
  fi
  exit 1
fi

# Déduplique en conservant l'ordre
uniq_versions=()
for v in "${versions[@]}"; do
  skip=false
  for seen in "${uniq_versions[@]:-}"; do
    if [[ "$seen" == "$v" ]]; then
      skip=true
      break
    fi
  done
  $skip || uniq_versions+=("$v")
done

if $json; then
  printf '{"found":true,"versions":['
  for i in "${!uniq_versions[@]}"; do
    [[ "$i" -gt 0 ]] && printf ','
    printf '"%s"' "${uniq_versions[$i]}"
  done
  printf ']}\n'
elif $quiet; then
  printf '%s\n' "${uniq_versions[@]}"
else
  echo "Version(s) Zimbra détectée(s):"
  printf ' - %s\n' "${uniq_versions[@]}"
fi
