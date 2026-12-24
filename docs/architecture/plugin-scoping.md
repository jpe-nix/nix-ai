# Plugin Scoping — User-Level vs Per-Repo

How Claude Code plugins are partitioned between **user-level** (every session) and
**per-repo** (only sessions inside a specific worktree).

## The problem

Claude Code allocates a **skill listing budget** — by default, 1% of the context window
for skill descriptions. With many globally-enabled plugins generating hundreds of skills,
descriptions overflow the budget and Claude Code silently drops most of them. `/doctor`
reports them under "skill descriptions dropped".

When descriptions are dropped, semantic skill discovery degrades — Claude can no longer
match user requests to dropped skills because it cannot see what those skills do.

## The two-layer model

```text
~/.claude/settings.json                   ← user-level (Nix-managed)
  enabledPlugins:                            Universal-only: agentops, ponytail,
    "agentops@…": true                       pyright-lsp, etc.
    "ansible-workflows@…": false
    "terraform-module-builder@…": false

  +
~/git/<repo>/main/.claude/settings.json   ← per-repo (committed, deep-merged on session start)
  enabledPlugins:                            Project-specific overrides: ansible, terraform,
    "ansible-workflows@…": true              proxmox, etc.
    "proxmox-infrastructure@…": true
```

Claude Code deep-merges project-scoped settings on top of user settings on session start.
A plugin disabled at user level can be re-enabled per-repo without touching global config.

## Universal plugins (stay at user level)

Tier 1–4 plugins in `modules/claude/plugins/` are universal or cross-cutting:
code review, commits, PRs, document skills, Python/backend development helpers, etc.
These apply to every session regardless of repo and stay enabled in
`~/.claude/settings.json`.

## Project-specific plugins (per-repo enable)

Tier 5 plugins (`modules/claude/plugins/05-specialty.nix`) are disabled at user level
and re-enabled per-repo. Mapping:

| Repo | Plugins to enable in `<repo>/.claude/settings.json` |
| --- | --- |
| `terraform-proxmox` | `terraform-module-builder@claude-code-plugins-plus`, `infrastructure-as-code-generator@claude-code-plugins-plus`, `proxmox-infrastructure@lunar-claude` |
| `terraform-aws`, `terraform-aws-bedrock`, `terraform-aws-static-website`, `terraform-runs-on`, `tf-splunk-aws` | `terraform-module-builder@claude-code-plugins-plus`, `infrastructure-as-code-generator@claude-code-plugins-plus` |
| `ansible-proxmox`, `ansible-proxmox-apps` | `ansible-workflows@lunar-claude`, `proxmox-infrastructure@lunar-claude` |
| `ansible-splunk` | `ansible-workflows@lunar-claude` |
| Personal note-vault repos | `obsidian@obsidian-skills`, `obsidian-visual-skills@axton-obsidian-visual-skills`, `visual-explainer@visual-explainer-marketplace` |
| Browser-automation repos | `browser-use@browser-use-skills` |

Add to a repo:

```json
{
  "enabledPlugins": {
    "terraform-module-builder@claude-code-plugins-plus": true,
    "infrastructure-as-code-generator@claude-code-plugins-plus": true
  }
}
```

