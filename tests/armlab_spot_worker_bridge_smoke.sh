#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"
runtime_root="${ANSIBLE_ARMLAB_SPOT_RUNTIME_ROOT:-/private/tmp/clammy-armlab-spot-worker}"
mkdir -p "$runtime_root/tmp" "$runtime_root/cp" "$runtime_root/home" "$runtime_root/remote"
export ANSIBLE_LOCAL_TEMP="${ANSIBLE_LOCAL_TEMP:-$runtime_root/tmp}"
export ANSIBLE_REMOTE_TEMP="${ANSIBLE_REMOTE_TEMP:-$runtime_root/remote}"
export ANSIBLE_SSH_CONTROL_PATH_DIR="${ANSIBLE_SSH_CONTROL_PATH_DIR:-$runtime_root/cp}"
export ANSIBLE_HOME="${ANSIBLE_HOME:-$runtime_root/home}"
export ANSIBLE_COLLECTIONS_PATH="${ANSIBLE_COLLECTIONS_PATH:-$HOME/.clammy-ng-ansible/collections}"
export ANSIBLE_COLLECTIONS_PATHS="${ANSIBLE_COLLECTIONS_PATHS:-$HOME/.clammy-ng-ansible/collections}"
export ANSIBLE_ROLES_PATH="${ANSIBLE_ROLES_PATH:-$HOME/.clammy-ng-ansible/roles:/usr/share/ansible/roles:/etc/ansible/roles}"
ansible_playbook="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
if [[ -x "$repo_root/venv/bin/ansible-playbook" && -z "${ANSIBLE_PLAYBOOK:-}" ]]; then
  ansible_playbook="$repo_root/venv/bin/ansible-playbook"
fi

"$ansible_playbook" -i inventory/router-experiment.yml \
  -i inventory/aws-spot-armlab-workers.yml \
  playbooks/armlab_spot_worker_bridge.yml --syntax-check

if grep -Eq 'import_playbook:.*(home|full)\.yml|hosts:.*clammy-ng' \
  playbooks/armlab_spot_worker_bridge.yml; then
  echo 'ArmLab Spot bridge must remain isolated from production entrypoints' >&2
  exit 1
fi
grep -F 'Table = off' playbooks/armlab_spot_worker_bridge.yml >/dev/null
grep -F 'ARMLAB_SPOT_FROM_WORKER' playbooks/armlab_spot_worker_bridge.yml >/dev/null
grep -F '172.17.28.5/32' host_vars/test-router-1.yml >/dev/null
printf 'ok - ArmLab Spot worker bridge is isolated and syntactically valid\n'
