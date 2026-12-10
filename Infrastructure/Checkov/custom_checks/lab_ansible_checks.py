"""Check Checkov custom per i ruoli Ansible del laboratorio.

Caricati tramite `external-checks-dir` in .checkov.yaml (root del repository).

| ID         | Regola di progetto                                                          |
| ---------- | --------------------------------------------------------------------------- |
| CKV_LAB_5  | copy/template devono dichiarare `mode` (permessi espliciti su config/cert)  |
| CKV_LAB_6  | Niente download con curl/wget passato in pipe a shell/gpg (supply chain)    |
"""

from __future__ import annotations

import re
from typing import Any

from checkov.ansible.checks.base_ansible_task_check import BaseAnsibleTaskCheck
from checkov.common.models.enums import CheckCategories, CheckResult
from checkov.yaml_doc.enums import BlockType

DOWNLOAD_PIPE = re.compile(r"\b(curl|wget)\b[^\n|]*\|", re.IGNORECASE)


class FileModulesExplicitMode(BaseAnsibleTaskCheck):
    def __init__(self) -> None:
        super().__init__(
            name="LAB - copy/template devono impostare permessi espliciti (mode)",
            id="CKV_LAB_5",
            categories=(CheckCategories.GENERAL_SECURITY,),
            supported_modules=(
                "ansible.builtin.copy",
                "copy",
                "ansible.builtin.template",
                "template",
            ),
            block_type=BlockType.ARRAY,
        )

    def scan_conf(self, conf: Any) -> tuple[CheckResult, dict[str, Any]]:
        if isinstance(conf, dict) and conf.get("mode") not in (None, ""):
            return CheckResult.PASSED, self.entity_conf
        return CheckResult.FAILED, self.entity_conf


class NoDownloadPipedToShell(BaseAnsibleTaskCheck):
    def __init__(self) -> None:
        super().__init__(
            name="LAB - Nessun download curl/wget in pipe (usare get_url + modulo dedicato)",
            id="CKV_LAB_6",
            categories=(CheckCategories.SUPPLY_CHAIN,),
            supported_modules=("ansible.builtin.shell", "shell"),
            block_type=BlockType.ARRAY,
        )

    def scan_conf(self, conf: Any) -> tuple[CheckResult, dict[str, Any]]:
        command = conf.get("cmd", "") if isinstance(conf, dict) else conf
        if isinstance(command, str) and DOWNLOAD_PIPE.search(command):
            return CheckResult.FAILED, self.entity_conf
        return CheckResult.PASSED, self.entity_conf


check_file_mode = FileModulesExplicitMode()
check_download_pipe = NoDownloadPipedToShell()
