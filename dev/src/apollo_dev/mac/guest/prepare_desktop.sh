#!/usr/bin/env bash
# Runs inside the VM. Keeps everything but the app under test off the screen.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

agent=$(realpath "$(ps -o comm= -p "$(pgrep -ox tart-guest-agent)")")

# macOS asks whether the agent may keep capturing the screen, unless it was just asked.
approvals="$HOME/Library/Group Containers/group.com.apple.replayd"
mkdir -p "$approvals"
cat > "$approvals/ScreenCaptureApprovals.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>$agent</key>
    <dict>
        <key>kScreenCaptureAlertableUsageCount</key>
        <integer>1</integer>
        <key>kScreenCaptureApprovalLastAlerted</key>
        <date>2099-01-01T00:00:00Z</date>
        <key>kScreenCaptureApprovalLastUsed</key>
        <date>2099-01-01T00:00:00Z</date>
        <key>kScreenCapturePrivacyHintDate</key>
        <date>2099-01-01T00:00:00Z</date>
        <key>kScreenCapturePrivacyHintPolicy</key>
        <integer>2147483647</integer>
    </dict>
</dict>
</plist>
PLIST

# Widgets, shortcuts and Spotlight take most of a busy Mac's time from the app, until its
# sound has gaps. The cleaner of a nearly full disk, cache_delete, stops every recording of
# the screen.
for service in chronod notificationcenterui.agent siriactionsd cache_delete; do
  launchctl disable "gui/$UID/com.apple.$service"
  launchctl bootout "gui/$UID/com.apple.$service" 2> /dev/null || true
done
sudo mdutil -a -i off > /dev/null 2>&1 || true

pkill -f '^/(System/)?Applications/' || true

# The image comes with an open Finder window. Closing it needs leave to control Finder.
privacy=$(sudo find /private/var/containers/Data/ProtectedSystem -path '*/com.apple.TCC/TCC.db')
sudo sqlite3 "$privacy" "INSERT OR REPLACE INTO access
    (service, client, client_type, auth_value, auth_reason, auth_version,
     indirect_object_identifier_type, indirect_object_identifier)
    VALUES ('kTCCServiceAppleEvents', '$agent', 1, 2, 0, 1, 0, 'com.apple.finder')"
killall tccd 2> /dev/null || true
osascript -e 'tell application "Finder" to close every window' > /dev/null

# screencapture hangs when it records a still screen, so something has to move.
defaults write com.apple.menuextra.clock ShowSeconds -bool true
killall ControlCenter MenuBarAgent 2> /dev/null || true

# The first recording after a start begins about two seconds late.
warm_up=$(mktemp -d)
timeout 30 screencapture -x -V2 "$warm_up/screen.mov" || true
rm -r "$warm_up"
