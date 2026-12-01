#!/usr/bin/env bash
set -euo pipefail

project_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
python_bin="${project_root}/.venv/bin/python"

if [[ ! -x "${python_bin}" ]]; then
    echo "Project Python environment not found: ${python_bin}" >&2
    echo "Create it and install the project requirements first." >&2
    exit 1
fi

exec "${python_bin}" -B -c '
import sys
import tempfile
from pathlib import Path

project_root = Path(sys.argv[1])
bot_dir = project_root / "src" / "companion_bot" / "bot_functionality"
sys.path.insert(0, str(bot_dir))

from llm_client import llm_client

with tempfile.TemporaryDirectory(prefix="llm-client-test-") as temp_path:
    test_dir = Path(temp_path)
    (test_dir / "bot_personality.txt").write_text(
        (bot_dir / "bot_personality.txt").read_text(encoding="utf-8"),
        encoding="utf-8",
    )
    (test_dir / "important_memories.txt").write_text("", encoding="utf-8")
    history_path = test_dir / "conversation_history.txt"
    history_path.write_text("", encoding="utf-8")

    client = llm_client()
    client.module_dir = test_dir
    print(f"Using local model: {client.model}")
    print("History and memories are temporary and will be discarded on exit.")

    while True:
        try:
            user_text = input("\nPrompt (or q to quit): ").strip()
        except EOFError:
            break

        if user_text.lower() in {"q", "quit", "exit"}:
            break
        if not user_text:
            continue

        detected_emotion = input("Detected emotion [neutral]: ").strip() or "neutral"
        response, emotion, gesture = client.generate_response(
            user_text,
            detected_emotion,
            str(history_path),
        )
        print(f"Response: {response}")
        print(f"Emotion: {emotion}")
        print(f"Gesture: {gesture}")
 ' "${project_root}"
