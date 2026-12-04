# Security Policy

## Supported versions

Only the latest release receives security fixes. Please update to the newest version before reporting.

## Reporting a vulnerability

Please do not open a public issue for security problems.

Use GitHub private vulnerability reporting: go to the **Security** tab of this repository and choose **Report a vulnerability**. The report stays private between you and the maintainer.

Helpful details: the MacTune version, your macOS version, the steps to reproduce, and the impact you see.

## Scope

MacTune runs locally and has no server component. Areas worth reporting include the commands that ask for administrator permission (memory purge and DNS flush), the file deletion rules in the cleanup and uninstall features, and anything that could move or delete files outside the user's home folder.
