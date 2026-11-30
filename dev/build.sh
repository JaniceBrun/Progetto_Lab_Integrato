#!/usr/bin/env bash
set -Eeuo pipefail

# build.sh: orchestration locale per Terraform e verifica Ansible.
# Architettura PULL: lo script NON usa SSH o ansible-playbook verso le VM.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

MODE="${1:-apply}"
TF_PLAN="$SCRIPT_DIR/tfplan.binary"
export TF_IN_AUTOMATION=1

require_command() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "ERRORE: '$1' non trovato nel PATH." >&2
    exit 1
  fi
}

case "$MODE" in
  apply|plan|syntax|destroy) ;;
  *)
    echo "Uso: ./build.sh [apply|plan|syntax|destroy]" >&2
    exit 2
    ;;
esac

run_ansible_checks() {
  if command -v ansible-playbook >/dev/null 2>&1; then
    export ANSIBLE_CONFIG="$SCRIPT_DIR/ansible/ansible.cfg"
    echo "==> Controllo sintassi Ansible"
    ansible-playbook --syntax-check -i 'localhost,' -c local ansible/wazuh.yml
    ansible-playbook --syntax-check -i 'localhost,' -c local ansible/waf.yml
    ansible-playbook --syntax-check -i 'localhost,' -c local ansible/juiceshop.yml

    if command -v ansible-lint >/dev/null 2>&1; then
      echo "==> Lint Ansible"
      ansible-lint ansible/wazuh.yml ansible/waf.yml ansible/juiceshop.yml
    else
      echo "INFO: ansible-lint non installato; controllo sintassi completato."
    fi
  else
    echo "AVVISO: ansible-playbook non è installato nel sistema locale."
    echo "        Le verifiche Ansible sono state saltate; eseguirle su Ubuntu con:"
    echo "        sudo apt-get install -y ansible"
    echo "        ANSIBLE_CONFIG=ansible/ansible.cfg ansible-playbook --syntax-check -i 'localhost,' -c local ansible/wazuh.yml"
  fi
}

if [[ "$MODE" == "syntax" ]]; then
  run_ansible_checks
  exit 0
fi

require_command terraform

update_ssh_config() {
  local bastion_ip wazuh_ip ssh_dir ssh_config tmp_file

  bastion_ip="$(terraform output -raw bastion_public_ip 2>/dev/null || true)"
  wazuh_ip="$(terraform output -raw wazuh_private_ip 2>/dev/null || true)"

  if [[ -z "$bastion_ip" || -z "$wazuh_ip" ]]; then
    echo "AVVISO: output SSH Terraform assenti; ~/.ssh/config non aggiornato." >&2
    return 0
  fi

  ssh_dir="${HOME}/.ssh"
  ssh_config="${ssh_dir}/config"
  mkdir -p "$ssh_dir"
  chmod 700 "$ssh_dir"

  tmp_file="$(mktemp)"
  if [[ -f "$ssh_config" ]]; then
    awk '
      $0 == "# BEGIN labtest-terraform-managed-ssh" { skip=1; next }
      $0 == "# END labtest-terraform-managed-ssh" { skip=0; next }
      !skip { print }
    ' "$ssh_config" > "$tmp_file"
  fi

  cat >> "$tmp_file" <<EOF

# BEGIN labtest-terraform-managed-ssh
Host bastion
    HostName ${bastion_ip}
    User ubuntu
    IdentityFile ~/.ssh/id_ed25519
    IdentitiesOnly yes
    ForwardAgent yes

Host wazuh
    HostName ${wazuh_ip}
    User ubuntu
    IdentityFile ~/.ssh/id_ed25519
    IdentitiesOnly yes
    ProxyJump bastion
# END labtest-terraform-managed-ssh
EOF

  mv "$tmp_file" "$ssh_config"
  chmod 600 "$ssh_config"
  echo "==> ~/.ssh/config aggiornato con gli IP Terraform"
}

remove_ssh_config_entries() {
  local ssh_config tmp_file
  ssh_config="${HOME}/.ssh/config"

  if [[ ! -f "$ssh_config" ]]; then
    return 0
  fi

  tmp_file="$(mktemp)"
  awk '
    $0 == "# BEGIN labtest-terraform-managed-ssh" { skip=1; next }
    $0 == "# END labtest-terraform-managed-ssh" { skip=0; next }
    !skip { print }
  ' "$ssh_config" > "$tmp_file"

  mv "$tmp_file" "$ssh_config"
  chmod 600 "$ssh_config"
  echo "==> Entry Terraform rimosse da ~/.ssh/config"
}

echo "==> Terraform format check"
terraform fmt -check -recursive

echo "==> Terraform init"
terraform init -upgrade

if [[ "$MODE" == "apply" ]]; then
  echo "==> Avvio sequenza: init -> validate -> plan -> apply"
fi

echo "==> Terraform validate"
terraform validate

case "$MODE" in
  plan)
    echo "==> Terraform plan"
    terraform plan -out="$TF_PLAN"
    echo "==> Plan completato alle $(date '+%Y-%m-%d %H:%M:%S %Z')"
    ;;
  apply)
    echo "==> Terraform plan"
    terraform plan -out="$TF_PLAN"

    echo "==> Terraform apply"
    terraform apply "$TF_PLAN"

    APPLY_COMPLETED_AT="$(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo "==> Terraform apply completato alle $APPLY_COMPLETED_AT"
    rm -f "$TF_PLAN"
    update_ssh_config
    ;;
  destroy)
    echo "==> Terraform destroy"
    terraform destroy
    remove_ssh_config_entries
    ;;
esac

run_ansible_checks

echo "==> Completato"
echo "Le VM eseguono ansible-pull autonomamente tramite cloud-init/timer."
echo "Per rilanciare manualmente da una singola VM: sudo systemctl start ansible-pull-lab.service"
