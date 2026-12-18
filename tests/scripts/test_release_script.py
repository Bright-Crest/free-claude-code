"""Contracts for the Linux-only manual GitHub Release command."""

import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
RELEASE_SCRIPT = ROOT / "scripts/release.sh"


@pytest.mark.skipif(shutil.which("sh") is None, reason="requires a POSIX shell")
def test_release_script_has_valid_shell_syntax() -> None:
    result = subprocess.run(
        ["sh", "-n", str(RELEASE_SCRIPT)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 0, result.stdout + result.stderr


def test_release_script_builds_and_publishes_only_github_assets() -> None:
    script = RELEASE_SCRIPT.read_text(encoding="utf-8")
    assert "Bright-Crest/free-claude-code" in script
    assert "brightcrest" in script
    assert "uv build --no-sources --out-dir" in script
    assert "scripts/validate_release.py" in script
    assert "git push origin" in script
    assert "gh release create" in script
    assert "gh release upload" in script
    assert "gh release download" in script
    assert "sha256sum" in script
    assert '[ "$BRANCH" = main ]' in script
    assert 'elif [ "$RELEASE_DRAFT" = "false" ]' in script
    assert "uv publish" not in script
    assert "scripts/build_macos_launcher.py" not in script
    assert "macos-latest" not in script
