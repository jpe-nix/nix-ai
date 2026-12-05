# Home Manager links settings.json read-only. A choice Claude Code tries to save
# there, such as /model, lasts for that session only, so lasting preferences are
# declared here. ~/.claude.json, its own state file, stays writable.
{ config, lib, ... }:
{
  config = lib.mkIf config.programs.claude.enable {
    programs.claude = {
      readOnlySettings.enable = lib.mkDefault true;

      # These keys are untyped freeform attrs, so a priority wrapper such as
      # mkDefault would be written to settings.json as-is.
      settings = {
        tui = "fullscreen";
        feedbackDrafts = "off";
        agentPushNotifEnabled = true;
        inputNeededNotifEnabled = true;
      };
    };
  };
}
