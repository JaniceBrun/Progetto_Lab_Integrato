"""Check Checkov custom per il Terraform del laboratorio.

Traducono in policy-as-code le regole di docs/Cloud/guide/rules.md che i check
predefiniti di Checkov non coprono. Vengono caricati tramite
`external-checks-dir` in .checkov.yaml (root del repository).

| ID         | Regola di progetto                                                        |
| ---------- | ------------------------------------------------------------------------- |
| CKV_LAB_1  | Ingress da Internet solo su 80/443 (il WAF è l'unico ingresso pubblico)   |
| CKV_LAB_2  | SSH da indirizzi IP solo con CIDR /32 (IP del team verso il bastion)      |
| CKV_LAB_3  | Bucket S3 senza force_destroy (deletion protection del tfstate)           |
| CKV_LAB_4  | Volume root EC2 cifrato con CMK dedicata (kms_key_id esplicito)           |
"""

from __future__ import annotations

import ipaddress
from typing import Any

from checkov.common.models.enums import CheckCategories, CheckResult
from checkov.terraform.checks.resource.base_resource_check import BaseResourceCheck

INTERNET_CIDRS = {"0.0.0.0/0", "::/0"}
ALLOWED_PUBLIC_PORTS = {80, 443}


def _first(conf: dict[str, Any], key: str) -> Any:
    """Restituisce il primo valore di un attributo (Checkov li incapsula in liste)."""
    value = conf.get(key)
    if isinstance(value, list):
        return value[0] if value else None
    return value


def _as_list(value: Any) -> list[Any]:
    if value is None:
        return []
    if isinstance(value, list):
        flat: list[Any] = []
        for item in value:
            flat.extend(item if isinstance(item, list) else [item])
        return flat
    return [value]


def _as_int(value: Any) -> int | None:
    try:
        return int(value)
    except (TypeError, ValueError):
        return None


def _is_ingress(conf: dict[str, Any], resource_type: str) -> bool:
    if resource_type == "aws_security_group_rule":
        return _first(conf, "type") == "ingress"
    return True


def _rule_cidrs(conf: dict[str, Any]) -> list[str]:
    cidrs: list[str] = []
    for key in ("cidr_ipv4", "cidr_ipv6", "cidr_blocks", "ipv6_cidr_blocks"):
        cidrs.extend(str(c) for c in _as_list(conf.get(key)) if c is not None)
    return cidrs


def _port_range(conf: dict[str, Any]) -> tuple[int | None, int | None, bool]:
    """(from_port, to_port, all_traffic)."""
    protocol = str(_first(conf, "ip_protocol") or _first(conf, "protocol") or "").lower()
    all_traffic = protocol in {"-1", "all"}
    return _as_int(_first(conf, "from_port")), _as_int(_first(conf, "to_port")), all_traffic


def _ingress_rules(conf: dict[str, Any], resource_type: str) -> list[dict[str, Any]]:
    """Normalizza regole standalone e blocchi ingress inline di aws_security_group."""
    if resource_type == "aws_security_group":
        return [r for r in _as_list(conf.get("ingress")) if isinstance(r, dict)]
    return [conf] if _is_ingress(conf, resource_type) else []


class InternetIngressOnlyWebPorts(BaseResourceCheck):
    def __init__(self) -> None:
        super().__init__(
            name="LAB - Ingress da Internet consentito solo su 80/443 (WAF unico ingresso pubblico)",
            id="CKV_LAB_1",
            categories=(CheckCategories.NETWORKING,),
            supported_resources=(
                "aws_vpc_security_group_ingress_rule",
                "aws_security_group_rule",
                "aws_security_group",
            ),
        )

    def scan_resource_conf(self, conf: dict[str, Any]) -> CheckResult:
        for rule in _ingress_rules(conf, self.entity_type):
            if not INTERNET_CIDRS.intersection(_rule_cidrs(rule)):
                continue
            from_port, to_port, all_traffic = _port_range(rule)
            if all_traffic or from_port is None or to_port is None:
                return CheckResult.FAILED
            if from_port != to_port or from_port not in ALLOWED_PUBLIC_PORTS:
                return CheckResult.FAILED
        return CheckResult.PASSED


class SshIngressOnlyHostCidr(BaseResourceCheck):
    def __init__(self) -> None:
        super().__init__(
            name="LAB - SSH da indirizzi IP consentito solo da CIDR /32 (o SG come sorgente)",
            id="CKV_LAB_2",
            categories=(CheckCategories.NETWORKING,),
            supported_resources=(
                "aws_vpc_security_group_ingress_rule",
                "aws_security_group_rule",
                "aws_security_group",
            ),
        )

    def scan_resource_conf(self, conf: dict[str, Any]) -> CheckResult:
        result = CheckResult.PASSED
        for rule in _ingress_rules(conf, self.entity_type):
            from_port, to_port, all_traffic = _port_range(rule)
            covers_ssh = all_traffic or (
                from_port is not None and to_port is not None and from_port <= 22 <= to_port
            )
            if not covers_ssh:
                continue
            for cidr in _rule_cidrs(rule):
                try:
                    network = ipaddress.ip_network(cidr, strict=False)
                except ValueError:
                    # Valore non risolvibile staticamente (es. var senza default):
                    # lo garantisce la validation della variabile Terraform.
                    result = CheckResult.UNKNOWN
                    continue
                if network.prefixlen != network.max_prefixlen:
                    return CheckResult.FAILED
        return result


class S3BucketNoForceDestroy(BaseResourceCheck):
    def __init__(self) -> None:
        super().__init__(
            name="LAB - Bucket S3 senza force_destroy (deletion protection del tfstate)",
            id="CKV_LAB_3",
            categories=(CheckCategories.BACKUP_AND_RECOVERY,),
            supported_resources=("aws_s3_bucket",),
        )

    def scan_resource_conf(self, conf: dict[str, Any]) -> CheckResult:
        force_destroy = _first(conf, "force_destroy")
        if force_destroy is True or str(force_destroy).lower() == "true":
            return CheckResult.FAILED
        return CheckResult.PASSED


class Ec2RootVolumeCmk(BaseResourceCheck):
    def __init__(self) -> None:
        super().__init__(
            name="LAB - Volume root EC2 cifrato con CMK dedicata (kms_key_id esplicito)",
            id="CKV_LAB_4",
            categories=(CheckCategories.ENCRYPTION,),
            supported_resources=("aws_instance",),
        )

    def scan_resource_conf(self, conf: dict[str, Any]) -> CheckResult:
        root = _first(conf, "root_block_device")
        if not isinstance(root, dict):
            return CheckResult.FAILED
        encrypted = _first(root, "encrypted")
        kms_key_id = _first(root, "kms_key_id")
        if (encrypted is True or str(encrypted).lower() == "true") and kms_key_id:
            return CheckResult.PASSED
        return CheckResult.FAILED


check_internet_ingress = InternetIngressOnlyWebPorts()
check_ssh_cidr = SshIngressOnlyHostCidr()
check_s3_force_destroy = S3BucketNoForceDestroy()
check_ec2_root_cmk = Ec2RootVolumeCmk()
