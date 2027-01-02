#!/usr/bin/env bash
# Runs inside the VM. Lets an installed app use the microphone, record the screen, post
# input and watch input, without a question. An app that may post input also counts as
# trusted for Accessibility, although the sandbox still keeps it from using that.
set -euo pipefail
[[ $(sysctl -n kern.hv_vmm_present) == 1 ]] || { echo "This only runs inside a VM." >&2 && exit 1; }

id=$(plutil -extract CFBundleIdentifier raw "/Applications/$1/Contents/Info.plist")

allow() {
  sudo sqlite3 "$1" "INSERT OR REPLACE INTO access
    (service, client, client_type, auth_value, auth_reason, auth_version,
     indirect_object_identifier_type, indirect_object_identifier)
    VALUES ('$2', '$id', 0, 2, 4, 1, 0, 'UNUSED')"
}

of_user=$(sudo find /private/var/containers/Data/ProtectedSystem -path '*/com.apple.TCC/TCC.db')
of_system='/Library/Application Support/com.apple.TCC/TCC.db'
allow "$of_user" kTCCServiceMicrophone
for service in ScreenCapture PostEvent ListenEvent; do
  allow "$of_system" "kTCCService$service"
done
sudo killall tccd

# The app gets the same answer that prepare_desktop.sh wrote for the agent.
approvals="$HOME/Library/Group Containers/group.com.apple.replayd/ScreenCaptureApprovals.plist"
agent=$(realpath "$(ps -o comm= -p "$(pgrep -ox tart-guest-agent)")")
/usr/libexec/PlistBuddy -c "Delete :$id" "$approvals" > /dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Copy :$agent :$id" "$approvals"
killall -9 replayd 2> /dev/null || true
