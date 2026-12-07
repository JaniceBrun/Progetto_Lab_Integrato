output "security_group_ids" {
  description = "ID dei security group per ruolo"
  value = {
    waf     = aws_security_group.waf.id
    bastion = aws_security_group.bastion.id
    juice   = aws_security_group.juice.id
    wazuh   = aws_security_group.wazuh.id
  }
}
