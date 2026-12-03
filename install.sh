#!/usr/bin/env bash
# =============================================================================
# install.sh - Instalador de dotfiles DWM + touchpad (Debian / Arch)
# Se ejecuta de forma LOCAL desde la carpeta clonada de URL_REPO.
# Uso: chmod +x install.sh && ./install.sh   (NO ejecutar como root)
# =============================================================================

# ADVERTENCIA: ESTE SCRIPT FUE CREADO CON CLAUDE Y NO SE RECOMIENDA USAR. SU PROPOSITO ES UN SCRIPT QUE AUTOMATIZA LA INSTALACION DE DWM.
# PUEDE PRESENTAR FALLAS!!!

set -euo pipefail

URL_REPO="https://github.com/voidandromeda00/backup-dwm.git"
URL_NERD="https://github.com/ryanoasis/nerd-fonts/releases/download/v3.5.1/JetBrainsMono.zip"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_NAME="$(basename "${BASH_SOURCE[0]}")"
DWM_DIR="$HOME/.dwm"
SRC_DIR="$DWM_DIR/sources"
FONT_DIR="$HOME/.local/share/fonts"
XORG_CONF_DIR="/etc/X11/xorg.conf.d"
TOUCHPAD_CONF="30-touchpad.conf"

# --- Utilidades --------------------------------------------------------------
info() { printf '\033[1;34m[INFO]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m[ OK ]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[WARN]\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31m[ERR ]\033[0m %s\n' "$*" >&2; }

if [[ $EUID -eq 0 ]]; then
    err "No ejecutes este script como root. Usa tu usuario normal (se pedirá sudo cuando haga falta)."
    exit 1
fi

command -v sudo >/dev/null 2>&1 || { err "Se necesita 'sudo' instalado y configurado."; exit 1; }

# --- Detectar distribución ---------------------------------------------------
DISTRO=""
if [[ -r /etc/os-release ]]; then
    . /etc/os-release
    case " ${ID:-} ${ID_LIKE:-} " in
        *" arch "*)   DISTRO="arch" ;;
        *" debian "*|*" ubuntu "*) DISTRO="debian" ;;
    esac
fi
[[ -n "$DISTRO" ]] || { err "Distribución no soportada (solo Debian/derivadas y Arch/derivadas)."; exit 1; }
info "Distribución detectada: $DISTRO"

# --- Descargar fuente Nerd Font (usada por Debian y como fallback en Arch) ---
install_nerd_font_from_url() {
    info "Descargando JetBrainsMono Nerd Font desde URL_NERD..."
    local tmp
    tmp="$(mktemp -d)"
    if command -v curl >/dev/null 2>&1; then
        curl -fL "$URL_NERD" -o "$tmp/JetBrainsMono.zip"
    else
        wget -O "$tmp/JetBrainsMono.zip" "$URL_NERD"
    fi
    mkdir -p "$FONT_DIR/JetBrainsMonoNerdFont"
    unzip -o -q "$tmp/JetBrainsMono.zip" -d "$FONT_DIR/JetBrainsMonoNerdFont"
    rm -rf "$tmp"
    fc-cache -f "$FONT_DIR"
    ok "Fuente instalada en $FONT_DIR/JetBrainsMonoNerdFont"
}

# --- Instalación de paquetes -------------------------------------------------
install_debian() {
    info "Actualizando índices de APT..."
    sudo apt-get update

    info "Instalando paquetes en Debian..."
    sudo apt-get install -y \
        build-essential git curl wget pkg-config \
        xorg xinit x11-xserver-utils xserver-xorg-input-libinput \
        libx11-dev libxft-dev libxinerama-dev libxrandr-dev \
        libfreetype6-dev libfontconfig1-dev \
        dmenu fontconfig \
        brightnessctl pavucontrol \
        network-manager network-manager-gnome \
        unzip zip p7zip-full tar xz-utils bzip2 gzip

    # unrar: en Debian está en non-free; si no, unrar-free
    sudo apt-get install -y unrar 2>/dev/null \
        || sudo apt-get install -y unrar-free 2>/dev/null \
        || warn "No se pudo instalar unrar/unrar-free (omitido)."

    install_nerd_font_from_url
}

