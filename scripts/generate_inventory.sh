#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IP="$(terraform -chdir="${ROOT_DIR}/terraform" output -raw vm_public_ip)"
KEY_PATH="${HOME}/.ssh/id_ed25519"

if [[ ! -f "${KEY_PATH}" ]]; then
  echo "Private SSH key not found at ${KEY_PATH}. Update KEY_PATH in the script to match your key." >&2
  exit 1
fi

cat > "${ROOT_DIR}/ansible/inventory.ini" <<EOT
[nextcloud]
nextcloud-vm ansible_host=${IP} ansible_user=ubuntu ansible_ssh_private_key_file=${KEY_PATH} ansible_python_interpreter=/usr/bin/python3
EOT

chmod 600 "${ROOT_DIR}/ansible/inventory.ini"
echo "Inventory generated: ansible/inventory.ini (host ${IP})"
