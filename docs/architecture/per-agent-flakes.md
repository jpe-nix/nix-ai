# Per-Agent Module / Flake Pattern

## Why this exists

nix-ai grew organically: Claude, Antigravity, Codex, fabric, and (formerly)
Aider all live as sibling modules under `modules/`. Each has its own
shape, its own opinions about install source, its own depth of
configuration. Adding a new agent means re-deciding all of that.

The addition of qwen-code (2026-05-04)
established a uniform layout that future agents — and existing ones,
when they're touched — should follow. The end-state goal is a clean
extraction: each agent module becomes its own small flake exposing a
home-manager module, so users can opt in/out per agent without pulling
the entire nix-ai surface area.

## Module layout

```text
modules/<agent>/
├── default.nix     ← module entry: imports + cfg.enable wiring
├── options.nix     ← user-facing options (model, routing, edit format, etc.)
├── package.nix     ← Nix derivation for the agent (nixpkgs path)
├── packages.nix    ← install-source wiring (home.packages = [pkgs.<agent>])
├── settings.nix    ← config-file generation (consumes vars/ai-stack.nix)
├── scripts/        ← (optional) READ-ONLY helpers (status checks etc.) —
│                     never install scripts; deps come from package.nix
└── README.md       ← what the agent does, install matrix, opt-in knobs
```

Reference implementation:

- `modules/qwen-code/` — brew-only install on darwin. The formula is
  declared by nix-darwin's `homebrew.brews`, sourced from this
  flake's capability-driven `lib.homebrewFor` output. A
  `buildNpmPackage` derivation
  was attempted; qwen-code's workspace + cross-platform
  `optionalDependencies` need deeper packaging work and that path is
  deferred.

`modules/antigravity-cli-config.nix` parameterizes `nix-agy`; the remaining
modules (`modules/claude/`, `modules/codex/`, `modules/fabric/`) predate this
pattern. They work fine and are not
being refactored in the same PR — that's a follow-up sweep tracked
separately.

## Install-order rule

Package placement follows this install-order rule:

1. **nixpkgs** if available (deterministic, GC-safe, cached binary)
2. **Local Nix derivation** (`modules/<agent>/package.nix`) when
   nixpkgs lacks the package — `buildPythonApplication`,
   `buildNpmPackage`, `buildGoModule`, etc. Override missing
   transitive deps inline as `let`-bound mini-derivations.
3. **Homebrew** if available, declared via nix-darwin's
   `homebrew.brews` (only when (1) and (2) are infeasible — e.g.
   GUI app, vendor-only distribution, or upstream packaging
   complexity beyond reasonable scope).

**Install scripts in home-manager activation are not on this list.**
The correct answer is always one of the
three above, even when packaging requires extra work.

Each `packages.nix` exposes a `programs.<agent>.installVia` enum
option whose `default` reflects the preferred source for that agent
today. The enum is intentionally small — only sources that are
actually implemented — to surface bugs at eval time.

## Settings consumption — the central registry

All agents read from the same source of truth: `vars/ai-stack.nix`.
That file holds `agentDefaults`, `endpoints`, and the non-secret Z.ai provider,
model, and Doppler selectors under `zai`.
`router.localOnlyApiKeyEnv` provides the shared environment-variable name for
the Qwen Code and OpenCode local-only modes.
The generated `~/.config/ai-stack/registry.json` also includes `models`
(the capability-class registry) and effective endpoints. nix-side consumers
`import` the data file; non-nix consumers read the generated JSON.

`agentDefaults.agy` supplies the Antigravity default model, the one allowed
Sonnet model, and the default effort. The Antigravity guard ranks only the
default model, so it denies every other one. Claude Code exports the default
as `AGY_MODEL` and the Sonnet model as `AGY_SONNET_MODEL` for delegation hooks.
The launcher and regression checks read these values from the registry; the
launcher allows only those two models.

A new agent must NOT hardcode model IDs or endpoint URLs. Reach into the
registry instead. Version pins belong in `lib/versions.nix`.

## Brew-installed agents

Brew lives in nix-darwin (`homebrew.brews`), not home-manager. The
contract:

1. `lib/homebrew.nix` assigns the package to one default-off
   capability.
