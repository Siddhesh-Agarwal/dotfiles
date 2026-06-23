# ── Internal helpers ──────────────────────────────────────────────────────────
_require() {
  command -v "$1" &>/dev/null && return 0
  echo "✗ '$1' not found. Install: sudo dnf install ${2:-$1}" >&2
  return 1
}


# ── Compression ───────────────────────────────────────────────────────────────

# compress <file|dir>  — pack into a .tar.gz beside the original
compress() {
  [[ $# -eq 0 ]] && { echo "Usage: compress <file|dir>" >&2; return 1; }
  local target="${1%/}"
  local archive="${target}.tar.gz"
  tar -czf "$archive" "$target" && echo "→ $archive"
}

# decompress <file.tar.gz>  — unpack in current directory
decompress() {
  [[ $# -eq 0 ]] && { echo "Usage: decompress <file.tar.gz>" >&2; return 1; }
  [[ ! -f "$1" ]] && { echo "File not found: $1" >&2; return 1; }
  tar -xzf "$1" && echo "→ unpacked"
}


# ── Drives ────────────────────────────────────────────────────────────────────

# iso2sd <image.iso>  — write ISO to a drive selected interactively with fzf
iso2sd() {
  _require fzf || return 1
  [[ $# -eq 0 ]] && { echo "Usage: iso2sd <image.iso>" >&2; return 1; }
  local iso="$1"
  [[ ! -f "$iso" ]] && { echo "File not found: $iso" >&2; return 1; }

  local selection
  selection=$(lsblk -d -o NAME,SIZE,MODEL,TRAN --noheadings \
    | grep -v '^loop' \
    | fzf --prompt="Select target drive (ALL DATA WILL BE LOST): " \
          --header="$(lsblk -d -o NAME,SIZE,MODEL,TRAN --noheadings | head -0; echo 'NAME   SIZE   MODEL   TRANSPORT')") \
    || { echo "Aborted." >&2; return 1; }

  local drive="/dev/$(awk '{print $1}' <<< "$selection")"
  [[ -z "$drive" || "$drive" == "/dev/" ]] && { echo "No drive selected." >&2; return 1; }

  echo "⚠  Writing $(realpath "$iso") → $drive"
  echo -n "   Type YES to confirm: "
  read -r confirm
  [[ "$confirm" != "YES" ]] && { echo "Aborted." >&2; return 1; }

  sudo dd if="$iso" of="$drive" bs=4M status=progress oflag=sync conv=fsync
  sync
  echo "✓ Done. Eject safely before removing the drive."
}

# format-drive  — wipe a disk and create a single exFAT partition (cross-platform)
format-drive() {
  _require fzf    || return 1
  _require parted           || return 1
  _require fusermount3 "fuse fuse-libs" || return 1
  _require mkfs.exfat exfatprogs       || return 1

  local selection
  selection=$(lsblk -d -o NAME,SIZE,MODEL,TRAN --noheadings \
    | grep -v '^loop' \
    | fzf --prompt="Select drive to format as exFAT (ALL DATA WILL BE LOST): ") \
    || { echo "Aborted." >&2; return 1; }

  local drive="/dev/$(awk '{print $1}' <<< "$selection")"
  [[ -z "$drive" || "$drive" == "/dev/" ]] && { echo "No drive selected." >&2; return 1; }

  echo "⚠  $drive will be wiped and formatted as exFAT."
  echo -n "   Type YES to confirm: "
  read -r confirm
  [[ "$confirm" != "YES" ]] && { echo "Aborted." >&2; return 1; }

  sudo parted "$drive" --script mklabel gpt
  sudo parted "$drive" --script mkpart primary 0% 100%

  local part
  if [[ "$drive" =~ "nvme|mmcblk" ]]; then
    part="${drive}p1"
  else
    part="${drive}1"
  fi

  sudo mkfs.exfat -n "UNTITLED" "$part"
  echo "✓ $part formatted as exFAT."
}


# ── Image Transcoding ─────────────────────────────────────────────────────────

# All img functions accept one or more files as arguments.
# Output lands beside the source with a new extension / suffix.

img2jpg() {
  _require convert ImageMagick || return 1
  [[ $# -eq 0 ]] && { echo "Usage: img2jpg <file> [...]" >&2; return 1; }
  for f in "$@"; do
    local out="${f%.*}.jpg"
    convert "$f" -quality 95 "$out" && echo "→ $out"
  done
}

# Resize to at most 1920px wide (1080p), keeping aspect ratio; no upscaling.
img2jpg-small() {
  _require convert ImageMagick || return 1
  [[ $# -eq 0 ]] && { echo "Usage: img2jpg-small <file> [...]" >&2; return 1; }
  for f in "$@"; do
    local out="${f%.*}-small.jpg"
    convert "$f" -resize '1920x>' -quality 95 "$out" && echo "→ $out"
  done
}

# Resize to at most 3200px wide (1800p / 16:9), keeping aspect ratio; no upscaling.
img2jpg-medium() {
  _require convert ImageMagick || return 1
  [[ $# -eq 0 ]] && { echo "Usage: img2jpg-medium <file> [...]" >&2; return 1; }
  for f in "$@"; do
    local out="${f%.*}-medium.jpg"
    convert "$f" -resize '3200x>' -quality 95 "$out" && echo "→ $out"
  done
}

# Lossless PNG with maximum compression.
img2png() {
  _require convert ImageMagick || return 1
  [[ $# -eq 0 ]] && { echo "Usage: img2png <file> [...]" >&2; return 1; }
  for f in "$@"; do
    local out="${f%.*}.png"
    convert "$f" -define png:compression-level=9 "$out" && echo "→ $out"
  done
}


# ── Video Transcoding ─────────────────────────────────────────────────────────

# Scale down to 1080p max (never upscale), H.264 CRF 23, AAC 128k, web-optimised.
transcode-video-1080p() {
  _require ffmpeg || return 1
  [[ $# -eq 0 ]] && { echo "Usage: transcode-video-1080p <file> [...]" >&2; return 1; }
  for f in "$@"; do
    local out="${f%.*}-1080p.mp4"
    ffmpeg -i "$f" \
      -vf "scale='if(gt(iw,1920),1920,iw)':-2" \
      -c:v libx264 -crf 23 -preset slow \
      -c:a aac -b:a 128k \
      -movflags +faststart \
      "$out" && echo "→ $out"
  done
}

# Scale down to 4K max (never upscale), H.264 CRF 22, AAC 192k, web-optimised.
transcode-video-4K() {
  _require ffmpeg || return 1
  [[ $# -eq 0 ]] && { echo "Usage: transcode-video-4K <file> [...]" >&2; return 1; }
  for f in "$@"; do
    local out="${f%.*}-4K.mp4"
    ffmpeg -i "$f" \
      -vf "scale='if(gt(iw,3840),3840,iw)':-2" \
      -c:v libx264 -crf 22 -preset slow \
      -c:a aac -b:a 192k \
      -movflags +faststart \
      "$out" && echo "→ $out"
  done
}


# ── SSH Port Forwarding ───────────────────────────────────────────────────────
#
# fip <host> <port> [port2 ...]   — Forward remote port(s) to localhost
# dip <port> [port2 ...]          — Disconnect forwarded port(s)
# lip                             — List all active forwards
#
# PIDs are tracked in $_SSH_FWD_DIR (one .pid file per port).

_SSH_FWD_DIR="${XDG_RUNTIME_DIR:-/tmp}/ssh_forwards"

fip() {
  if [[ $# -lt 2 ]]; then
    echo "Usage: fip <host> <port> [port2 ...]" >&2; return 1; fi
  local host="$1"; shift
  mkdir -p "$_SSH_FWD_DIR"

  for port in "$@"; do
    local pidfile="$_SSH_FWD_DIR/${port}.pid"

    if [[ -f "$pidfile" ]] && kill -0 "$(< "$pidfile")" 2>/dev/null; then
      echo "⚠  Port $port already forwarded (PID $(< "$pidfile")). Use 'dip $port' first."
      continue
    fi

    ssh -fNT -o ExitOnForwardFailure=yes \
        -L "${port}:localhost:${port}" "$host"
    local pid
    pid=$(pgrep -n -f "ssh.*-L ${port}:localhost:${port}.*${host}")
    echo "$pid" > "$pidfile"
    echo "↑  localhost:${port} → ${host}:${port}  (PID ${pid})"
  done
}

dip() {
  if [[ $# -eq 0 ]]; then
    echo "Usage: dip <port> [port2 ...]" >&2; return 1; fi
  for port in "$@"; do
    local pidfile="$_SSH_FWD_DIR/${port}.pid"
    if [[ ! -f "$pidfile" ]]; then
      echo "No tracked forward for port $port."
      continue
    fi
    local pid
    pid=$(< "$pidfile")
    if kill "$pid" 2>/dev/null; then
      echo "↓  Disconnected port $port (PID $pid)"
    else
      echo "⚠  PID $pid was already gone for port $port."
    fi
    rm -f "$pidfile"
  done
}

lip() {
  if [[ ! -d "$_SSH_FWD_DIR" ]]; then
    echo "No active SSH port forwards."
    return 0
  fi

  local found=0
  for pidfile in "$_SSH_FWD_DIR"/*.pid(N); do
    local port="${${pidfile:t}%.pid}"
    local pid
    pid=$(< "$pidfile")
    if kill -0 "$pid" 2>/dev/null; then
      printf "  %-8s localhost:%-6s  PID %s\n" "ACTIVE" "$port" "$pid"
      (( found++ ))
    else
      rm -f "$pidfile"
    fi
  done

  (( found == 0 )) && echo "No active SSH port forwards."
}


# ── Installers ─────────────────────────────────────────────────────────────────

_BIN_DIR="${HOME}/bin"

install-bin() {
  local file="$1"
  local bin_dir="${2:-$_BIN_DIR}"

  [[ -z "$file" ]]   && { echo "Usage: install-bin <file> [bin_dir]" >&2; return 1; }
  [[ ! -f "$file" ]] && { echo "Error: '$file' is not a file" >&2; return 1; }

  chmod +x "$file" || return 1
  mkdir -p "$bin_dir"
  cp "$file" "$bin_dir/$(basename "$file")" && echo "→ Installed: $bin_dir/$(basename "$file")"
}

# install-appimage — install an AppImage to $_BIN_DIR (or a given dir)
install-appimage() {
  local appimage="$1"
  local bin_dir="${2:-$_BIN_DIR}"

  [[ -z "$appimage" ]] && { echo "Usage: install-appimage <path-to.AppImage> [bin_dir]" >&2; return 1; }
  [[ ! -f "$appimage" ]] && { echo "Error: '$appimage' not found." >&2; return 1; }
  [[ "$appimage" != *.AppImage ]] && echo "Warning: No .AppImage extension. Proceeding anyway..."

  appimage="$(realpath "$appimage")"
  local appname="$(basename "$appimage" .AppImage)"

  echo "→ Installing: $appname"

  _require fusermount3 "fuse fuse-libs" || return 1
  _require fd fd || return 1

  if ! lsmod | grep -q fuse; then
    echo "→ Loading FUSE kernel module..."
    sudo modprobe fuse || { echo "Error: Failed to load FUSE module." >&2; return 1; }
  fi

  chmod +x "$appimage" || { echo "Error: chmod failed." >&2; return 1; }
  mkdir -p "$bin_dir"
  local dest="${bin_dir}/${appname}.AppImage"
  cp "$appimage" "$dest" || { echo "Error: Failed to copy to $dest" >&2; return 1; }
  echo "→ Copied to $dest"

  if [[ ":$PATH:" != *":${bin_dir}:"* ]]; then
    echo "→ Adding $bin_dir to PATH in ~/.zshrc"
    echo "export PATH=\"${bin_dir}:\$PATH\"" >> ~/.zshrc
    export PATH="${bin_dir}:$PATH"
  fi

  echo "→ Extracting desktop entry & icon..."
  local tmp_dir
  tmp_dir="$(mktemp -d)"
  local extracted_dir="${tmp_dir}/squashfs-root"

  (cd "$tmp_dir" && "$dest" --appimage-extract &>/dev/null)

  if [[ -d "$extracted_dir" ]]; then
    local desktop_src desktop_dest
    desktop_src="$(fd -d1 -e desktop . "$extracted_dir" | head -1)"
    if [[ -n "$desktop_src" ]]; then
      desktop_dest="${HOME}/.local/share/applications/${appname}.desktop"
      mkdir -p ~/.local/share/applications
      cp "$desktop_src" "$desktop_dest"
      sed -i "s|Exec=.*|Exec=${dest}|g" "$desktop_dest"
      echo "→ Desktop entry: $desktop_dest"
    fi

    local icon_src icon_ext icon_dest
    icon_src="$(fd -d1 -H '^\.DirIcon$' "$extracted_dir" | head -1)"
    [[ -z "$icon_src" ]] && \
      icon_src="$(fd -d1 -e png -e svg . "$extracted_dir" | head -1)"
    [[ -z "$icon_src" ]] && \
      icon_src="$(fd -e png -e svg . "$extracted_dir/usr/share/icons" 2>/dev/null | head -1)"

    if [[ -n "$icon_src" ]]; then
      icon_ext="${icon_src##*.}"
      icon_dest="${HOME}/.local/share/icons/${appname}.${icon_ext}"
      mkdir -p ~/.local/share/icons
      cp -L "$icon_src" "$icon_dest"
      [[ -n "$desktop_dest" ]] && sed -i "s|Icon=.*|Icon=${icon_dest}|g" "$desktop_dest"
      echo "→ Icon: $icon_dest"
    fi
  else
    echo "Warning: Could not extract desktop entry (non-fatal)."
  fi

  rm -rf "$tmp_dir"

  echo "\n✓ Done. Run with: ${appname}.AppImage"
  echo "  Or launch from your app menu (may require re-login)."
}

# kill-port - kills all the ports
kill-port() {
  if [[ $# -eq 0 ]]; then
    echo "Usage: kill-port <port1> [port2] ..." >&2
    return 1
  fi

  local failed=0

  for port in "$@"; do
    if ! [[ "$port" =~ ^[0-9]+$ ]]; then
      echo "✗ '$port' is not a valid port number" >&2
      ((failed++))
      continue
    fi

    local pids
    pids=$(lsof -ti tcp:"$port" 2>/dev/null)

    if [[ -z "$pids" ]]; then
      echo "~ :$port — nothing listening"
      continue
    fi

    echo "$pids" | xargs kill -9 2>/dev/null
    echo "✓ :$port killed (PID(s): $(echo $pids | tr '\n' ' '))"
  done

  return $failed
}

# ── Network & PATH Diagnostics ────────────────────────────────────────────────

# what-ip — show local (LAN) and public IPv4/IPv6 addresses
what-ip() {
  _require ip iproute || return 1
  _require curl curl   || return 1

  echo "Local"
  echo "  IPv4: $(ip -4 addr show scope global | awk '/inet / {print $2}' | cut -d/ -f1 | paste -sd ', ' -)"
  echo "  IPv6: $(ip -6 addr show scope global | awk '/inet6 / {print $2}' | cut -d/ -f1 | paste -sd ', ' -)"
  echo
  echo "Public"
  echo "  IPv4: $(curl -4 -s --max-time 3 https://ifconfig.me || echo 'unavailable')"
  echo "  IPv6: $(curl -6 -s --max-time 3 https://ifconfig.me || echo 'unavailable')"
}

# paths — list every directory on $PATH, flagging missing and duplicate entries
paths() {
  local i=1 dir seen=()
  for dir in $path; do
    if [[ ! -d $dir ]]; then
      printf "%s  \e[31m[missing]\e[0m\n" "$dir"
    elif (( ${seen[(Ie)$dir]} )); then
      printf "%s  \e[33m[duplicate]\e[0m\n" "$dir"
    else
      printf "%s\n" "$dir"
      seen+=("$dir")
    fi
    (( i++ ))
  done
}
