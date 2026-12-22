"""cetmod on uvmod.core: cetmod imports nothing of uvmod but its core, refuses a core whose CORE_API it was not written
for, and its help and settings name only its own engine (moved here from unreal-vibe-modding's core boundary test)."""

from __future__ import annotations

import ast
import importlib
import json
import sys
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import cetmod  # noqa: E402
from cetmod import cli, mcp  # noqa: E402
from uvmod.core import CORE_API  # noqa: E402
from uvmod.core.config import keys_for  # noqa: E402


def package_of(path: Path) -> str:
    """The dotted package a .py file under the repo root lives in ('' for a top-level module)."""
    return ".".join(path.relative_to(ROOT).parts[:-1])


def resolved_imports(path: Path) -> set[str]:
    """The absolute module names every import in `path` resolves to (relative imports walked from its own package)."""
    tree = ast.parse(path.read_text(encoding="utf-8"))
    out: set[str] = set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            out.update(alias.name for alias in node.names)
        elif isinstance(node, ast.ImportFrom):
            if node.level:  # relative: `level` dots go up from this module's package
                parts = package_of(path).split(".")
                base = parts[: len(parts) - (node.level - 1)] if package_of(path) else []
            else:
                base = []
            if node.module:
                base = base + node.module.split(".")
            out.add(".".join(base))
    return out


def py_files(folder: Path) -> list[Path]:
    return sorted(p for p in folder.rglob("*.py") if "__pycache__" not in p.parts)


class Imports(unittest.TestCase):
    def test_cetmod_builds_only_on_core(self):
        files = py_files(ROOT / "cetmod")
        self.assertTrue(files)
        for path in files:
            for name in resolved_imports(path):
                if name.startswith("uvmod"):
                    self.assertTrue(name == "uvmod.core" or name.startswith("uvmod.core."),
                                    f"{path.relative_to(ROOT)} imports {name}")


class CoreApi(unittest.TestCase):
    def test_mismatch_raises_with_both_numbers(self):
        with mock.patch.object(importlib.import_module("uvmod.core"), "CORE_API", 2):
            with self.assertRaises(ImportError) as ctx:
                importlib.reload(cetmod)
        importlib.reload(cetmod)  # leave the real one imported
        message = str(ctx.exception)
        self.assertIn("CORE_API 1", message)  # what cetmod needs
        self.assertIn("found 2", message)  # what the test pretended core to be
        self.assertEqual(CORE_API, 1)


class OwnEngineOnly(unittest.TestCase):
    def test_help_and_settings_name_no_unreal_folder(self):
        # CET's shots come from the game window, so there is no screenshot-folder setting to offer (the shared core
        # used to list one with Unreal's Saved/Screenshots default).
        self.assertNotIn("CETMOD_SHOTS", keys_for(cetmod.APP))
        for word in ("CETMOD_SHOTS", "Saved/", "UE4SS", "Unreal", "UVMOD_"):
            self.assertNotIn(word, cli.HELP)

    def test_tools_and_bridge_name_no_other_tool(self):
        # What an agent reads (the MCP tools) and what the player reads in CET's console (the bridge) say cetmod.
        listed = mcp.Server().handle({"jsonrpc": "2.0", "id": 1, "method": "tools/list"})["result"]["tools"]
        texts = {"MCP tools": json.dumps(listed), "MCP instructions": mcp.INSTRUCTIONS}
        for path in sorted((ROOT / "cetmod" / "bridge" / "VibeBridge").glob("*.lua")):
            texts[path.name] = path.read_text(encoding="utf-8")
        for where, content in texts.items():
            for word in ("UE4SS", "uvmod", "UVMOD_"):
                self.assertFalse(word in content, f"{where}: names {word}")


if __name__ == "__main__":
    unittest.main()
