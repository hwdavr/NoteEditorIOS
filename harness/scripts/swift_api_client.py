"""Read the app's URLSession calls and Codable DTOs for the common check-api-contract.py.

Requests are built with makeRequest(path:method:query:) and sent with performJSON(_:body:). Paths may
be assembled from variables that a switch or ternary sets, so each call is expanded to every combination.
Model shape: harness/scripts/lib/openapi_contract.py in the common harness, which also puts source_text on
sys.path. What cannot be read is listed under "unresolved", never skipped.
"""

import json
import re
from pathlib import Path

from source_text import closing, line_of, split_top, strip_comments

_FUNC = re.compile(r"\bfunc\s+(\w+)\s*(?:<[^>]*>)?\s*\(")
_DTO = re.compile(r"\b(?:struct|class)\s+(\w+(?:DTO|Dto))\b[^{]*\{")
_PROPERTY = re.compile(r"(?m)^[ \t]*((?:(?:private|fileprivate|internal|public|static|lazy)(?:\(set\))?[ \t]+)*)(let|var)[ \t]+(\w+)[ \t]*:[ \t]*([^={\n]+?)[ \t]*(=[^\n]*|\{[^\n]*)?$")
_LITERAL = re.compile(r'"((?:\\\((?:[^()]|\([^()]*\))*\)|[^"\\])*)"')
_SCALARS = {"String": "string", "Bool": "boolean", "Int": "integer", "Int64": "integer", "Int32": "integer", "Double": "number", "Float": "number"}
_UNREADABLE = re.compile(r"\bURLRequest\(\s*url\b|\bURLSession\.shared\b|\.(?:data|upload|download)\(\s*from:")


def _type(text):
    """(model type or None when unknown, optional)."""
    text = text.strip()
    optional = text.endswith("?")
    text = text.rstrip("?").strip()
    if text in _SCALARS:
        return {"type": _SCALARS[text], **({"bits": 32} if text == "Int32" else {})}, optional
    array = re.fullmatch(r"\[([^:\]]+)\]", text)
    if array:
        items, _ = _type(array.group(1))
        return (items and {"type": "array", "items": items}), optional
    if re.fullmatch(r"\w+(?:DTO|Dto)", text):
        return {"type": "dto", "name": text}, optional
    return None, optional


def _outer(text):
    """The text with everything inside braces blanked, so only this level's declarations remain."""
    out, i = [], 0
    while i < len(text):
        if text[i] == "{":
            end = closing(text, i)
            out.append("{" + re.sub(r"[^\n]", " ", text[i + 1:end]) + "}")
            i = end + 1
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


def _arguments(text, start):
    """Labelled arguments of the call whose '(' is at start."""
    result = {}
    for part in split_top(text[start + 1:closing(text, start)]):
        label = re.match(r"(\w+)\s*:\s*(.+)", part, re.S)
        result[label.group(1) if label else "_"] = (label.group(2) if label else part).strip()
    return result


def api_client_model(app_root):
    model = {"operations": [], "dtos": {}, "unresolved": []}
    config = json.loads((Path(__file__).resolve().parents[1] / "app.json").read_text(encoding="utf-8"))
    target = app_root / config["app_target"]
    for path in sorted(target.rglob("*.swift")):
        # Review captures and the UI-test composition are not the shipped client.
        if path.relative_to(target).parts[0] in ("ReviewPreviews", "Support"):
            continue
        name, text = path.relative_to(app_root).as_posix(), strip_comments(path.read_text(encoding="utf-8"))
        for match in _DTO.finditer(text):
            _read_dto(model, name, text, match)
        functions = []
        for match in _FUNC.finditer(text):
            parameters_end = closing(text, match.end() - 1)
            brace = re.compile(r"[^{}\n]*(?:\n[^{}\n]*)?\{").match(text, parameters_end + 1)
            if brace:
                start, end = brace.end() - 1, closing(text, brace.end() - 1)
                functions.append({"name": match.group(1), "parameters": text[match.end():parameters_end],
                                  "start": start, "end": end, "body": text[start + 1:end]})
        for function in functions:
            for call in re.finditer(r"\bmakeRequest\(", function["body"]):
                _read_call(model, name, text, functions, function, call)
        builders = [f for f in functions if f["name"] == "makeRequest"]
        for match in _UNREADABLE.finditer(text):
            if not any(f["start"] < match.start() < f["end"] for f in builders):
                model["unresolved"].append(f"{name}:{line_of(text, match.start())}: a request outside makeRequest")
    return model


def _read_dto(model, path, text, match):
    name, where = match.group(1), f"{path}:{line_of(text, match.start())}"
    body = text[match.end():closing(text, match.end() - 1)]
    if name in model["dtos"]:
        model["unresolved"].append(f"{where}: {name} is declared more than once")
        return
    keys = None
    coding = re.search(r"\benum\s+CodingKeys\b[^{]*\{([^}]*)\}", body)
    if coding:
        keys = {}
        for item in split_top(re.sub(r"\bcase\b", ",", coding.group(1))):
            key = re.match(r'(\w+)(?:\s*=\s*"([^"]+)")?', item)
            keys[key.group(1)] = key.group(2) or key.group(1)
    if re.search(r"\binit\(\s*from\b", body):
        model["unresolved"].append(f"{where}: {name} has a custom init(from:), which this check cannot read")
    custom = re.search(r"\bfunc\s+encode\(\s*to\b", body)
    encoded = {key: call for call, key in re.findall(r"\.(encode|encodeIfPresent)\([^)]*forKey:\s*\.(\w+)\)", body)}
    fields = {}
    for modifiers, binding, prop, declared, rest in _PROPERTY.findall(_outer(body)):
        if "static" in modifiers or rest.startswith("{") or (binding == "let" and rest.startswith("=")):
            continue
        kind, optional = _type(declared)
        if not kind:
            model["unresolved"].append(f"{where}: {name}.{prop} has a type this check cannot read: {declared}")
        elif (keys is None or prop in keys) and (not custom or prop in encoded):
            # Synthesized encoding leaves nil out; an explicit encode() writes null.
            writes_null = custom and encoded[prop] == "encode"
            fields[keys[prop] if keys else prop] = {
                "type": kind, "absent_ok": optional, "null_ok": optional,
                "sends": ["value"] + ([] if not optional else ["null"] if writes_null else ["omit"])}
    model["dtos"][name] = {"where": where, "fields": fields}


