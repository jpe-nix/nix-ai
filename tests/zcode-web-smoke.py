"""Exercise the installed native HTTP entry point with an isolated home."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

package = Path(sys.argv[1])
artifacts = Path(sys.argv[2])
artifacts.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory() as home:
    # A headless build sandbox has no OS credential store; ZCode 4 then needs this secret.
    env = {
        **os.environ,
        "HOME": home,
        "ZCODE_ENV": "production",
        "ZCODE_CREDENTIAL_SECRET": "offline-package-smoke-credential-secret",
    }
    env.pop("ZCODE_SERVER_AUTH_TOKEN", None)
    env.pop("ZCODE_DEFAULT_MODEL", None)
    env.pop("ZAI_MODEL", None)
    refused_tokens = {}
    for name, token in {
        "unset": None,
        "empty": "",
        "ascii_whitespace": " \t\r\n\v\f",
        "unicode_whitespace": "\u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000\ufeff",
    }.items():
        denied_env = {**env}
        if token is not None:
            denied_env["ZCODE_SERVER_AUTH_TOKEN"] = token
        denied = subprocess.run(
            [package / "bin/zcode-web"], env=denied_env, capture_output=True, timeout=10
        )
        assert denied.returncode == 64 and b"ZCODE_SERVER_AUTH_TOKEN" in denied.stderr, name
        refused_tokens[name] = denied.returncode
    subprocess.run([package / "bin/zcode", "--version"], env=env, check=True)
    configured_models = {}
    for name, (model_env, expected_model) in {
        "default": ({}, sys.argv[3]),
        "flash_override": ({"ZCODE_DEFAULT_MODEL": "glm-5.3-flash"}, "glm-5.3-flash"),
        "runtime_only": ({"ZAI_MODEL": "glm-5.3-flash"}, "glm-5.3-flash"),
        "runtime_wins": (
            {"ZAI_MODEL": "glm-5.3-flash", "ZCODE_DEFAULT_MODEL": sys.argv[3]},
            "glm-5.3-flash",
        ),
        "runtime_padded": ({"ZAI_MODEL": "  glm-5.3-flash  "}, "glm-5.3-flash"),
    }.items():
        configure_env = {**env, "ZAI_API_KEY": "offline-package-smoke-key", **model_env}
        configured = subprocess.run(
            [package / "bin/zcode-configure-key"],
            env=configure_env,
            check=True,
            capture_output=True,
            text=True,
            timeout=30,
        )
        configs = list(Path(home).rglob("provider_config.json"))
        assert len(configs) == 1, "Native key initializer wrote no unique configuration"
        personal_config = json.loads(configs[0].read_text())["config"]
        selection = personal_config["defaultModelSelection"]
        assert selection["modelId"] == expected_model, name
        assert selection["options"]["reasoningLevel"], name
        assert configured.stdout == expected_model + "\n", name
        assert "offline-package-smoke-key" not in configured.stderr, name
        assert "offline-package-smoke-credential-secret" not in configured.stderr, name
        configured_models[name] = configured.stdout.strip()
        # A default the bundled catalog lacks must be registered as a personal
        # model id on the coding plan provider, not rejected.
        builtin_path = package / "lib/zcode/apps/zcode-cli/packages/cli/dist/provider/zcode-builtin.json"
        builtin_rules = json.loads(builtin_path.read_text())["config"]["providerConfigRules"]["providerRules"]
        builtin_rule = next(r for r in builtin_rules if r["providerId"] == selection["providerId"])
        if expected_model not in builtin_rule["config"].get("builtinModelIds", []):
            personal_rule = next(
                r
                for r in personal_config["providerConfigRules"]["providerRules"]
                if r["providerId"] == selection["providerId"]
            )
            assert expected_model in personal_rule["config"]["personalModelIds"], personal_rule
    refused_models = {}
    previous_config = configs[0].read_bytes()
    for name, model in {
        "empty": "",
        "ascii_whitespace": " \t\v\f",
        "unicode_whitespace": "\u00a0\u2000\ufeff",
        "newline": "malformed-runtime-model\nsecond-line",
        "carriage_return": "malformed-runtime-model\rsecond-line",
        "line_separator": "malformed-runtime-model\u2028second-line",
        "paragraph_separator": "malformed-runtime-model\u2029second-line",
        "trailing_newline": "malformed-runtime-model\n",
        "leading_line_separator": "\u2028malformed-runtime-model",
    }.items():
        denied = subprocess.run(
            [package / "bin/zcode-configure-key"],
            env={
                **env,
                "ZAI_API_KEY": "offline-package-smoke-key",
                "ZAI_MODEL": model,
                "ZCODE_DEFAULT_MODEL": sys.argv[3],
            },
            capture_output=True,
            text=True,
            timeout=30,
        )
        assert denied.returncode != 0 and denied.stdout == "", name
        assert "ZAI_MODEL must be a nonempty single-line model ID" in denied.stderr, name
        assert "malformed-runtime-model" not in denied.stderr, name
        assert "offline-package-smoke-key" not in denied.stderr, name
        assert "offline-package-smoke-credential-secret" not in denied.stderr, name
        assert configs[0].read_bytes() == previous_config, name
        refused_models[name] = denied.returncode
    env.update(ZCODE_SERVER_AUTH_TOKEN="offline-smoke-token", PORT="3039")
    with (artifacts / "server.log").open("w") as log:
        server = subprocess.Popen([package / "bin/zcode-web"], env=env, stdout=log, stderr=log)
        try:
            base = "http://127.0.0.1:3039"
            for attempt in range(100):
                assert server.poll() is None, "Server exited before listening"
                try:
                    urllib.request.urlopen(base + "/api/server-info", timeout=1)
                except urllib.error.HTTPError as error:
                    assert error.code == 401
                    break
                except (urllib.error.URLError, TimeoutError):
                    time.sleep(0.1)
            else:
                raise AssertionError("Server did not listen")
            with urllib.request.urlopen(base + "/api/server-info?token=offline-smoke-token") as response:
                assert response.status == 200
                assert "HttpOnly" in response.headers["Set-Cookie"]
                info = json.load(response)
            with urllib.request.urlopen(base + "/") as response:
                html = response.read().decode()
                assert response.status == 200 and '<div id="root">' in html
                assert "/assets/" in html
            (artifacts / "result.json").write_text(json.dumps({
                "missing_token_refused": True,
                "refused_tokens": refused_tokens,
                "unauthorized_status": 401,
                "authorized_status": 200,
                "native_ui": True,
                "native_key_initialized": True,
                "confirmed_models": configured_models,
                "refused_models": refused_models,
                "model_selection": selection,
                "server_info": info,
            }, indent=2) + "\n")
        finally:
            server.terminate()
            try:
                server.wait(timeout=10)
            except subprocess.TimeoutExpired:
                server.kill()
                server.wait()
