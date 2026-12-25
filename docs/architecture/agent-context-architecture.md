# Agent Context Architecture

What every agent session loads at startup, across every harness, and the tiers
that decide it. Supersedes [`plugin-scoping.md`](plugin-scoping.md), which
covers Claude Code only.

## The budget, measured

Numbers come from fresh headless sessions in this repo on 2026-09-02, using
`--settings` / `--setting-sources` overrides (above user settings), from each
log's first `usage` block.

| Configuration | First request |
| --- | ---: |
| Default | 128,949 |
| Agent teams off | 127,975 |
| `ENABLE_TOOL_SEARCH=false` ("load everything") | 127,749 |
| `--setting-sources user` (drop project + local) | 113,889 |
| `--setting-sources ''` (no settings at all) | **64,068** |

> **64,068 is withdrawn.** `--setting-sources ''` drops settings layers, not
> MCP servers, so the MCP-attached result is not a floor. **The floor is
> 32,914**, measured without MCP or settings in an empty directory outside
> `$HOME`.
>
> All conclusions from 64k were wrong, especially "a subagent cannot go below
> ~64k." A subagent measuring 80,746 is 41% floor, so **a sub-60k subagent is
> a lever problem, not a harness limitation**.

Read it as two blocks:

- **Floor 32,914** for a session loading every built-in tool: Claude Code's
  system prompt and built-in tool schemas. Not an *absolute* floor: an agent
  definition with `tools: Read` measures **22,680**, because `tools:` gates
  which schemas load, not only which may execute. See the measurement companion.
- **Addressable ~56k** — everything above it: plugins, their skill and agent
  listings, MCP configuration, and the instruction chain. About 3,900 tokens
  the old figure called immovable are instruction content, the most
  user-controllable material in the session.

Full nested decomposition, instrument properties, refuted hypotheses and the
manual-invoke precondition:
[`agent-context-measurement.md`](agent-context-measurement.md).

Two tested non-problems:

- **MCP tool schemas.** Startup injects only a names index (94 names, 3,324
  bytes). The documented maximally-eager `ENABLE_TOOL_SEARCH` value costs
  ~1,200 tokens; tool search is not a lever here.
- **Agent listings.** The current enabled set is ~1,600 bytes.

## Which tree each harness reads

A cut helps only the harness that reads the tree.

| Harness | Reads | Entries today |
| --- | --- | ---: |
| Claude Code | `~/.claude/skills` + enabled plugin skills + `<repo>/.claude/skills` | 6 + plugins |
| Codex | `~/.agents/skills` natively (`~/.codex/skills` holds only `.system`) | 72 |
| Cursor | `~/.agents/skills` and `<repo>/.agents/skills` natively | 72 |
| OpenCode | `~/.agents/skills` natively | 72 |
| qwen | `~/.qwen/skills` → symlink to the shared tree | 72 |
| agy / Antigravity | `~/.gemini/antigravity{,-cli}/skills`, `~/.gemini/config/skills` → same tree | 72 |
| Hermes | Runs off-box; no local skill tree on the workstation | — |

**Claude Code does not read `~/.agents/skills`.** Verified: `microsoft-foundry`
is in that tree, shipped by no enabled plugin, yet absent from Claude's skill
listing. Shared-tree names that do appear use plugin prefixes
(`github-workflows:merge-pr`), not the tree's flat names.

Thus, **`programs.agentSkills.activeGroups` scopes six harnesses, not Claude.**
Claude's levers are its plugin set, `~/.claude/skills`, and
`<repo>/.claude/skills`.

### `~/.claude/skills` is the only unconditional Claude tree

Two Claude trees are conditional: plugin skills appear only when enabled, and
enabling a plugin for one skill buys its whole bundle. The direnv linker manages
`<repo>/.claude/skills`; `AGENTS.md` frontmatter still selects groups. The
linker also selects groups by origin: `programs.agentSkills.originGroups` maps a
regular expression on `owner/repository` to groups, so one entry covers every
repository of an owner. These repos need no `AGENTS.md`. The default selects
`cribl` for the Cribl organizations and repository families. Selected groups use
the linker's normal group-derived MCP configuration. Outside a repository, the
linker uses the current folder, so a folder of clones can declare groups in its
own `AGENTS.md`.

Link a skill needed in *every* repository into `~/.claude/skills` —
`programs.agentSkills.claudeAlwaysListed`. Keep this list short: each entry is
listed in every session and subagent, and an enabled plugin's name would appear
twice. The repo linker excludes both sources from `<repo>/.claude/skills` to
avoid duplicates.
Other six harnesses need nothing extra; they read the shared root
unconditionally.

## The three tiers

Every skill sits in exactly one tier. The default is the cheapest one.

| Tier | Cost at startup | Reached by | Use for |
| --- | --- | --- | --- |
| **always-listed** | Full name + description, every session | Model picks it unprompted | A small core that applies to any task in any repo |
| **group-listed** | Name + description, only in repos declaring the group | Model picks it unprompted, in that repo | Domain skills — nix, homelab, cribl, docs |
| **manual-invoke** | **Nothing** until called | `/name`, typed | Everything else. This is the default. |

`manual-invoke` is `disable-model-invocation: true` in the skill's frontmatter.
Claude Code says these skills stay "completely out of context until you invoke
them with `/name`" — full reachability at zero listing cost.

### Harness support for tier 3 is not uniform

`disable-model-invocation` is a Claude Code frontmatter key, **not** in the
agentskills.io canonical spec (only an open proposal). Support elsewhere is
from a peer session's check of each harness's source and docs, not independently
re-verified here:

