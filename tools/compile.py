#!/usr/bin/env python3
"""Verify/audit Dafny and publish native Elixir only after the backend succeeds."""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import shutil
import sys
import tempfile

from common import PLUGIN, ToolError, dafny_tool, run


def compile_source(source: Path, destination: Path) -> None:
    if not source.is_file() or source.suffix != ".dfy":
        raise ToolError(f"Expected an existing .dfy source file: {source}")
    if destination.suffix != ".ex":
        raise ToolError("The output filename must end in .ex.")
    _, dafny = dafny_tool()
    if not PLUGIN.is_file():
        raise ToolError("Backend is not built. Run: python3 tools/build_backend.py")
    if shutil.which("elixirc") is None:
        raise ToolError("Put Elixir 1.18+ and its Erlang/OTP tools on PATH (elixirc is missing).")
    audit = run([dafny, "audit", str(source)])
    print(audit, end="")
    if "Dafny auditor completed with 0 findings" not in audit.splitlines():
        raise ToolError("Dafny audit reported trust findings; no Elixir output was published.")
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-") as temporary:
        stem = Path(temporary) / "generated"
        print(run([
            dafny, "build", "--target", "ex", "--plugin", str(PLUGIN),
            "--spill-translation",
            "--enforce-determinism", "--analyze-proofs", "--verify-included-files",
            "--optimize-erasable-datatype-wrapper", "false",
            "--output", str(stem), str(source),
        ]), end="")
        generated = stem.with_suffix(".ex")
        if not generated.is_file():
            raise ToolError("The backend did not produce the requested .ex library.")
        destination.parent.mkdir(parents=True, exist_ok=True)
        staging: Path | None = None
        try:
            with tempfile.NamedTemporaryFile(
                prefix=f".{destination.name}.", suffix=".tmp", dir=destination.parent, delete=False,
            ) as stream:
                staging = Path(stream.name)
                with generated.open("rb") as compiled:
                    shutil.copyfileobj(compiled, stream)
            os.replace(staging, destination)
        finally:
            if staging is not None:
                staging.unlink(missing_ok=True)
    print(f"Verified Elixir library: {destination}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--output", "-o", required=True, type=Path)
    args = parser.parse_args()
    compile_source(args.source.resolve(), args.output.resolve())
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ToolError, OSError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
