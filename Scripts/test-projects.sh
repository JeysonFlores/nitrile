#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
/usr/bin/python3 Scripts/generate-snippets.py StaticData/snippets.json "$work/GeneratedSnippets.swift"
swiftc "$work/GeneratedSnippets.swift" Nitrile/Domain/Formulas.swift Nitrile/Domain/ProjectConfig.swift Nitrile/Infrastructure/Projects/*.swift \
    Nitrile/Domain/Agent/AgentTypes.swift Nitrile/Infrastructure/Agent/{ConversationStore,TranscriptDatabase}.swift \
    Tests/Projects/main.swift -o "$work/test"
"$work/test" "$@"
