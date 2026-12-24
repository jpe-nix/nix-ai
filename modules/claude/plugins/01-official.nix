# Tier 1 — Anthropic-published marketplaces (highest precedence in duplicate resolution).
# Tier 1 — Anthropic Official
#
# Duplicate Resolution Rule:
#   Plugins in this file are PREFERRED over ALL other tiers (2, 3, 4, 5).
#   Nothing supersedes Tier 1.
#
# When a role (e.g., code-reviewer, playwright) ships from both Tier 1 and a
# lower tier, KEEP the Tier 1 variant and disable the lower-tier duplicate
# in its respective NN-descriptor.nix file.
#
# Marketplaces in this tier:
#   - claude-plugins-official (anthropics/claude-plugins-official, 18410★)
#       Anthropic-authored core plugins. First-party MCP integrations
#       (GitHub, Slack, Stripe, etc.) ALSO live in this marketplace upstream
#       but are kept in 02-vendors.nix because their priority logic is
#       "first-party AI/cloud vendor", not "Anthropic-authored plugin".
#   - anthropic-agent-skills (anthropics/skills, 127235★)
#       Anthropic-curated skill bundles. The marketplace exposes three
#       plugins (document-skills, example-skills, claude-api) whose
#       manifests declare partitioned `skills` arrays — but each plugin
#       checks out the FULL anthropics/skills repo, so every plugin
#       loads the SAME 17 skills (algorithmic-art, brand-guidelines,
#       canvas-design, claude-api, doc-coauthoring, docx, frontend-design,
#       internal-comms, mcp-builder, pdf, pptx, skill-creator,
#       slack-gif-creator, theme-factory, web-artifacts-builder,
#       webapp-testing, xlsx). Enabling more than one = duplicate
#       registrations for zero added coverage. Verified 2026-05-27 on
#       disk against the cache checkouts. Keep at most one on.

_:

{
  enabledPlugins = {
    # ========================================================================
    # claude-plugins-official — Anthropic-authored core plugins
    # ========================================================================

    # Off: the github-workflows skills ship and prune-branches do this job.
    "commit-commands@claude-plugins-official" = false;

    # Code Review (essential) — Tier 1 keepers; supersedes Tier 4 duplicates
    # in 04-community.nix (codebase-cleanup, tdd-workflows, code-refactoring all ship
    # a code-reviewer agent that we disable there).
    # Disabled: no use in 30 days of session logs (2026-09-08 to 2026-10-08).
    "code-review@claude-plugins-official" = false;
    "pr-review-toolkit@claude-plugins-official" = false;

    # Off: the agentops review skill does this job.
    "feature-dev@claude-plugins-official" = false;

    # Security guidance: disabled
    "security-guidance@claude-plugins-official" = false;

    # Off everywhere; a repository that builds plugins imports the plugins pack (packs.nix).
    "plugin-dev@claude-plugins-official" = false;
    # Disabled: its four per-tool-call hooks only read rule files in the session cwd;
    # the rules now run as content-guards credential-guard.
    "hookify@claude-plugins-official" = false;

    # Setup & Management
    # Disabled: no use in 30 days of session logs (2026-09-08 to 2026-10-08).
    "claude-code-setup@claude-plugins-official" = false;
    "claude-md-management@claude-plugins-official" = false;

    # Frontend Design — standalone single-skill plugin, and it STAYS off.
    # The skill itself is required everywhere, but it is delivered through
    # programs.agentSkills.claudeAlwaysListed (~/.claude/skills), which reaches
    # every repository rather than only those with the plugin enabled.
    # Enabling this as well would list the same skill twice in one session.
    # Two worktrees carry a local `true` here; do not let it ride along on a
    # merge. Re-enable here, never in user settings.
    "frontend-design@claude-plugins-official" = false;

    # Code transformation skills — refactoring + simplification for docs
    # work and general code maintenance.
    # code-modernization: DISABLED (legacy/mainframe uplift; 0 real use per
    # Splunk). Import per-repo via packs.nix `modernization` when needed.
    "code-modernization@claude-plugins-official" = false;
    "code-simplifier@claude-plugins-official" = false;

    # Dev kits — Agent SDK + MCP server scaffolding. DISABLED (0 real use per
    # Splunk). Import per-repo via packs.nix `mcp-dev` when building MCP/SDK apps.
    "agent-sdk-dev@claude-plugins-official" = false;
    "mcp-server-dev@claude-plugins-official" = false;

    # Language Servers & Developer Tools
    "pyright-lsp@claude-plugins-official" = true;
    # Flipped on 2026-09-13 when typescript-language-server went onto global
    # PATH (modules/ai-tools.nix) — the plugin only spawns a binary already
    # present, so enabling it costs nothing where TS is unused.
    "typescript-lsp@claude-plugins-official" = true;

    # Explicit denies — marketplace auto-installs, we lock them off.
    # ralph-loop: 0 invocations in 3 months of session history.
    "ralph-loop@claude-plugins-official" = false;

    # ========================================================================
    # anthropic-agent-skills — Anthropic-curated skill bundles
    #
    # All three plugins in this marketplace check out the entire
    # anthropics/skills repo and expose the SAME 17 skills, ignoring
    # the manifest's per-plugin skill array. See the marketplace
    # comment above for the full list and verification details.
    # Enabling more than one yields duplicate registrations for zero
    # added coverage. Keep at most one on.
    #
    # All three are off: each adds the same 17 skills to every session. The plugin option
    # selects whole bundles; shared harnesses select individual sources in
    # ../../agent-skills/default.nix.
    # ========================================================================

    # Office-document bundle remains disabled.
    "document-skills@anthropic-agent-skills" = false;

    "example-skills@anthropic-agent-skills" = false;

    # Off: same skills as the other two bundles.
    "claude-api@anthropic-agent-skills" = false;
  };
}