| Harness | Tier 3 support | Evidence |
| --- | --- | --- |
| Claude Code | native | documented |
| Cursor | native | documented |
| qwen-code | native | `packages/core/src/skills/skill-load.ts` |
| Codex | equivalent, different key | `agents/openai.yaml`, `policy.allow_implicit_invocation: false` |
| OpenCode | not supported | the open request was closed; the shipped fix is coarser than per-skill |
| Antigravity | not supported | zero hits in the shared skill loader |

Codex, Cursor, OpenCode and current qwen-code read `~/.agents/skills` natively;
Claude Code does not (see above). Antigravity needs this repo's
explicit symlinks into its own tree.

Where a harness lacks tier 3, scope skills by group membership: present in the
tree or not. Do not promise an unsupported tier.

## One declaration, many renderers

A repository declares its groups once:

```yaml
# AGENTS.md frontmatter
skill-groups: [core, homelab]
```

`iac`, `security`, `observability`, `splunk` and `web` are opt-in: a repository
that builds a site or user-facing HTML declares `web` for the Chrome web-platform
guidance.

That declaration and nix-ai's group→skill map at
`~/.agents/skills/GROUPS.json` plus group→MCP-server map at
`~/.agents/skills/GROUP-MCP.json` (`programs.agentSkills.groupMcpServers`)
generate everything else:

| Output | Consumed by |
| --- | --- |
| `<repo>/.agents/skills/` symlinks | Codex, Cursor, OpenCode, qwen, agy |
| `<repo>/.claude/skills/` symlinks | Claude Code |
| `<repo>/.mcp.json` (untracked) | Claude Code |

Plugin scoping is separate and committed (see
[plugin-scoping.md](plugin-scoping.md)). The linker does not write
`.claude/settings.json`, `.codex/config.toml` or `opencode.json`.

Renderer: `agent-skill-groups link`, invoked from
`~/.config/direnv/lib/agent-skill-groups.sh`, which direnv sources before every
`.envrc`. It manages only `/nix/store` symlinks and writes `.git/info/exclude`.

**Never hand-write a per-harness file.** A second loading path beside the
native one caused the 2026-09-02 regression: the shared tree was trimmed to 72
for its five readers, while the linker wrote 80 skills into
`<repo>/.claude/skills` (Claude's tree), taking `tofu-proxmox` from 82k to
133k–183k.

**The linker must emit each skill at its declared tier**: link and list
group-listed skills; link and mark manual-invoke skills. Linking everything at
tier 1 costs.

## Rules

1. **Default to manual-invoke.** List a skill only if useful in repos that
   have not declared its group.
2. **Cut the tree the harness actually reads**, per the table above. A cut
   aimed at the wrong tree measures as zero.
3. **Measure both directions before believing a lever.** Testing `auto` and
   `false` for `ENABLE_TOOL_SEARCH` showed a ~1k difference, ruling it out.
4. **Nothing may become unreachable.** Moving a skill down a tier is only valid
   if it can still be invoked — by `/name`, or by declaring its group in the
   repo that needs it.
5. **Only new sessions see a cut.** Listings are injected at startup; a running
   session keeps whatever it began with.

## Measuring

Tokens of the first request, with a fixed prompt:

```sh
claude -p "reply OK" --output-format json |
  jq '.usage | .input_tokens + .cache_creation_input_tokens + .cache_read_input_tokens'
```

Two runs compare only with the same MCP servers: `--strict-mcp-config --mcp-config <file>` fixes the set.

Per harness:

| Harness | Command |
| --- | --- |
| Claude | first `usage` block of a fresh session log; `/context` for the split |
| Codex | `codex debug prompt-input \| wc -c` |
| OpenCode | `opencode debug skill`, `opencode stats` |
| qwen / agy | tree parity against `~/.agents/skills` |

Targets: **main session < 90k**; **subagent < 60k**. Reaching the latter needs
~20,700 cut from ~47,800 configurable tokens; the skill listing alone is
12,543.

## Measured: MCP is the largest block, not skills

Measured 2026-09-02 in `nix-ai` with `claude -p "reply OK"`, first-request
tokens. This supersedes the initial framing, which assumed the skill listing
was the dominant cost.

| Configuration | First request |
| --- | ---: |
| default | 111,311 |
| `--strict-mcp-config` (no MCP) | 71,516 |
| `--strict-mcp-config --setting-sources ''` | 36,693 |

MCP tool schemas cost **39,795 tokens**. In the same session, the skill listing
was 17,026, agent listing 6,217, and always-on instruction chain ~13,500.

Isolating the local servers (`--strict-mcp-config --mcp-config <file>`):

| Local MCP set | First request | Cost over no-MCP |
| --- | ---: | ---: |
| none | 71,516 | — |
| `codex,fabric,grep,time` | 76,990 | 5,474 |
| all seven | 109,015 | 37,499 |

Over the four-server baseline: **zammad 22,139**, apple-events 6,746, vikunja
3,140. An incident-tracking server a typical session never calls costs one
fifth of that session's context.

Hence the third tier applies to MCP servers exactly as it does to skills; how
servers are held out and attached per repository is in
[mcp-on-demand.md](mcp-on-demand.md).

### `ENABLE_TOOL_SEARCH` does not help — settled

The real environment-variable test supersedes an earlier `--settings` override,
which does not reach the startup decision:
`auto:10` 108,176 / `auto` 113,580 / unset 111,311 / `false` 111,311. The
documented "load everything" value equals the default exactly. The knob is inert
on this stack; save by not attaching a server.
