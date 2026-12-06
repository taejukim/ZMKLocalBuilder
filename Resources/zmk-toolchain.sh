#!/bin/bash
# ZMK Local Builder - native macOS toolchain helper.
#
# The SwiftUI app calls this script for everything that touches the toolchain,
# so the same steps can be run and debugged from a terminal.
#
#   zmk-toolchain.sh status
#   zmk-toolchain.sh setup-base
#   zmk-toolchain.sh setup-ws <revision> [--refresh]
#   zmk-toolchain.sh build <revision> <board> <shield> <config_dir> <build_dir> <artifact_path> [--snippet NAME]...
#
# Lines starting with "==> " mark progress steps and "ARTIFACT=" reports the
# produced firmware. Everything lives under $ZMKLOCAL_HOME (default ~/.zmklocal).
# The path deliberately contains no spaces because Zephyr builds do not handle
# them reliably.

set -euo pipefail

ZL_HOME="${ZMKLOCAL_HOME:-$HOME/.zmklocal}"
ZMK_REMOTE_BASE="${ZMKLOCAL_REMOTE_BASE:-https://github.com/slicemk}"
SDK_VERSION="0.16.8"
VENV="$ZL_HOME/venv"
SDK_DIR="$ZL_HOME/sdk/zephyr-sdk-$SDK_VERSION"
WS_ROOT="$ZL_HOME/workspaces"
DL_DIR="$ZL_HOME/downloads"

# GUI apps do not inherit the login shell PATH, so build it explicitly.
export PATH="$VENV/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
export PIP_DISABLE_PIP_VERSION_CHECK=1

case "$(uname -m)" in
	arm64) SDK_HOST="macos-aarch64" ;;
	x86_64) SDK_HOST="macos-x86_64" ;;
	*) echo "ERROR: unsupported architecture $(uname -m)" >&2; exit 1 ;;
esac

# Pinned from https://github.com/zephyrproject-rtos/sdk-ng/releases/download/v0.16.8/sha256.sum
sdk_sha256() {
	case "$1" in
		zephyr-sdk-0.16.8_macos-aarch64_minimal.tar.xz) echo e1432a80ad9ec85dd3fdc5607b981ef66bc93ee383e47cac47527a5debd85361 ;;
		toolchain_macos-aarch64_arm-zephyr-eabi.tar.xz) echo 91986ff78f4de0c401de7fb8cb4094ea6dc5112a9e60c8c757372ac54516baa2 ;;
		zephyr-sdk-0.16.8_macos-x86_64_minimal.tar.xz) echo e172e20337467d2e3b97d683dc1ed3816eb8f108cc773a7c0a46e39f61a38aa2 ;;
		toolchain_macos-x86_64_arm-zephyr-eabi.tar.xz) echo 2bc24fff7b8ec3ed785022563e5d913191203a0bd32eeb38903840bfdef4b955 ;;
		*) return 1 ;;
	esac
}

step() { echo "==> $*"; }
die() { echo "ERROR: $*" >&2; exit 1; }

# Directory name for a revision (branch, tag or commit).
ws_dir() { echo "$WS_ROOT/$(printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_')"; }

# Zephyr 3.5 is known to work with Python 3.10-3.13. Prefer those, newest first.
find_python() {
	local c v
	for c in \
		/opt/homebrew/bin/python3.13 /usr/local/bin/python3.13 \
		/opt/homebrew/bin/python3.12 /usr/local/bin/python3.12 \
		/opt/homebrew/bin/python3.11 /usr/local/bin/python3.11 \
		/opt/homebrew/bin/python3.10 /usr/local/bin/python3.10 \
		"$HOME"/.pyenv/versions/3.1[0-3]*/bin/python3 \
		/opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3; do
		[ -x "$c" ] || continue
		v="$("$c" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null)" || continue
		case "$v" in
			3.1[0-3]) echo "$c"; return 0 ;;
		esac
	done
	return 1
}

