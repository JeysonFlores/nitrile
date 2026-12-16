"""Compile the ordered snippet catalog into Swift literals."""
import hashlib
import json
from pathlib import Path
import sys


def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"Duplicate key {key}")
        result[key] = value
    return result


def literal(value):
    if isinstance(value, dict):
        return "[" + ", ".join(literal(k) + ": " + literal(v) for k, v in value.items()) + "]"
    if isinstance(value, list):
        return "[" + ", ".join(map(literal, value)) + "]"
    if not isinstance(value, str) or any(ord(c) < 32 and c not in "\n\t\r" for c in value):
        raise ValueError(f"Invalid string {value!r}. Check LaTeX backslash escaping.")
    return json.dumps(value, ensure_ascii=False)


def names(entry):
    if not entry["name"].get("en"):
        raise ValueError("Missing English name")
    return literal(entry["name"])


def dependency(dep):
    options = dep.get("options", [])
    if not isinstance(options, list):
        raise ValueError("Expected a list of package options")
    return f'Package(name: {literal(dep["name"])}, options: {literal(options)})'


catalog = json.loads(Path(sys.argv[1]).read_text(), object_pairs_hook=unique)
symbols = set()
lines = ["enum Builtins {", "    static let groups: [FormulaGroup] = ["]
for key, group in catalog.items():
    lines.append(f'        FormulaGroup(id: {literal(key)}, names: {names(group)}, items: [')
    for symbol, item in group["items"].items():
        if not symbol or symbol in symbols:
            raise ValueError(f"Expected globally unique formula symbol {symbol!r}")
        symbols.add(symbol)
        digest = hashlib.sha256(symbol.encode()).hexdigest()
        packages = ", ".join(map(dependency, item.get("deps", [])))
        lines.append(f'            Formula(id: "{digest}", symbol: {literal(symbol)}, '
                     f'names: {names(item)}, preview: {literal(item.get("preview", item["latex"]))}, '
                     f'code: {literal(item["latex"])}, dependencies: [{packages}]),')
    lines.append("        ]),")
lines.extend(["    ]", "}", ""])
Path(sys.argv[2]).write_text("\n".join(lines))
