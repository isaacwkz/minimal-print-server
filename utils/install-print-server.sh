#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ -d "${script_dir}/bin" ] && [ -d "${script_dir}/utils" ]; then
  payload_dir="${script_dir}"
elif [ -d "${script_dir}/../bin" ] && [ -d "${script_dir}/../utils" ]; then
  payload_dir="$(cd "${script_dir}/.." && pwd)"
else
  echo "Error: could not locate bin/ and utils/ directories alongside this installer." >&2
  exit 1
fi

required_files=(
  "bin/print-server"
  "bin/print-cli-client"
  "utils/mount-sdcard.sh"
  "utils/mount-sdcard.service"
  "utils/printer-auto-enable.sh"
  "utils/printer-auto-enable.service"
  "utils/printer-auto-enable.timer"
  "utils/print-server.service"
)

for rel_path in "${required_files[@]}"; do
  if [ ! -f "${payload_dir}/${rel_path}" ]; then
    echo "Error: missing required installer file: ${payload_dir}/${rel_path}" >&2
    exit 1
  fi
done

if [ "$(uname -m)" != "aarch64" ]; then
  echo "Warning: expected aarch64 host, detected $(uname -m)." >&2
fi

if [ "$(id -u)" -eq 0 ]; then
  SUDO=""
  if [ -n "${SUDO_USER:-}" ] && [ "${SUDO_USER}" != "root" ]; then
    target_user="${SUDO_USER}"
  else
    target_user="root"
  fi
else
  SUDO="sudo"
  target_user="$(id -un)"
fi

target_home="$(getent passwd "${target_user}" | cut -d: -f6 || true)"
if [ -z "${target_home}" ]; then
  echo "Error: could not determine home directory for user '${target_user}'." >&2
  exit 1
fi

target_bin="${target_home}/bin"
if [ "$(id -u)" -eq 0 ]; then
  install -d -m 755 -o "${target_user}" -g "${target_user}" "${target_bin}"
else
  mkdir -p "${target_bin}"
fi

install_user_bin() {
  local src="$1"
  local dst="$2"
  if [ "$(id -u)" -eq 0 ]; then
    install -m 755 -o "${target_user}" -g "${target_user}" "${src}" "${dst}"
  else
    install -m 755 "${src}" "${dst}"
  fi
}

sync_service() {
  local service_name="$1"
  local tmp_file
  local rc=0

  tmp_file=$(mktemp)
  sed -e "s|@USER@|${target_user}|g" -e "s|@HOME@|${target_home}|g" \
    "${payload_dir}/utils/${service_name}" > "${tmp_file}" || rc=$?

  if [ "${rc}" -eq 0 ] && ! ${SUDO} cmp -s "${tmp_file}" "/etc/systemd/system/${service_name}"; then
    echo "Installing /etc/systemd/system/${service_name}..."
    ${SUDO} install -m 644 -o root -g root "${tmp_file}" "/etc/systemd/system/${service_name}" || rc=$?
    if [ "${rc}" -eq 0 ]; then
      ${SUDO} systemctl daemon-reload || rc=$?
    fi
  fi

  rm -f "${tmp_file}"
  return "${rc}"
}

echo "Installing mount-sdcard script to ${target_bin}..."
install_user_bin "${payload_dir}/utils/mount-sdcard.sh" "${target_bin}/mount-sdcard.sh"

# Ensure mount-sdcard.service exists, stays up-to-date, and is enabled for boot.
sync_service mount-sdcard.service
${SUDO} systemctl is-enabled --quiet mount-sdcard.service || ${SUDO} systemctl enable mount-sdcard.service

sdcard_mounted=true
if ! mountpoint -q /mnt/sdcard; then
  echo "Starting mount-sdcard.service..."
  if ! ${SUDO} systemctl start mount-sdcard.service; then
    echo "Warning: mount-sdcard.service failed to start (SD card may not be inserted); continuing..." >&2
    sdcard_mounted=false
  fi
fi

echo "Installing printer-auto-enable script to ${target_bin}..."
install_user_bin "${payload_dir}/utils/printer-auto-enable.sh" "${target_bin}/printer-auto-enable.sh"

# Ensure printer-auto-enable service and timer exist, stay up-to-date, and poll every 20s.
sync_service printer-auto-enable.service
sync_service printer-auto-enable.timer
${SUDO} systemctl enable --now printer-auto-enable.timer && ${SUDO} systemctl restart printer-auto-enable.timer

if ! ${SUDO} systemctl is-active --quiet printer-auto-enable.timer; then
  echo "printer-auto-enable.timer failed to start:" >&2
  ${SUDO} systemctl status --no-pager -n 15 printer-auto-enable.timer >&2 || true
  exit 1
fi

# Deploy print-server and print-cli-client, managing print-server.service.
if [ -f /etc/systemd/system/print-server.service ]; then
  echo "Stopping existing print-server.service..."
  ${SUDO} systemctl stop print-server.service
else
  echo "No print-server.service found; stopping any manual instance..."
  ${SUDO} pkill -x print-server || true
fi

echo "Installing binaries to ${target_bin}..."
install_user_bin "${payload_dir}/bin/print-server" "${target_bin}/print-server"
install_user_bin "${payload_dir}/bin/print-cli-client" "${target_bin}/print-cli-client"

installed_version=$("${target_bin}/print-server" -v 2>/dev/null || echo "unknown")
echo "Installed print-server version: ${installed_version}"

sync_service print-server.service
${SUDO} systemctl is-enabled --quiet print-server.service || ${SUDO} systemctl enable print-server.service

if [ "${sdcard_mounted}" = true ]; then
  echo "Starting print-server.service..."
  ${SUDO} systemctl start print-server.service

  if ! ${SUDO} systemctl is-active --quiet print-server.service; then
    echo "print-server.service failed to start:" >&2
    ${SUDO} systemctl status --no-pager -n 15 print-server.service >&2 || true
    exit 1
  fi

  echo "Installation complete; print-server.service and printer-auto-enable.timer are active."
else
  echo "Warning: skipping start of print-server.service because /mnt/sdcard is not mounted." >&2
  echo "Installation complete without SD card; binaries and services are installed and enabled, and printer-auto-enable.timer is active."
  echo "Insert the SD card and reboot (or run 'sudo systemctl start mount-sdcard.service print-server.service') to start print-server."
fi
