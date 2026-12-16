#!/usr/bin/env python3
"""Isolated CLI fixture. No network, models or credentials needed."""
import json
import os
import sys


def send(**packet):
    print(json.dumps(packet), flush=True)


def read():
    line = sys.stdin.readline()
    if not line:
        sys.exit(0)
    return json.loads(line)


assert os.path.isfile("Nitrile")
args = sys.argv[1:]
provider = "codex" if "app-server" in args else "gemini" if "--acp" in args else "claude"
session = "test-" + provider
if provider == "claude":
    resumed = "--resume" in args
    if resumed:
        assert args[args.index("--resume") + 1] == session
else:
    assert read()["method"] == "initialize"
    send(id=1, result={"agentCapabilities": {"loadSession": True}})
    if provider == "codex":
        assert read()["method"] == "initialized"
    start = read()
    assert os.path.samefile(start["params"]["cwd"], ".")
    resumed = start["method"] in ("thread/resume", "session/load")
    if resumed:
        assert session in start["params"].values()
    send(id=2, result={"thread": {"id": session}} if provider == "codex" else {"sessionId": session})

while True:
    turn = read()
    assert ("resume me" in json.dumps(turn)) == resumed
    if "pause" in json.dumps(turn):
        read()
        continue
    if provider == "codex":
        assert turn["method"] == "turn/start"
        send(id=45, method="item/commandExecution/requestApproval", params={"command": "test"})
        assert read()["result"]["decision"] == "decline"
        for part in ["Hello", " 🌎"]:
            send(method="item/agentMessage/delta", params={"delta": part})
        send(method="turn/completed", params={"turn": {"status": "completed"}})
    elif provider == "claude":
        assert turn["type"] == "user"
        send(type="system", subtype="init", session_id=session)
        send(type="control_request", request_id="45", request={"subtype": "can_use_tool", "tool_name": "Edit"})
        assert read()["response"]["response"]["behavior"] == "deny"
        send(type="stream_event", event={"delta": {"text": "Hello 🌎"}})
        send(type="assistant", message={"content": [{"text": "Hello 🌎"}]})
        send(type="result", result="Hello 🌎")
    else:
        assert turn["method"] == "session/prompt"
        send(id=45, method="session/request_permission", params={"options": []})
        assert read()["result"]["outcome"]["outcome"] == "cancelled"
        send(method="session/update", params={"update": {"sessionUpdate": "agent_message_chunk",
                                                         "content": {"type": "text", "text": "Hello 🌎"}}})
        send(id=turn["id"], result={"stopReason": "end_turn"})
