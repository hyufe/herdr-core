#!/usr/bin/env bash
set -euo pipefail

RUST_TOOLCHAIN="1.95.0"
ZIG_VERSION="0.16.0"
CARGO_DENY_VERSION="0.19.9"

mkdir -p "$HOME/.local/bin"

# Persist PATH exports in ~/.bashrc for non-interactive shells too.
if [ -f "$HOME/.bashrc" ]; then
  sed -i '/case \$- in/,/esac/d' "$HOME/.bashrc" 2>/dev/null || true
fi
if [ -f "$HOME/.bashrc" ]; then
  grep -qxF 'export PATH="$HOME/.bun/bin:$HOME/.local/bin:$PATH"' "$HOME/.bashrc" || \
    echo 'export PATH="$HOME/.bun/bin:$HOME/.local/bin:$PATH"' >> "$HOME/.bashrc"
fi
export PATH="$HOME/.bun/bin:$HOME/.local/bin:$PATH"

# Initialize the vendored Ghostty submodule used to build libghostty-vt.
git submodule update --init --depth 1 vendor/ghostty

# Install the pinned Rust toolchain, components, and Windows check target.
if ! rustup toolchain list | grep -q "^${RUST_TOOLCHAIN}"; then
  rustup toolchain install "$RUST_TOOLCHAIN" \
    --profile minimal \
    --component clippy,rustfmt,llvm-tools \
    --target x86_64-pc-windows-msvc
else
  rustup component add --toolchain "$RUST_TOOLCHAIN" clippy rustfmt llvm-tools >/dev/null
  rustup target add --toolchain "$RUST_TOOLCHAIN" x86_64-pc-windows-msvc >/dev/null
fi
rustup default "$RUST_TOOLCHAIN" >/dev/null

# Map uname architecture to release asset names (Linux only for binary downloads).
if [ "$(uname -s)" = "Linux" ]; then
  case "$(uname -m)" in
    x86_64)
      ZIG_ARCH="x86_64-linux"
      DENY_TARGET="x86_64-unknown-linux-musl"
      ;;
    aarch64|arm64)
      ZIG_ARCH="aarch64-linux"
      DENY_TARGET="aarch64-unknown-linux-musl"
      ;;
    *)
      echo "unsupported Linux architecture: $(uname -m)" >&2
      exit 1
      ;;
  esac

  if ! command -v zig >/dev/null 2>&1 || [ "$(zig version)" != "$ZIG_VERSION" ]; then
    zig_dir="$HOME/.local/zig-${ZIG_VERSION}"
    rm -rf "$zig_dir"
    mkdir -p "$zig_dir"
    curl -fsSL "https://ziglang.org/download/${ZIG_VERSION}/zig-${ZIG_ARCH}-${ZIG_VERSION}.tar.xz" \
      | tar -xJ --strip-components=1 -C "$zig_dir"
    ln -sfn "$zig_dir/zig" "$HOME/.local/bin/zig"
  fi

  if ! command -v just >/dev/null 2>&1; then
    curl --proto '=https' --tlsv1.2 -sSf https://just.systems/install.sh \
      | bash -s -- --to "$HOME/.local/bin"
  fi

  if ! command -v cargo-deny >/dev/null 2>&1 || \
    [ "$(cargo-deny --version)" != "cargo-deny ${CARGO_DENY_VERSION}" ]; then
    tmp_deny="$(mktemp -d)"
    trap 'rm -rf "$tmp_deny"' EXIT
    curl -fsSL "https://github.com/EmbarkStudios/cargo-deny/releases/download/${CARGO_DENY_VERSION}/cargo-deny-${CARGO_DENY_VERSION}-${DENY_TARGET}.tar.gz" \
      | tar -xz --strip-components=1 -C "$tmp_deny" "cargo-deny-${CARGO_DENY_VERSION}-${DENY_TARGET}/cargo-deny"
    install -m 0755 "$tmp_deny/cargo-deny" "$HOME/.local/bin/cargo-deny"
    rm -rf "$tmp_deny"
    trap - EXIT
  fi
fi

# Warm Cargo dependencies from Cargo.lock.
cargo fetch --locked
