# Copilot CLI Formatter
{
  # Get trusted directories
  getTrustedFolders =
    permissions:
    let
      dirs = permissions.directories or { };
    in
    (dirs.home or [ ]) ++ (dirs.development or [ ]) ++ (dirs.config or [ ]);
}
