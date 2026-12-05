#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"
runtime_root="${ANSIBLE_AWS_SPOT_BGP_RUNTIME_ROOT:-/private/tmp/clammy-aws-spot-bgp-wireguard}"
mkdir -p "$runtime_root/tmp" "$runtime_root/cp" "$runtime_root/home"
export ANSIBLE_LOCAL_TEMP="${ANSIBLE_LOCAL_TEMP:-$runtime_root/tmp}"
export ANSIBLE_REMOTE_TEMP=/tmp/ansible-remote
export ANSIBLE_SSH_CONTROL_PATH_DIR="${ANSIBLE_SSH_CONTROL_PATH_DIR:-$runtime_root/cp}"
export ANSIBLE_HOME="${ANSIBLE_HOME:-$runtime_root/home}"
export ANSIBLE_COLLECTIONS_PATH="${ANSIBLE_COLLECTIONS_PATH:-${ANSIBLE_COLLECTIONS_PATHS:-$HOME/.clammy-ng-ansible/collections}}"
export ANSIBLE_ROLES_PATH="${ANSIBLE_ROLES_PATH:-$HOME/.clammy-ng-ansible/roles:/usr/share/ansible/roles:/etc/ansible/roles}"
ansible_playbook="${ANSIBLE_PLAYBOOK:-ansible-playbook}"
"$ansible_playbook" -i inventory/router-experiment.yml -i inventory/aws-spot-bgp-wireguard.yml playbooks/aws_spot_bgp_wireguard.yml --syntax-check
if grep -Eq 'import_playbook:.*(home|full)\.yml|hosts:.*clammy-ng' playbooks/aws_spot_bgp_wireguard.yml; then
  echo 'AWS Spot BGP WireGuard experiment must remain isolated from production entrypoints' >&2
  exit 1
fi
grep -F 'Table = off' playbooks/aws_spot_bgp_wireguard.yml >/dev/null
grep -F 'lanefu.clammy.frr' playbooks/aws_spot_bgp_wireguard.yml >/dev/null
grep -F 'lanefu.clammy.foomuuri' playbooks/aws_spot_bgp_wireguard.yml >/dev/null
printf 'ok - AWS Spot BGP over WireGuard experiment is isolated and syntactically valid\n'