2. nix-darwin enables that capability in its central host profile.
3. nix-darwin passes the capability set once to
   `inputs.nix-ai.lib.homebrewFor` and merges the returned formulae and
   casks into Homebrew.
4. Agent's module includes a soft activation-time check that the
   binary is on PATH (warns rather than aborts, so users get a clear
   pointer when they enable the home-manager module without the
   companion nix-darwin rebuild).

`qwen-code` is the reference for this pattern.

## Locally-derived agents (Python from PyPI)

When nixpkgs lacks the agent and brew isn't on the table (Linux, or
the agent isn't bottled), package it from upstream as a real Nix
derivation in `modules/<agent>/package.nix`. Use
`python3Packages.buildPythonApplication` for Python tools,
`buildNpmPackage` for Node, `buildGoModule` for Go.

The shape for Python:

1. `fetchPypi { pname = "<pkg>"; version = ...; hash = ...; }`
2. Explicit `build-system` and `dependencies` lists from upstream's
   `requirements.in` / `pyproject.toml`.
3. `# renovate: datasource=pypi depName=<pkg>` annotation on the
   version pin so Renovate manages bumps automatically.
4. Inline `let`-bound mini-derivations for transitive deps that
   nixpkgs lacks or ships at incompatible versions.
5. `postPatch` to relax `>=` lower bounds on deps that nixpkgs ships
   at slightly older versions (functionally compatible, the bounds
   reflect upstream's "latest known good" tracking, not hard
   breakage).

### Risks worth tracking

| Risk | Mitigation |
| --- | --- |
| Transitive dep missing from nixpkgs | Add as inline `let`-bound mini-derivation in `package.nix` |
| Upstream version bound is tighter than nixpkgs | `substituteInPlace` to relax bound; verify the tool still works |
| Wheel uses platform-specific binaries | Conditional `fetchurl` on `stdenv.isDarwin` for wheel src |
| Sandbox-hostile transitive (test SIGKILL on darwin) | Skip via `skipDarwinChecks` in nix-home overlay |
| Native code missing symbols | Prefer `cp310-abi3` wheel over sdist when upstream offers both |

## Path to standalone flakes

Each per-agent module is structured so it can graduate to its own flake
with no behavior change. The graduation recipe:

1. `git mv modules/<agent>/ ../nix-ai-<agent>/` into a new repo.
2. Add a minimal `flake.nix` that exports `homeManagerModules.default`
   from `default.nix`.
3. Declare `inputs.nix-ai.url = "github:jpe-nix/nix-ai?ref=vN"` so the
   extracted flake still consumes `vars/ai-stack.nix` as the central
   registry.
4. In nix-ai's `flake.nix`, replace the in-tree import with the new
   flake input.

The central registry stays in nix-ai. Individual agents extract; the
config layer doesn't fragment.

### When to extract

Extract when one of:

- The agent has its own release cadence that doesn't align with
  nix-ai's (e.g., Claude Code's near-daily updates).
- The module grew its own non-trivial dependencies that pollute
  nix-ai's flake lock.
- A user wants to opt out of the rest of nix-ai but still use this
  one agent.

Don't extract preemptively. qwen-code stays in-tree until one of these
triggers fires.

## Migration checklist for existing modules

When refactoring `modules/claude/`, `modules/antigravity-cli-config.nix`, `modules/codex/`,
or `modules/fabric/` to this pattern:

- [ ] Split `default.nix` into the 4-5 standard sub-files.
- [ ] Add `programs.<agent>.installVia` option, even if only one value
      is implemented today.
- [ ] Remove any hardcoded model IDs / endpoint URLs that should be in
      `vars/ai-stack.nix` (or already are), and move version strings to
      `lib/versions.nix`.
- [ ] If the agent's preferred install source is brew, add it to
      `lib/homebrew.nix` under one default-off capability.
- [ ] If the agent isn't in nixpkgs and brew isn't suitable, package
      it as a real Nix derivation in `modules/<agent>/package.nix`
      (see the Python shape above). NEVER add an
      `home.activation` hook that calls `pip install`, `npm install`,
      `uv tool install`, or similar.
- [ ] Write a README mirroring the qwen-code shape (What it
      manages, Install source, Model selection).
- [ ] Verify with `nix flake check` and a real `darwin-rebuild switch`.
