#!/data/data/com.termux/files/usr/bin/bash
# OpenCode Termux Installer
# Restores OpenCode from backup tarball

set -euo pipefail

BACKUP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARBALL=$(ls -t "$BACKUP_DIR"/opencode-termux-backup-*.tar.gz 2>/dev/null | head -n1)

if [ -z "$TARBALL" ] || [ ! -f "$TARBALL" ]; then
    echo "Error: No backup tarball found in $BACKUP_DIR"
    exit 1
fi

echo "Found backup: $(basename "$TARBALL")"
echo "Installing OpenCode for Termux..."

# Extract to a temporary location first
TMPDIR=$(mktemp -d)
tar -xzf "$TARBALL" -C "$TMPDIR"

PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"

# Install launcher
echo "Installing launcher to $PREFIX/bin/opencode..."
mkdir -p "$PREFIX/bin"
cp "$TMPDIR/usr/bin/opencode" "$PREFIX/bin/opencode"
chmod +x "$PREFIX/bin/opencode"

# Install OpenCode binary
echo "Installing OpenCode binary to $PREFIX/lib/opencode-214/opencode..."
mkdir -p "$PREFIX/lib/opencode-214"
cp "$TMPDIR/usr/lib/opencode-214/opencode" "$PREFIX/lib/opencode-214/opencode"
chmod +x "$PREFIX/lib/opencode-214/opencode"

# Install glibc
echo "Installing glibc to $PREFIX/glibc..."
mkdir -p "$PREFIX/glibc"
cp -r "$TMPDIR/usr/glibc/"* "$PREFIX/glibc/"

# Cleanup
rm -rf "$TMPDIR"

echo ""
echo "✅ OpenCode installed successfully!"
echo ""
echo "Run 'opencode' to start."
echo ""
echo "Note: This version is v2.1.4 (the version in the backup)."
echo "To update in the future, you'll need to repeat this process with a newer backup."