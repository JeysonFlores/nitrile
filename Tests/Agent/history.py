#!/usr/bin/env python3
"""Metadata and two history pages only. No prompts or project execution."""
import json
from pathlib import Path
import sys

root = Path(__file__).resolve().parent
assert Path.cwd() != root
assert sys.argv[1:] == ["app-server"]
for line in sys.stdin:
    request = json.loads(line)
    method = request["method"]
    params = request["params"]
    if method == "initialize":
        result = {}
    elif method == "initialized":
        continue
    elif method == "thread/read":
        assert not params["includeTurns"]
        session = params["threadId"]
        result = {"thread": {"id": session, "cwd": str(root), "updatedAt": 100}}
    else:
        assert method == "thread/turns/list" and params["threadId"] == session
        assert params["itemsView"] == "full" and params["sortDirection"] == "desc"
        if "cursor" not in params:
            result = {"data": [{"id": "second", "items": [
                {"type": "userMessage", "id": "q", "content": [{"text": "Another"}]},
                {"type": "agentMessage", "id": "a", "text": "Reply"}]}], "nextCursor": "next"}
        else:
            assert params["cursor"] == "next"
            if session == "interrupted":
                sys.exit(1)
            result = {"data": [{"id": "first", "items": [
                {"type": "userMessage", "id": "q", "content": [{"text": "Test\n\nAttached editor source:\nprivate"}]},
                {"type": "agentMessage", "id": "a", "text": "Checking…"},
                {"type": "commandExecution", "id": "tool", "command": "ignored"},
                {"type": "agentMessage", "id": "b", "text": "Done"}]}], "nextCursor": None}
    print(json.dumps({"id": request["id"], "result": result}), flush=True)
