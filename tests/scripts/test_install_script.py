"""Regression tests for the POSIX installer argument validation."""

import re
import shlex
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
INSTALLER = ROOT / "scripts/install.sh"


def validator_function() -> str:
    source = INSTALLER.read_text(encoding="utf-8")
    match = re.search(r"(?ms)^validate_args\(\) \{\n.*?^\}", source)
    assert match is not None, "validate_args() function was not found"
    return match.group(0)


@pytest.mark.parametrize(
    "version",
    [
        "6.19.84",
        "6.19.84+brightcrest.2",
        "1.2.3+brightcrest.10",
    ],
)
def test_validate_args_accepts_supported_versions(version: str) -> None:
    script = "\n".join(
        [
            "write_install_log() { :; }",
            "fail() { printf '%s\\n' \"$*\" >&2; exit 1; }",
            "voice_local=0",
            'torch_backend=""',
            f"fcc_install_version={shlex.quote(version)}",
            validator_function(),
            "validate_args",
        ]
    )
    result = subprocess.run(
        ["sh", "-c", script],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 0, result.stdout + result.stderr


@pytest.mark.parametrize(
    "version",
    [
        "v6.19.84+brightcrest.2",
        "6.19.84+other.2",
        "6.19.84+brightcrest.02",
        "6.19.84+BRIGHTCREST.2",
    ],
)
def test_validate_args_rejects_unsupported_versions(version: str) -> None:
    script = "\n".join(
        [
            "write_install_log() { :; }",
            "fail() { printf '%s\\n' \"$*\" >&2; exit 1; }",
            "voice_local=0",
            'torch_backend=""',
            f"fcc_install_version={shlex.quote(version)}",
            validator_function(),
            "validate_args",
        ]
    )
    result = subprocess.run(
        ["sh", "-c", script],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode != 0
    assert "FCC_INSTALL_VERSION must be" in result.stderr