def _environments(body, needed):
    """Variable values at a call: plain assignments, times one set per switch case that assigns a needed variable."""
    flat = _outer(body)
    base = {m.group(1): m.group(2).strip() for m in re.finditer(r"(?m)^[ \t]*(?:let|var)[ \t]+(\w+)(?:[ \t]*:[^=\n]+)?[ \t]*=[ \t]*([^\n]+)$", flat)}
    result = [base]
    for match in re.finditer(r"\bswitch\b[^{\n]*\{", body):
        block = body[match.end():closing(body, match.end() - 1)]
        cases = []
        for case in re.split(r"(?m)^[ \t]*(?:case\b[^\n]*:|default:)[ \t]*$", block)[1:]:
            cases.append({m.group(1): m.group(2).strip() for m in re.finditer(r"(?m)^[ \t]*(\w+)[ \t]*=[ \t]*([^\n]+)$", case)})
        if any(set(case) & needed for case in cases):
            result = [{**env, **case} for env in result for case in cases]
    return result


def _strings(expression, env, depth=0):
    """Every string an expression can be; an unknown interpolated value becomes a {parameter}. None: unreadable."""
    expression = (expression or "").strip()
    if depth > 5:
        return None
    ternary = re.fullmatch(r"[\w.!]+\s*\?\s*(\"[^\"]*\")\s*:\s*(\"[^\"]*\")", expression)
    if ternary:
        return [value for option in ternary.groups() for value in _strings(option, env, depth + 1) or []]
    literal = _LITERAL.fullmatch(expression)
    if literal:
        values = [""]
        for part in re.split(r"(\\\((?:[^()]|\([^()]*\))*\))", literal.group(1)):
            if part.startswith("\\("):
                inner = part[2:-1].strip()
                options = _strings(env[inner], env, depth + 1) if inner in env else ["{" + re.sub(r"\W", "", inner) + "}"]
            else:
                options = [part]
            if options is None:
                return None
            values = [value + option for value in values for option in options]
        return values
    return _strings(env[expression], env, depth + 1) if expression in env else None


def _queries(function, functions, expression):
    """Query names per way the call is made: a parameter is followed to this file's callers. None: unreadable."""
    if expression in (None, "nil"):
        return [{}]
    if expression.startswith("["):
        names = re.findall(r'URLQueryItem\(\s*name:\s*"([^"]+)"', expression)
        return [dict.fromkeys(names)] if len(names) == expression.count("URLQueryItem(") else None
    if not re.search(rf"\b{re.escape(expression)}\s*:", function["parameters"]):
        return None
    found = []
    for caller in functions:
        for call in re.finditer(rf"(?<!func )\b{function['name']}\(", caller["body"]):
            options = _queries(caller, functions, _arguments(caller["body"], call.end() - 1).get(expression))
            if options is None:
                return None
            found += options
    return found or None


def _read_call(model, path, text, functions, function, call):
    body = function["body"]
    where = f"{path}:{line_of(text, function['start'] + 1 + call.start())}"
    arguments = _arguments(body, call.end() - 1)
    sent = re.search(r"\bperformJSON\(", body)
    payload = _arguments(body, sent.end() - 1).get("body") if sent else None
    expressions = [arguments.get("path", ""), arguments.get("method", ""), payload or ""]
    needed = {word for expression in expressions for word in re.findall(r"\b[a-z]\w*\b", expression)}
    decoded = re.findall(r"\.decode\(\s*(\[?\w+\]?)\.self", body)
    response = _type(decoded[0])[0] if len(decoded) == 1 else None
    queries = _queries(function, functions, arguments.get("query"))
    if len(decoded) > 1 or (decoded and not response) or queries is None:
        model["unresolved"].append(f"{where}: {function['name']}: cannot read the {'query' if queries is None else 'decoded type'}")
    for env in _environments(body, needed):
        paths, methods = _strings(arguments.get("path"), env), _strings(arguments.get("method"), env)
        request = None
        if payload:
            value = env.get(payload, payload)
            built = re.match(r"(\w+(?:DTO|Dto))\(", value)
            declared = re.search(rf"\b{re.escape(payload)}\s*:\s*(\w+(?:DTO|Dto))\b", function["parameters"])
            name = built or declared
            request = {"type": "dto", "name": name.group(1)} if name else None
        if not paths or not methods or (payload and not request):
            missing = "path" if not paths else "method" if not methods else "body"
            model["unresolved"].append(f"{where}: {function['name']}: cannot read the {missing}")
            continue
        for route in paths:
            for method in methods:
                for query in queries or [{}]:
                    model["operations"].append({"method": method, "path": route, "query": query, "request": request,
                                                "response": response, "where": where})
