#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

runtime_root="${ANSIBLE_ROUTER_EXPERIMENT_RUNTIME_ROOT:-/private/tmp/clammy-router-experiment}"
mkdir -p "$runtime_root/tmp" "$runtime_root/cp"
export ANSIBLE_LOCAL_TEMP="${ANSIBLE_LOCAL_TEMP:-$runtime_root/tmp}"
export ANSIBLE_SSH_CONTROL_PATH_DIR="${ANSIBLE_SSH_CONTROL_PATH_DIR:-$runtime_root/cp}"

ansible_playbook="ansible-playbook"
ansible_inventory="ansible-inventory"
if [[ -x venv/bin/ansible-playbook ]]; then
  ansible_playbook="venv/bin/ansible-playbook"
  ansible_inventory="venv/bin/ansible-inventory"
fi

"$ansible_playbook" \
  -i inventory/router-experiment.yml \
  playbooks/router_experiment.yml \
  --syntax-check

inventory_graph="$($ansible_inventory -i inventory/router-experiment.yml --graph)"
grep -F 'test-router-1' <<<"$inventory_graph" >/dev/null
grep -F 'test-router-2' <<<"$inventory_graph" >/dev/null

if grep -Eq 'import_playbook:.*(home|full)\.yml|hosts:.*clammy-ng' playbooks/router_experiment.yml; then
  echo 'router experiment playbook must remain isolated from production entrypoints' >&2
  exit 1
fi

grep -F 'router_lab_experiment' playbooks/router_experiment.yml >/dev/null
grep -F 'router_lab_experiment:' inventory/router-experiment.yml >/dev/null
printf 'ok - router experiment playbook is isolated and syntactically valid\n'
