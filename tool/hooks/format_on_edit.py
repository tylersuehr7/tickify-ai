#!/usr/bin/env python3
"""Formats the Dart file an agent has just edited.

`.claude/settings.json` runs it after every Edit and Write, with the tool call as JSON on standard input. It formats
what `tool/check` checks the format of, and nothing else. It never fails the call: `tool/check` is what reports a
file left unformatted.
"""
import json
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
# The same places as the `format` step of tool/check.
FORMATTED = ('tickify_core/', 'tickify_cli/', 'tickify_app/lib/', 'tickify_app/test/', 'tickify_app/tool/',
             'tool/gen_vault.dart')


def main():
    try:
        call = json.load(sys.stdin)
    except (json.JSONDecodeError, OSError):
        return 0

    path = (call.get('tool_input') or {}).get('file_path', '')
    if not path.endswith('.dart') or not os.path.exists(path):
        return 0

    root, path = os.path.realpath(ROOT), os.path.realpath(path)
    if os.path.commonpath([root, path]) != root:
        return 0

    inside = os.path.relpath(path, root).replace(os.sep, '/')
    if not inside.startswith(FORMATTED):
        return 0

    dart = shutil.which('dart')
    if dart:
        subprocess.run([dart, 'format', path], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return 0


if __name__ == '__main__':
    sys.exit(main())
