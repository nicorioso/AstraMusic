#!/usr/bin/env bash
set -euo pipefail

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
data_home=${XDG_DATA_HOME:-"$HOME/.local/share"}
# XDG paths must be absolute.
[[ $data_home = /* ]] || data_home="$HOME/.local/share"
install_dir="$data_home/astramusic-install"
bundle_dir="$install_dir/bundle"
applications_dir="$data_home/applications"
desktop_file="$applications_dir/com.nicorioso.astramusic.desktop"
bundle_items=(astramusic lib data LICENSE licenses)

if [[ ! -x "$source_dir/astramusic" ]]; then
  echo 'Extrae el paquete completo y ejecuta install.sh junto a astramusic.' >&2
  exit 1
fi

mkdir -p -- "$install_dir" "$applications_dir"
exec 9>"$install_dir/.install.lock"
flock 9
stage=$(mktemp -d -- "$install_dir/.install.XXXXXXXX")
desktop_tmp=
cleanup() {
  if [[ -d "$stage/previous" && ! -e "$bundle_dir" ]]; then
    mv -T -- "$stage/previous" "$bundle_dir" || return
  fi
  rm -rf -- "$stage"
  if [[ -n $desktop_tmp ]]; then
    rm -f -- "$desktop_tmp"
  fi
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

mkdir -- "$stage/bundle"
for item in "${bundle_items[@]}"; do
  cp -a -- "$source_dir/$item" "$stage/bundle/"
done

# Exec has its own quoting rules on top of desktop entry string escaping.
exec_path="$bundle_dir/astramusic"
exec_path=${exec_path//%/%%}
exec_path=${exec_path//\\/\\\\}
exec_path=${exec_path//\"/\\\"}
exec_path=${exec_path//\$/\\\$}
exec_path=${exec_path//\`/\\\`}

desktop_string() {
  local value=$1
  value=${value//\\/\\\\}
  printf '%s' "$value"
}

icon=multimedia-player
icon_resource=data/flutter_assets/assets/branding/logo.png
if [[ -f "$stage/bundle/$icon_resource" ]]; then
  icon="$bundle_dir/$icon_resource"
fi

desktop_tmp=$(mktemp -- "$applications_dir/.astramusic.XXXXXXXX")
cat > "$desktop_tmp" <<DESKTOP
[Desktop Entry]
Type=Application
Name=AstraMusic
Exec="$(desktop_string "$exec_path")"
Path=$(desktop_string "$bundle_dir")
Icon=$(desktop_string "$icon")
Terminal=false
Categories=AudioVideo;Audio;Player;
DESKTOP
chmod 644 -- "$desktop_tmp"

if [[ -e "$bundle_dir" ]]; then
  mv -T -- "$bundle_dir" "$stage/previous"
fi
mv -T -- "$stage/bundle" "$bundle_dir"
mv -fT -- "$desktop_tmp" "$desktop_file"
printf 'AstraMusic quedó disponible en el menú de aplicaciones.\n'
