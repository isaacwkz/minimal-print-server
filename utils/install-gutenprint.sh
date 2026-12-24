#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tarball="${script_dir}/gutenprint-5.3.5-arm64.tar.gz"

if [ ! -f "${tarball}" ]; then
  echo "Error: expected Gutenprint tarball not found at ${tarball}" >&2
  exit 1
fi

if [ "$(uname -m)" != "aarch64" ]; then
  echo "Warning: expected aarch64 host, detected $(uname -m)." >&2
fi

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  SUDO="sudo"
fi

echo "Extracting Gutenprint 5.3.5 ARM64 into /..."
${SUDO} tar -xzf "${tarball}" -C /

echo "Updating shared library cache..."
${SUDO} ldconfig

echo "Restarting CUPS..."
${SUDO} systemctl restart cups

echo "Gutenprint 5.3.5 installation complete."
