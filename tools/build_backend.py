#!/usr/bin/env python3
"""Build the plugin against an explicitly installed, pinned Dafny distribution."""

from __future__ import annotations

import sys

from common import PLUGIN, ROOT, ToolError, dafny_tool, dotnet_tool, run


def main() -> int:
    home, _ = dafny_tool()
    dotnet = dotnet_tool()
    print(run([
        dotnet, "build", str(ROOT / "src/DafnyElixir/DafnyElixir.csproj"),
        "--configuration", "Release", "--nologo", "--verbosity", "minimal",
        "--warnaserror", f"-p:DafnyHome={home}",
    ]), end="")
    if not PLUGIN.is_file():
        raise ToolError(f"Build succeeded but did not produce {PLUGIN}.")
    print(f"Backend: {PLUGIN}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except ToolError as error:
        print(error, file=sys.stderr)
        sys.exit(1)
