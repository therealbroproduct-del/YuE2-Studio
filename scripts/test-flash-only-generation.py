"""Assert that ACE Flash Studio rejects every non-Flash music generation source."""
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.request import ProxyHandler, Request, build_opener


executable = Path(sys.argv[1]).resolve(strict=True)
opener = build_opener(ProxyHandler({}))


def unused_port():
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        return listener.getsockname()[1]


def http_request(url, payload=None, method=None, headers=None):
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    request = Request(
        url,
        data=data,
        headers={"Content-Type": "application/json", **(headers or {})},
        method=method,
    )
    try:
        with opener.open(request, timeout=10) as response:
            raw = response.read()
            return response.status, raw, dict(response.headers)
    except HTTPError as error:
        return error.code, error.read(), dict(error.headers)


def rpc(base, method, params, request_id):
    message = {"jsonrpc": "2.0", "method": method, "params": params}
    if request_id is not None:
        message["id"] = request_id
    status, raw, headers = http_request(
        base + "/mcp",
        message,
        headers={"Accept": "application/json, text/event-stream"},
    )
    assert status == 200, (method, status, raw[:500])
    text = raw.decode("utf-8")
    if text.startswith(("event:", "data:")):
        data_lines = [line[6:].strip() for line in text.splitlines() if line.startswith("data:")]
        assert data_lines, text
        text = data_lines[-1]
    result = json.loads(text)
    assert "error" not in result, (method, result)
    return result["result"]


with tempfile.TemporaryDirectory(prefix="ace-flash-only-") as directory:
    root = Path(directory)
    port = unused_port()
    engine_port = unused_port()
    for name in ("home", "userprofile", "appdata", "localappdata"):
        (root / name).mkdir()
    env = dict(
        os.environ,
        YUE_STUDIO_DATA_ROOT=str(root / "data"),
        YUE_STUDIO_PORT=str(port),
        YUE_ENGINE_PORT=str(engine_port),
        YUE_ENGINE_BIN=str(root / "no-yue-engine"),
        TIMONCOOL_SHARED_DIR=str(root / "registry"),
        HOME=str(root / "home"),
        USERPROFILE=str(root / "userprofile"),
        APPDATA=str(root / "appdata"),
        LOCALAPPDATA=str(root / "localappdata"),
        OPENROUTER_API_KEY="fixture-must-never-be-used",
    )
    env.pop("YUE_ENGINE_BASE_URL", None)
    process = subprocess.Popen(
        [str(executable)],
        cwd=root,
        env=env,
        stdout=(root / "service.log").open("wb"),
        stderr=subprocess.STDOUT,
    )
    base = f"http://127.0.0.1:{port}"
    try:
        for _ in range(120):
            if process.poll() is not None:
                raise AssertionError(f"music-server exited early: {process.returncode}")
            status, body, _ = http_request(base + "/health")
            if status == 200:
                health = json.loads(body)
                assert health.get("studio") == "ace-flash-studio", health
                break
            time.sleep(0.25)
        else:
            raise TimeoutError("ACE Flash Studio service did not start")

        # Every legacy or alternate source must be rejected before dispatch.
        forbidden_sources = [
            {"kind": "local"},
            {"kind": "native", "engine": "acestep-cpp", "model": "ace-step"},
            {"kind": "native", "engine": "minimaxmusic-cpp", "model": "minimax-music3"},
            {"kind": "native", "engine": "hotstep", "model": "hotstep-yue2-q4-k-m"},
            {"kind": "audio_cpp", "model": "vevo2"},
            {"kind": "openrouter", "model": "fixture/remote-music"},
            {"kind": "signed", "engine": "legacy-engine", "model": "legacy-model"},
        ]
        for source in forbidden_sources:
            status, body, _ = http_request(
                base + "/v1/music/jobs",
                {
                    "music_source": source,
                    "style": "must not dispatch",
                    "lyrics": "this request must be rejected",
                    "duration_seconds": 5,
                },
                method="POST",
            )
            assert status == 400, (source, status, body[:1000])

        # MCP advertises only the fixed Flash profile and rejects alternate calls too.
        rpc(base, "initialize", {
            "protocolVersion": "2025-03-26",
            "capabilities": {},
            "clientInfo": {"name": "flash-only-ci", "version": "1"},
        }, 1)
        notify_status, _, _ = http_request(
            base + "/mcp",
            {"jsonrpc": "2.0", "method": "notifications/initialized", "params": {}},
            headers={"Accept": "application/json, text/event-stream"},
        )
        assert notify_status == 202, notify_status
        listed = rpc(base, "tools/list", {}, 3)
        tools = {tool["name"]: tool for tool in listed["tools"]}
        assert "song_create" in tools
        assert "music_recipe_list" in tools
        assert "music_recipe_get" in tools
        assert "music_pair_select" not in tools
        assert "models_select" not in tools
        source_schema = tools["song_create"]["inputSchema"]["properties"]["music_source"]
        properties = source_schema["properties"]
        assert properties["kind"]["const"] == "native", source_schema
        assert properties["engine"]["const"] == "hotstep", source_schema
        assert properties["model"]["const"] == "hotstep-flash-bf16", source_schema
        profile_schema = tools["music_recipe_get"]["inputSchema"]["properties"]
        assert profile_schema["engine"]["const"] == "hotstep", profile_schema
        assert profile_schema["model"]["const"] == "hotstep-flash-bf16", profile_schema

        rejected = rpc(base, "tools/call", {
            "name": "song_create",
            "arguments": {
                "music_source": {"kind": "openrouter", "model": "fixture/remote-music"},
                "style": "must not dispatch",
                "lyrics": "this request must be rejected",
            },
        }, 4)
        assert rejected.get("isError") is True, rejected

        print(json.dumps({
            "status": "pass",
            "studio": health["studio"],
            "rejected_sources": len(forbidden_sources),
            "mcp_song_create_is_flash_bf16_only": True,
            "mcp_alternate_source_rejected": True,
            "music_pair_selection_hidden": True,
        }, indent=2))
    finally:
        if process.poll() is None:
            process.terminate()
        process.wait(timeout=15)