Commit to `.claude/settings.json` (not `.claude/settings.local.json` — the `.local` variant
is gitignored and won't propagate to teammates or worktrees).

## Enable a plugin from the command line

The native command writes the entry to the committed settings of the repository, also for a
plugin that is off at user level:

```bash
cd ~/git/<repo>/<worktree>
claude plugin enable terraform-module-builder@claude-code-plugins-plus --scope project
git add .claude/settings.json && git commit -m "chore: enable the terraform plugin"
```

For a plugin that is not installed yet, `claude plugin install` takes the same arguments.

More plugins that are off at user level, by topic:

| Topic | Plugins |
| --- | --- |
| Architecture diagrams | `engineer-design-diagram@claude-code-plugins-plus`, `next-ai-drawio@claude-community` |
| API and backend design | `api-design-principles@claude-skills`, `rest-api-design@claude-skills`, `better-auth@claude-skills`, `backend-development@claude-code-workflows` |
| MCP servers and Agent SDK apps | `mcp-server-dev@claude-plugins-official`, `agent-sdk-dev@claude-plugins-official` |
| Legacy modernization | `code-modernization@claude-plugins-official` |
| Building Claude Code plugins | `plugin-dev@claude-plugins-official`, `hookify@claude-plugins-official` |
| Skills and instruction files | `claude-md-management@claude-plugins-official` |
| Issue analysis and DevOps | `analyze-issue@cc-marketplace`, `devops-automator@cc-marketplace` |

## Budget headroom

The `skillListingBudgetFraction` option (schema and default provided by the
`nix-claude-code` flake input) controls how much of the context window Claude
Code reserves for skill descriptions. Raising it above the upstream default gives
headroom for the universal plugin set without dropping descriptions even if a few
project plugins are also enabled per-repo.

If `/doctor` ever reports drops again:

1. Check whether new universal-tier plugins were added (Tier 1–4) — prefer pruning over
   raising the budget.
2. If pruning is not viable, set a higher `skillListingBudgetFraction` in
   `modules/claude-config.nix`.

## Verification

After changing user-level config in nix-ai:

1. `nix flake check` — option regression test verifies the budget setting is present.
2. `darwin-rebuild switch` to deploy.
3. Fresh Claude Code session in `~/git/nix-ai/main`:
   - `/doctor` → no "skill descriptions dropped" line.
   - `/context` → Skills line within the configured budget fraction.

After adding per-repo `.claude/settings.json` in a consumer repo:

1. Fresh session inside the repo worktree.
2. `/skills` → confirm the per-repo plugins are listed.
3. `/skills` in an unrelated repo → confirm those plugins are *not* listed.

## Related

- `modules/claude/plugins/05-specialty.nix` — globally disabled project-specific plugins
- `modules/claude-config.nix` — Claude config wiring (`skillListingBudgetFraction`, plugin enables)
- `.claude/rules/plugin-cache-architecture.md` — read/write boundaries for plugin cache

## Skill groups (non-Claude harnesses)

### Matt Pocock skills

The `mattpocock-skills` flake input supplies the engineering and productivity
skills from [mattpocock/skills](https://github.com/mattpocock/skills). Claude uses
the native `mattpocock-skills@mattpocock` plugin. Shared discovery reads the
plugin's declared skill paths, including categorized directories, and links
each complete directory so references, scripts, and Codex metadata remain available.

Invocation policy follows upstream. Workflow entrypoints require a user request;
reusable primitives remain model-invoked. The shared index marks manual-only
entries, and Codex receives `agents/openai.yaml`. OpenCode's native commands
read those same skill files and forward arguments, while skill permissions hide
manual workflows from automatic selection. Other clients use their native
loader, or read the named `SKILL.md` through the index when no loader exists.

Matt's user-invoked `handoff` is the sole provider. It writes a portable Markdown
document in the OS temporary directory. The standalone `goal` skill still
provides a capped goal statement. Repository instructions take precedence over
upstream tracker, documentation, credential, and pull-request examples.

Claude sessions are scoped by the two-layer plugin model above. The shared
`~/.agents/skills` catalog consumed by the other harnesses (Codex, OpenCode,
qwen, agy, loader-less agents via `INDEX.md`) has the same context-cost
problem and its own gate: `programs.agentSkills.groups` +
`programs.agentSkills.activeGroups`.

- `groups` — named skill groups over the catalog, defined once (a skill may
  belong to several). Members that match no discovered skill are ignored,
  same forward-tolerance as `categories`.
- `activeGroups = null` (default) deploys every discovered skill — the
  previous behavior. A list deploys exactly the union of the named groups,
  and `INDEX.md` shrinks to match, so loader-less harnesses see the same
  scoped surface.
- Naming an undefined group is an eval-time assertion failure, not a silent
  no-op.

Definitions belong in this repo (or in data merged from the instruction SSOT
input); host configs (nix-darwin) only choose `activeGroups`. Regression
coverage: `lib/checks/agent-skills.nix` (`agent-skills-groups`).
