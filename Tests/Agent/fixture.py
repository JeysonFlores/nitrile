#!/usr/bin/env python3
"""Isolated CLI fixture. No network, models or credentials needed."""
import json
import os
import sys
from pathlib import Path


def send(**packet):
    print(json.dumps(packet), flush=True)


def read():
    line = sys.stdin.readline()
    if not line:
        sys.exit(0)
    return json.loads(line)


assert os.path.isfile("Nitrile")
skill = Path(__file__).resolve().parents[2] / "StaticData/skills/nitrile-chat/SKILL.md"
instructions = skill.read_text(encoding="utf-8").split("\n---\n", 1)[1].strip()
args = sys.argv[1:]
provider = "codex" if "app-server" in args else "gemini" if "--acp" in args else "claude"
session = "test-" + provider
if provider == "claude":
    assert args.count("--append-system-prompt") == 1
    assert args[args.index("--append-system-prompt") + 1] == instructions
    resumed = "--resume" in args
    if resumed:
        assert args[args.index("--resume") + 1] == session
else:
    assert read()["method"] == "initialize"
    send(id=1, result={"agentCapabilities": {"loadSession": True}})
    if provider == "codex":
        assert read()["method"] == "initialized"
    start = read()
    if provider == "codex":
        if start["method"] == "thread/resume":
            assert start["params"]["excludeTurns"] is True
        assert start["params"]["developerInstructions"] == instructions
    assert os.path.samefile(start["params"]["cwd"], ".")
    resumed = start["method"] in ("thread/resume", "session/load")
    if resumed:
        assert session in start["params"].values()
    send(id=2, result={"thread": {"id": session}} if provider == "codex" else {"sessionId": session})

first = True
while True:
    turn = read()
    if provider == "codex" and turn["params"]["input"][0]["text"] == "burst":
        for _ in range(1000):
            send(method="item/agentMessage/delta", params={"itemId": "progress", "delta": "x"})
        send(method="item/agentMessage/delta", params={"itemId": "final", "delta": "done"})
        send(method="turn/completed", params={"turn": {"status": "completed"}})
        continue
    if "pause" in json.dumps(turn):
        read()
        continue
    assert ("resume me" in json.dumps(turn)) == resumed
    text = "resume me" if resumed else ("first" if first else "second") + "\n\nAttached editor source:\nunsaved"
    if provider == "gemini":
        blocks = turn["params"]["prompt"]
        assert blocks[-1]["text"] == text
        assert len(blocks) == (2 if first else 1)
        if first:
            assert blocks[0]["text"].startswith(instructions)
    elif provider == "codex":
        assert [item["text"] for item in turn["params"]["input"]] == [text]
    else:
        assert turn["message"]["content"] == text
    first = False
    if provider == "codex":
        assert turn["method"] == "turn/start"
        send(method="item/started", params={"item": {"type": "agentMessage", "id": "progress"}})
        for text in ["I’ll ", "check."]:
            send(method="item/agentMessage/delta", params={"itemId": "progress", "delta": text})
        send(id=45, method="item/commandExecution/requestApproval", params={"command": "test"})
        assert read()["result"]["decision"] == "decline"
        if resumed:
            send(method="item/started", params={"item": {"type": "agentMessage", "id": "final"}})
        # Split a UTF-8 character across reads and send multiple frames at once.
        frame = json.dumps({"method": "item/agentMessage/delta", "params": {"itemId": "final", "delta": "Hello 🌎"}},
                           ensure_ascii=False).encode()
        split = frame.index("🌎".encode()) + 1
        os.write(1, frame[:split])
        import time
        time.sleep(0.02)
        os.write(1, frame[split:] + b'\n{"method":"ignored"}\n')
        send(method="turn/completed", params={"turn": {"status": "completed"}})
    elif provider == "claude":
        assert turn["type"] == "user"
        send(type="system", subtype="init", session_id=session)
        send(type="stream_event", event={"type": "message_start"})
        for text in ["I’ll ", "check."]:
            send(type="stream_event", event={"delta": {"text": text}})
        send(type="control_request", request_id="45", request={"subtype": "can_use_tool", "tool_name": "Edit"})
        assert read()["response"]["response"]["behavior"] == "deny"
        send(type="stream_event", event={"type": "message_start"})
        send(type="stream_event", event={"type": "content_block_start", "content_block": {"type": "text"}})
        send(type="stream_event", event={"delta": {"text": "Hello 🌎"}})
        send(type="assistant", message={"content": [{"text": "Hello 🌎"}]})
        send(type="result", result="Hello 🌎")
    else:
        assert turn["method"] == "session/prompt"
        for text in ["I’ll ", "check."]:
            send(method="session/update", params={"update": {"sessionUpdate": "agent_message_chunk",
                                                             "content": {"type": "text", "text": text}}})
        send(method="session/update", params={"update": {"sessionUpdate": "agent_thought_chunk"}})
        send(id=45, method="session/request_permission", params={"options": []})
        assert read()["result"]["outcome"]["outcome"] == "cancelled"
        send(method="session/update", params={"update": {"sessionUpdate": "agent_message_chunk",
                                                         "content": {"type": "text", "text": "Hello 🌎"}}})
        send(id=turn["id"], result={"stopReason": "end_turn"})
