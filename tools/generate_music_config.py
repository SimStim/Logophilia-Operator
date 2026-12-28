#!/usr/bin/env python3
"""Generate the git-ignored remote OST API config (data/remote_music_config.json).

The shared Android app API key is read from, in order:
  1. OPERATOR_API_KEY environment variable
  2. secrets.properties in this repository (API_KEY=...)
  3. ../hermes/secrets.properties (the shared key lives with the sibling app)

The base URL defaults to https://api.logophilia.eu and can be overridden with
OPERATOR_API_BASE_URL or API_BASE_URL in secrets.properties for local testing
against localhost:55555. Secrets are never printed or committed.
"""
import json
import os
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "data" / "remote_music_config.json"
DEFAULT_BASE_URL = "https://api.logophilia.eu"


def _read_properties(path: pathlib.Path) -> dict[str, str]:
    props: dict[str, str] = {}
    if not path.is_file():
        return props
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        props[key.strip()] = value.strip().strip('"')
    return props


def _api_key(props: dict[str, str]) -> str:
    env_key = os.environ.get("OPERATOR_API_KEY", "").strip()
    if env_key:
        return env_key
    local = _read_properties(ROOT / "secrets.properties")
    if local.get("API_KEY", "").strip():
        return local["API_KEY"].strip()
    sibling = _read_properties(ROOT.parent / "hermes" / "secrets.properties")
    return sibling.get("API_KEY", "").strip()


def _base_url(props: dict[str, str]) -> str:
    env_base = os.environ.get("OPERATOR_API_BASE_URL", "").strip()
    if env_base:
        return env_base
    local = _read_properties(ROOT / "secrets.properties")
    if local.get("API_BASE_URL", "").strip():
        return local["API_BASE_URL"].strip()
    return DEFAULT_BASE_URL


def write_config(root: pathlib.Path = ROOT) -> pathlib.Path:
    global ROOT, OUT
    previous_root = ROOT
    ROOT = root
    try:
        OUT = ROOT / "data" / "remote_music_config.json"
        props = _read_properties(ROOT / "secrets.properties")
        key = _api_key(props)
        base = _base_url(props)
        while base.endswith("/"):
            base = base[:-1]
        if not base:
            base = DEFAULT_BASE_URL
        OUT.parent.mkdir(parents=True, exist_ok=True)
        OUT.write_text(
            json.dumps({"apiKey": key, "baseUrl": base}, indent="\t") + "\n",
            encoding="utf-8",
        )
        return OUT
    finally:
        ROOT = previous_root
        OUT = ROOT / "data" / "remote_music_config.json"


def main() -> None:
    out = write_config(ROOT)
    props = _read_properties(ROOT / "secrets.properties")
    configured = bool(_api_key(props))
    base = _base_url(props)
    while base.endswith("/"):
        base = base[:-1]
    print(
        f"wrote {out.relative_to(ROOT)} "
        f"(api key: {'configured' if configured else 'missing'}, base: {base or DEFAULT_BASE_URL})"
    )


if __name__ == "__main__":
    main()
