#!/usr/bin/env python3
"""Check a built VPS nginx.conf and its on-host legacy site inventory."""

import collections
import pathlib
import re
import sys


MANAGED = {
    "newapi.gkzhb.top": "127.0.0.1:3000",
    "ntfy.gkzhb.top": "127.0.0.1:2586",
    "magpie.gkzhb.top": "127.0.0.1:3425",
}


def server_names(text):
    return [
        name
        for directive in re.findall(r"^\s*server_name\s+([^;]+);", text, re.M)
        for name in directive.split()
    ]


main = pathlib.Path(sys.argv[1]).read_text()
root = pathlib.Path(sys.argv[2]) if len(sys.argv) > 2 else pathlib.Path("/etc/nginx")
assert f"include {root}/legacy.d/*.conf;" in main
assert f"include {root}/conf.d/*.conf;" not in main
managed_include = re.search(r"include (/nix/store/[^/]+-vps-nginx-sites)/\*\.conf;", main)
assert managed_include, "missing Nix-managed vhost include"
managed_dir = pathlib.Path(managed_include[1])
managed_names = []
for path in sorted(managed_dir.glob("*.conf")):
    text = path.read_text()
    (name,) = server_names(text)
    managed_names.append(name)
    assert f"proxy_pass http://{MANAGED[name]}" in text, path
    assert "/etc/nginx/" not in text, path
    if name == "magpie.gkzhb.top":
        paths = {f"/v1/{api}" for api in (
            "models", "chat/completions", "responses", "messages", "embeddings"
        )}
        routes = re.findall(r"location = (\S+) \{ proxy_pass http://127\.0\.0\.1:3425([^;]+); \}", text)
        assert set(routes) == {(route, route) for route in paths}, path
        assert len(routes) == len(paths) and text.count("proxy_pass ") == len(paths), path
        assert "location / { return 404; }" in text, path
assert collections.Counter(managed_names) == collections.Counter(MANAGED.keys())

legacy = {
    path.name: path.read_text() for path in (root / "legacy.d").glob("*.conf")
}
original = {
    path.name: path.read_text() for path in (root / "conf.d").glob("*.conf")
}
legacy_names = server_names("\n".join(legacy.values()))
assert not (MANAGED.keys() & set(legacy_names))
assert collections.Counter(legacy_names) == collections.Counter(
    host for host in server_names("\n".join(original.values())) if host not in MANAGED
)
for name, text in original.items():
    if not MANAGED.keys() & set(server_names(text)):
        assert legacy[name] == text, name
print(f"{len(managed_names)} Nix-managed vhosts and {len(legacy_names)} legacy server names")
