"""Shared tool discovery for the pinned Dafny compiler extension."""

from __future__ import annotations

import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
DAFNY_VERSION = "4.11.0"
PLUGIN = ROOT / "src/DafnyElixir/bin/Release/net8.0/DafnyElixir.dll"


class ToolError(RuntimeError):
    """An actionable toolchain or compilation failure."""


def run(command: list[str], *, cwd: Path = ROOT) -> str:
    env = dict(os.environ, DOTNET_CLI_TELEMETRY_OPTOUT="1", DOTNET_NOLOGO="1")
    try:
        result = subprocess.run(
            command, cwd=cwd, env=env, text=True, encoding="utf-8",
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=300,
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        raise ToolError(f"Could not run {command[0]}: {error}") from error
    if result.returncode:
        raise ToolError(f"Command failed ({result.returncode}): {' '.join(command)}\n{result.stdout}")
    return result.stdout


def dafny_tool() -> tuple[Path, str]:
    configured = os.environ.get("DAFNY_HOME")
    if not configured:
        raise ToolError("Set DAFNY_HOME to the extracted official Dafny 4.11.0 bundle directory.")
    home = Path(configured).expanduser().resolve()
    executable = home / ("dafny.exe" if os.name == "nt" else "dafny")
    for dependency in (executable, home / "DafnyCore.dll", home / "DafnyRuntime.dll"):
        if not dependency.is_file():
            raise ToolError(f"Incomplete Dafny bundle: missing {dependency}")
    version = run([str(executable), "--version"]).strip()
    if version.split("+", 1)[0] != DAFNY_VERSION:
        raise ToolError(f"Dafny {DAFNY_VERSION} is required; found {version!r}.")
    return home, str(executable)


def dotnet_tool() -> str:
    configured = os.environ.get("DOTNET", "dotnet")
    executable = shutil.which(configured)
    if executable is None:
        raise ToolError("Install the .NET 8 SDK and put dotnet on PATH, or set DOTNET to its executable.")
    version = run([executable, "--version"]).strip()
    if not version.startswith("8."):
        raise ToolError(f"The .NET 8 SDK is required; found {version!r}.")
    return executable
