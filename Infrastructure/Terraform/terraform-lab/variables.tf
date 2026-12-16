variable "aws_region" {
  description = "Regione AWS"
  type        = string
}

variable "availability_zone" {
  description = "AZ delle subnet (es. us-east-1a)"
  type        = string
}

variable "project" {
  description = "Nome progetto"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", var.project))
    error_message = "project deve usare caratteri minuscoli, numeri e trattini."
  }
}

variable "environment" {
  description = "Ambiente"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", var.environment))
    error_message = "environment deve usare caratteri minuscoli, numeri e trattini."
  }
}

variable "tags" {
  description = "Tag aggiuntivi"
  type        = map(string)
  default     = {}
}

variable "vpc_cidr" {
  description = "CIDR della VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "CIDR subnet pubblica"
  type        = string
  default     = "10.0.1.0/24"
}

variable "private_subnet_cidr" {
  description = "CIDR subnet privata"
  type        = string
  default     = "10.0.2.0/24"
}

variable "team_ssh_cidrs" {
  description = "IP del team (solo /32) autorizzati a SSH sul bastion"
  type        = list(string)

  validation {
    condition     = length(var.team_ssh_cidrs) > 0 && alltrue([for c in var.team_ssh_cidrs : can(cidrhost(c, 0)) && endswith(c, "/32")])
    error_message = "team_ssh_cidrs deve contenere almeno un CIDR valido di tipo /32."
  }
}

variable "bootstrap_public_key" {
  description = "Chiave SSH PUBBLICA di bootstrap"
  type        = string

  # La chiave finisce tra apici singoli nello user_data (bash): niente apici né a-capo
  validation {
    condition     = can(regex("^ssh-[a-z0-9-]+ [A-Za-z0-9+/=]+( [^'\\r\\n]*)?$", var.bootstrap_public_key))
    error_message = "Fornire una sola chiave pubblica SSH (ssh-ed25519 / ssh-rsa ...), senza apici o a-capo."
  }
}

variable "instance_sizing" {
  description = "Tipo istanza e volume root per ruolo"
  type = object({
    # t3.medium (2 vCPU / 4 GB): minimo per nginx + ModSecurity + OWASP CRS
    waf = optional(object({
      instance_type = optional(string, "t3.medium")
      volume_gb     = optional(number, 30)
    }), {})
    bastion = optional(object({
      instance_type = optional(string, "t3.micro")
      volume_gb     = optional(number, 10)
    }), {})
    juice = optional(object({
      instance_type = optional(string, "t3.small")
      volume_gb     = optional(number, 20)
    }), {})
    # Manager + Indexer + Dashboard all-in-one: sotto t3.large l'indexer va in OOM
    wazuh = optional(object({
      instance_type = optional(string, "t3.large")
      volume_gb     = optional(number, 60)
    }), {})
  })
  default = {}
}

variable "flow_logs_retention_days" {
  description = "Retention dei VPC Flow Logs"
  type        = number
  default     = 365
}

variable "ansible_user" {
  description = "Utente SSH usato da Ansible"
  type        = string
  default     = "ubuntu"
}

variable "team_ssh_public_keys" {
  description = "Chiavi SSH PUBBLICHE del team installate su tutte le VM via cloud-init (oltre a quella di bootstrap)"
  type        = list(string)
  default     = []

  # Le chiavi finiscono tra apici singoli nello user_data (bash): niente apici né a-capo
  validation {
    condition     = alltrue([for k in var.team_ssh_public_keys : can(regex("^ssh-[a-z0-9-]+ [A-Za-z0-9+/=]+( [^'\\r\\n]*)?$", k))])
    error_message = "team_ssh_public_keys deve contenere solo chiavi pubbliche SSH (ssh-ed25519 / ssh-rsa ...), una per elemento, senza apici o a-capo."
  }
}

variable "instance_profile_name" {
  description = "Instance profile IAM esistente da associare alle VM (es. LabInstanceProfile nel Learner Lab); null = nessuno"
  type        = string
  default     = null
}

# ------------------------- ansible-pull -------------------------
variable "ansible_repo_url" {
  description = "Repository Git da cui le VM eseguono ansible-pull"
  type        = string
  default     = "https://github.com/JaniceBrun/Progetto_Lab_Integrato.git"

  validation {
    condition     = can(regex("^https://[A-Za-z0-9./_-]+$", var.ansible_repo_url))
    error_message = "ansible_repo_url deve essere un URL https senza apici, spazi o caratteri speciali."
  }
}

# Branch, directory e versione finiscono tra apici nello script di bootstrap:
# si ammettono solo caratteri sicuri per evitare iniezioni nello user_data.
variable "ansible_repo_branch" {
  description = "Branch del repository usato da ansible-pull"
  type        = string
  default     = "dev"

  validation {
    condition     = can(regex("^[A-Za-z0-9._/-]+$", var.ansible_repo_branch))
    error_message = "ansible_repo_branch può contenere solo lettere, cifre, '.', '_', '/' e '-'."
  }
}

variable "ansible_playbook_dir" {
  description = "Directory dei playbook nel repository (relativa alla root)"
  type        = string
  default     = "dev/ansible"

  validation {
    condition     = can(regex("^[A-Za-z0-9._/-]+$", var.ansible_playbook_dir)) && !strcontains(var.ansible_playbook_dir, "..")
    error_message = "ansible_playbook_dir deve essere un percorso relativo semplice (lettere, cifre, '.', '_', '/', '-'; niente '..')."
  }
}

variable "wazuh_version" {
  description = "Versione pinnata dei pacchetti Wazuh passata ai playbook"
  type        = string
  default     = "4.14.10-1"

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+-[0-9]+$", var.wazuh_version))
    error_message = "wazuh_version deve avere il formato X.Y.Z-N (es. 4.14.10-1)."
  }
}
