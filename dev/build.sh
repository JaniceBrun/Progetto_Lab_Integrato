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
    ;;
  destroy)
    echo "==> Terraform destroy"
    terraform destroy
    ;;
esac

run_ansible_checks

echo "==> Completato"
echo "Le VM eseguono ansible-pull una sola volta al primo avvio (cloud-init), senza timer periodico."
echo "Per riallineare una VM al repository: sudo systemctl start ansible-pull-lab.service"

print_wazuh_access() {
  local bastion_ip wazuh_ip
  bastion_ip="$(terraform output -raw bastion_public_ip 2>/dev/null)" || return 0
  wazuh_ip="$(terraform output -raw wazuh_private_ip 2>/dev/null)" || return 0
  [[ -n "$bastion_ip" && -n "$wazuh_ip" ]] || return 0

  echo
  echo "==> Accesso a Wazuh Dashboard (tunnel SSH tramite bastion)"
  echo "    1. In un terminale dedicato (lasciarlo aperto):"
  echo "         ssh -N -L 8443:${wazuh_ip}:443 ubuntu@${bastion_ip}"
  echo "    2. Aprire nel browser: https://localhost:8443"
  echo "       Il certificato è autofirmato: accettare l'avviso del browser."
  echo "    3. Utente: admin - password generata sulla VM, leggibile con:"
  echo "         ssh -J ubuntu@${bastion_ip} ubuntu@${wazuh_ip} 'sudo cat /etc/wazuh-dashboard/.wazuh_admin_pass'"
  echo "    Dopo l'apply ansible-pull impiega alcuni minuti: se il file password non esiste"
  echo "    ancora, l'installazione è in corso (sudo journalctl -u ansible-pull-lab.service -f)."
}

if [[ "$MODE" == "apply" ]]; then
  print_wazuh_access
fi