install_arch() {
    info "Sincronizando e instalando paquetes en Arch..."
    sudo pacman -Syu --needed --noconfirm \
        base-devel git curl wget \
        xorg-server xorg-xinit xorg-xrandr xf86-input-libinput \
        libx11 libxft libxinerama libxrandr freetype2 fontconfig \
        dmenu \
        brightnessctl pavucontrol \
        networkmanager network-manager-applet \
        unzip zip p7zip unrar tar xz bzip2 gzip

    # Fuente: repos primero, URL_NERD como respaldo
    if pacman -Si ttf-jetbrains-mono-nerd >/dev/null 2>&1; then
        info "Instalando ttf-jetbrains-mono-nerd desde los repositorios..."
        sudo pacman -S --needed --noconfirm ttf-jetbrains-mono-nerd
        ok "Fuente instalada desde repositorios."
    else
        warn "ttf-jetbrains-mono-nerd no está en los repos; usando URL_NERD."
        install_nerd_font_from_url
    fi
}

case "$DISTRO" in
    debian) install_debian ;;
    arch)   install_arch ;;
esac

# --- Obtener archivos del repo (local; clona solo si falta) ------------------
REPO_DIR="$SCRIPT_DIR"
if [[ ! -d "$REPO_DIR/dwm" && ! -d "$REPO_DIR/slstatus" ]]; then
    warn "No se encontraron 'dwm' ni 'slstatus' junto al script. Clonando $URL_REPO ..."
    REPO_DIR="$(mktemp -d)/backup-dwm"
    git clone "$URL_REPO" "$REPO_DIR"
fi
info "Usando archivos de: $REPO_DIR"

# --- Organizar ~/.dwm --------------------------------------------------------
mkdir -p "$DWM_DIR" "$SRC_DIR"

shopt -s dotglob nullglob

# 1) Carpetas dwm y slstatus -> ~/.dwm/sources/
for d in dwm slstatus; do
    if [[ -d "$REPO_DIR/$d" ]]; then
        rm -rf "${SRC_DIR:?}/$d"
        cp -a "$REPO_DIR/$d" "$SRC_DIR/$d"
        ok "$d -> $SRC_DIR/$d"
    else
        warn "No existe la carpeta '$d' en el repo."
    fi
done

# 2) Archivos sueltos -> ~/.dwm/  (y otras carpetas, excepto .git/dwm/slstatus)
for item in "$REPO_DIR"/*; do
    name="$(basename "$item")"
    case "$name" in
        .git|dwm|slstatus|"$SCRIPT_NAME"|"$TOUCHPAD_CONF"|README*|LICENSE*|.gitignore) continue ;;
    esac
    cp -a "$item" "$DWM_DIR/"
    ok "$name -> $DWM_DIR/"
done

# Hacer ejecutables los scripts .sh sueltos (autostart, etc.)
find "$DWM_DIR" -maxdepth 1 -type f -name '*.sh' -exec chmod +x {} +

shopt -u dotglob nullglob

# --- Touchpad ----------------------------------------------------------------
TP_FILE="$(find "$REPO_DIR" -name "$TOUCHPAD_CONF" -not -path '*/.git/*' | head -n 1)"
if [[ -n "$TP_FILE" ]]; then
    sudo mkdir -p "$XORG_CONF_DIR"
    sudo install -Dm644 "$TP_FILE" "$XORG_CONF_DIR/$TOUCHPAD_CONF"
    ok "$TOUCHPAD_CONF -> $XORG_CONF_DIR/"
else
    warn "No se encontró $TOUCHPAD_CONF en el repo."
fi

# --- Compilar e instalar dwm y slstatus --------------------------------------
for d in dwm slstatus; do
    if [[ -d "$SRC_DIR/$d" ]]; then
        info "Compilando e instalando $d..."
        ( cd "$SRC_DIR/$d" && sudo make clean install )
        ok "$d instalado."
    fi
done

# --- Sesión para display managers (opcional) ---------------------------------
if [[ ! -f /usr/share/xsessions/dwm.desktop ]]; then
    sudo mkdir -p /usr/share/xsessions
    sudo tee /usr/share/xsessions/dwm.desktop >/dev/null <<'EOF'
[Desktop Entry]
Name=dwm
Comment=Dynamic window manager
Exec=dwm
Type=XSession
EOF
    ok "Creada sesión /usr/share/xsessions/dwm.desktop"
fi

# --- NetworkManager ----------------------------------------------------------
info "Habilitando NetworkManager..."
sudo systemctl enable NetworkManager || warn "No se pudo habilitar NetworkManager."

# --- Fin ---------------------------------------------------------------------
echo
ok "Instalación completada."
info "Inicia dwm con 'startx' (asegúrate de tener 'exec dwm' en tu ~/.xinitrc) o elige la sesión 'dwm' en tu display manager."
info "Reinicia para que se apliquen la configuración del touchpad y NetworkManager."