cmd_status() {
	local py
	if py="$(find_python)"; then echo "python=$py"; else echo "python=missing"; fi
	if [ -x "$VENV/bin/west" ] && [ -x "$VENV/bin/cmake" ] && [ -x "$VENV/bin/ninja" ]; then
		echo "venv=ok"
	else
		echo "venv=missing"
	fi
	if [ -x "$SDK_DIR/arm-zephyr-eabi/bin/arm-zephyr-eabi-gcc" ]; then echo "sdk=ok"; else echo "sdk=missing"; fi
	if command -v git >/dev/null 2>&1; then echo "git=ok"; else echo "git=missing"; fi
	if command -v dtc >/dev/null 2>&1; then echo "dtc=ok"; else echo "dtc=missing"; fi
	local d
	if [ -d "$WS_ROOT" ]; then
		for d in "$WS_ROOT"/*/; do
			[ -f "$d/.zmklocal-ready" ] || continue
			echo "workspace=$(cat "$d/.zmklocal-ready")"
		done
	fi
	echo "home=$ZL_HOME"
}

download_verified() {
	local name="$1" url="$2" expected actual
	expected="$(sdk_sha256 "$name")" || die "no pinned checksum for $name"
	mkdir -p "$DL_DIR"
	if [ -f "$DL_DIR/$name" ]; then
		actual="$(shasum -a 256 "$DL_DIR/$name" | cut -d' ' -f1)"
		[ "$actual" = "$expected" ] && return 0
		rm -f "$DL_DIR/$name"
	fi
	step "Downloading $name"
	curl -fL --retry 3 --progress-bar -o "$DL_DIR/$name.part" "$url"
	actual="$(shasum -a 256 "$DL_DIR/$name.part" | cut -d' ' -f1)"
	[ "$actual" = "$expected" ] || die "checksum mismatch for $name"
	mv "$DL_DIR/$name.part" "$DL_DIR/$name"
}

cmd_setup_base() {
	local py
	py="$(find_python)" || die "Python 3.10-3.13 not found. Install one with: brew install python@3.13"
	command -v git >/dev/null 2>&1 || die "git not found. Install Xcode Command Line Tools: xcode-select --install"
	mkdir -p "$ZL_HOME"

	if [ ! -x "$VENV/bin/python" ]; then
		step "Creating Python virtual environment ($py)"
		"$py" -m venv "$VENV"
	fi
	step "Installing west, cmake and ninja"
	"$VENV/bin/python" -m pip install --quiet --upgrade pip
	# CMake 4 drops compatibility with old cmake_minimum_required() calls that
	# Zephyr 3.5 modules still use, so stay on 3.x.
	"$VENV/bin/python" -m pip install --quiet "west>=1.2" "cmake>=3.20,<4" "ninja>=1.11"

	if [ ! -x "$SDK_DIR/arm-zephyr-eabi/bin/arm-zephyr-eabi-gcc" ]; then
		local base="https://github.com/zephyrproject-rtos/sdk-ng/releases/download/v$SDK_VERSION"
		local minimal="zephyr-sdk-${SDK_VERSION}_${SDK_HOST}_minimal.tar.xz"
		local arm="toolchain_${SDK_HOST}_arm-zephyr-eabi.tar.xz"
		download_verified "$minimal" "$base/$minimal"
		download_verified "$arm" "$base/$arm"
		step "Extracting Zephyr SDK $SDK_VERSION"
		rm -rf "$SDK_DIR"
		mkdir -p "$ZL_HOME/sdk"
		tar -xf "$DL_DIR/$minimal" -C "$ZL_HOME/sdk"
		tar -xf "$DL_DIR/$arm" -C "$SDK_DIR"
		[ -x "$SDK_DIR/arm-zephyr-eabi/bin/arm-zephyr-eabi-gcc" ] || die "ARM toolchain missing after extraction"
	fi
	step "Base toolchain ready"
}

cmd_setup_ws() {
	local rev="${1:-}" refresh="${2:-}"
	[ -n "$rev" ] || die "usage: setup-ws <revision> [--refresh]"
	[ -x "$VENV/bin/west" ] || die "run setup-base first"
	local ws
	ws="$(ws_dir "$rev")"

	if [ -f "$ws/.zmklocal-ready" ] && [ "$refresh" != "--refresh" ]; then
		step "Workspace for $rev already prepared"
		return 0
	fi
	rm -f "$ws/.zmklocal-ready"
	mkdir -p "$ws/config"
	cat > "$ws/config/west.yml" <<EOF
manifest:
  remotes:
    - name: zmkfork
      url-base: $ZMK_REMOTE_BASE
  projects:
    - name: zmk
      remote: zmkfork
      revision: $rev
      import: app/west.yml
  self:
    path: config
EOF
	cd "$ws"
	if [ ! -d "$ws/.west" ]; then
		step "Initializing west workspace for $rev"
		west init -l config
	fi
	step "Fetching ZMK, Zephyr and modules for $rev (this takes a while the first time)"
	west update --narrow --fetch-opt=--depth=1
	step "Installing Zephyr Python requirements"
	"$VENV/bin/python" -m pip install --quiet -r "$ws/zephyr/scripts/requirements-base.txt"
	echo "$rev" > "$ws/.zmklocal-ready"
	step "Workspace for $rev ready"
}

cmd_build() {
	[ $# -ge 6 ] || die "usage: build <revision> <board> <shield> <config_dir> <build_dir> <artifact_path> [--snippet NAME]..."
	local rev="$1" board="$2" shield="$3" config_dir="$4" build_dir="$5" artifact="$6"
	shift 6
	local snippet_args=() snippets=""
	while [ $# -gt 0 ]; do
		case "$1" in
			--snippet) [ $# -ge 2 ] || die "--snippet needs a name"; snippet_args+=(-S "$2"); snippets="$snippets $2"; shift 2 ;;
			*) die "unknown build option $1" ;;
		esac
	done
	local ws
	ws="$(ws_dir "$rev")"
	[ -f "$ws/.zmklocal-ready" ] || die "workspace for $rev is not prepared"
	[ -x "$SDK_DIR/arm-zephyr-eabi/bin/arm-zephyr-eabi-gcc" ] || die "Zephyr SDK missing, run setup-base"

	# Zephyr cannot change snippets in an existing build directory.
	local pristine=auto
	if [ -d "$build_dir" ] && [ "$(cat "$build_dir/.zmklocal-snippets" 2>/dev/null)" != "$snippets" ]; then
		pristine=always
	fi

	export ZEPHYR_TOOLCHAIN_VARIANT=zephyr
	export ZEPHYR_SDK_INSTALL_DIR="$SDK_DIR"
	cd "$ws"
	step "Building $board / $shield on $rev"
	local start=$SECONDS
	# Point CMake at this workspace's Zephyr directly instead of running
	# "west zephyr-export", which would register a package in ~/.cmake.
	west build -p "$pristine" -s zmk/app -d "$build_dir" -b "$board" ${snippet_args[@]+"${snippet_args[@]}"} -- \
		-DZephyr_DIR="$ws/zephyr/share/zephyr-package/cmake" \
		-DSHIELD="$shield" -DZMK_CONFIG="$config_dir"
	echo "$snippets" > "$build_dir/.zmklocal-snippets"
	[ -f "$build_dir/zephyr/zmk.uf2" ] || die "build finished but zmk.uf2 was not produced"
	mkdir -p "$(dirname "$artifact")"
	cp "$build_dir/zephyr/zmk.uf2" "$artifact"
	step "Build finished in $((SECONDS - start))s"
	echo "ARTIFACT=$artifact"
}

main() {
	local cmd="${1:-}"
	[ $# -gt 0 ] && shift
	case "$cmd" in
		status) cmd_status ;;
		setup-base) cmd_setup_base ;;
		setup-ws) cmd_setup_ws "$@" ;;
		build) cmd_build "$@" ;;
		*) die "unknown command '$cmd' (expected status, setup-base, setup-ws, build)" ;;
	esac
}

main "$@"
