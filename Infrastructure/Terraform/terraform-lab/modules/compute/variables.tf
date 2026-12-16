variable "name" {
  description = "Nome completo dell'istanza"
  type        = string
}

variable "role" {
  description = "Ruolo della VM (waf, bastion, juice, wazuh)"
  type        = string
}

variable "ami_id" {
  description = "AMI da usare"
  type        = string
}

variable "instance_type" {
  description = "Tipo di istanza"
  type        = string
}

variable "volume_gb" {
  description = "Dimensione del volume root in GB"
  type        = number
}

variable "subnet_id" {
  description = "Subnet dell'istanza"
  type        = string
}

variable "security_group_ids" {
  description = "Security group associati"
  type        = list(string)
}

variable "key_name" {
  description = "Key pair di bootstrap"
  type        = string
}

variable "kms_key_arn" {
  description = "CMK per cifrare il volume root"
  type        = string
}

variable "private_ip" {
  description = "IP privato fisso dell'istanza (null = assegnato da DHCP)"
  type        = string
  default     = null
}

variable "instance_profile_name" {
  description = "Instance profile IAM esistente (es. LabInstanceProfile nel Learner Lab); null = nessuno"
  type        = string
  default     = null
}

variable "user_data" {
  description = "Script cloud-init eseguito al primo avvio"
  type        = string
  default     = null
}
