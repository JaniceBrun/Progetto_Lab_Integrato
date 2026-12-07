variable "name_prefix" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "bastion_allowed_cidrs" {
  description = "CIDR (/32) del team ammessi in SSH sul bastion"
  type        = list(string)
}
