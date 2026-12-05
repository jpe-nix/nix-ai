# Claude Code reads settings.json but does not save into it: Home Manager links
# the render. Preferences it would otherwise save there are declared here.
# ~/.claude.json, its own state file, stays writable.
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
