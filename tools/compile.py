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


def compile_sources(
    sources: list[Path], destination: Path, native_sources: list[Path], allow_externs: bool,
) -> None:
    for source in sources:
        if not source.is_file() or source.suffix != ".dfy":
            raise ToolError(f"Expected an existing .dfy source file: {source}")
    for native in native_sources:
        if not native.is_file() or native.suffix != ".ex":
            raise ToolError(f"Expected an existing native .ex source file: {native}")
        if native == destination:
            raise ToolError("The generated output must not overwrite a native input file.")
    if destination.suffix != ".ex":
        raise ToolError("The output filename must end in .ex.")
    _, dafny = dafny_tool()
    if not PLUGIN.is_file():
        raise ToolError("Backend is not built. Run: python3 tools/build_backend.py")
    if shutil.which("elixir") is None:
        raise ToolError("Put Elixir 1.18+ and its Erlang/OTP tools on PATH (elixir is missing).")
    source_names = [str(source) for source in sources]
    audit_command = [dafny, "audit"]
    if allow_externs:
        # Print the report without turning expected extern findings into a
        # warning failure. The backend checks every exact-tree assumption and
        # permits only explicit native contracts, never arbitrary proof escapes.
        audit_command += ["--report-format", "txt", "--allow-external-contracts"]
    audit = run([*audit_command, *source_names])
    print(audit, end="")
    if not allow_externs and "Dafny auditor completed with 0 findings" not in audit.splitlines():
        raise ToolError("Dafny audit reported trust findings; no Elixir output was published.")
    if native_sources or allow_externs:
        print("Native Elixir code and permitted extern contracts are trusted, not verified implementations.")
    plugin = str(PLUGIN) + (",allow-externs" if allow_externs else "")
    with tempfile.TemporaryDirectory(prefix="dafny-elixir-") as temporary:
        stem = Path(temporary) / "generated"
        print(run([
            dafny, "build", "--target", "ex", "--plugin", plugin,
            "--spill-translation",
            "--enforce-determinism", "--analyze-proofs", "--verify-included-files",
            "--optimize-erasable-datatype-wrapper", "false",
            *(["--allow-external-contracts"] if allow_externs else []),
            "--output", str(stem), *source_names, *map(str, native_sources),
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
    parser.add_argument("sources", nargs="+", type=Path)
    parser.add_argument("--output", "-o", required=True, type=Path)
    parser.add_argument("--native", action="append", default=[], type=Path,
                        help="Trusted native .ex input; repeat for multiple files.")
    parser.add_argument("--allow-externs", action="store_true",
                        help="Trust explicit native function contracts, not proof bypasses.")
    args = parser.parse_args()
    compile_sources(
        [source.resolve() for source in args.sources], args.output.resolve(),
        [native.resolve() for native in args.native], args.allow_externs,
    )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ToolError, OSError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
