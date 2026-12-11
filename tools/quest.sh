#!/usr/bin/env bash
# Quest helper for the SeeSaw Quest app (docs/camera-probe.md).
#
# Works when the Quest is plugged into this computer, and when it is plugged into another one (for example a
# MacBook) while Godot and the sidecar run here. In that case, first run this on the computer with the Quest:
#   adb start-server
#   ssh -N -R 15037:127.0.0.1:5037 -L 8765:127.0.0.1:8765 -L 6007:127.0.0.1:6007 <you>@<this machine>
# and set SEESAW_ADB_PORT=15037 here (that forwarded port reaches its adb server).
#
# Usage: tools/quest.sh check | connect | install [apk] | logs | backend <url|usb> [fallback url|-] [png|jpeg] | pull-logs [dir]
#   check    the headset is visible to adb
#   connect  the app on the headset reaches the sidecar here (adb reverse for port 8765)
#   install  installs the APK (default build/seesaw-quest.apk), connects and starts the app
#   logs     follows the app's Godot log
#   backend  where the app sends probes: a URL such as http://192.168.1.20:8765/probe (Wi-Fi, no cable: run
#            the sidecar with --host 0.0.0.0 on a machine the headset can reach), or usb (127.0.0.1 through
#            adb reverse, the default). An optional second URL is tried when the first cannot be reached, so
#            `backend usb http://192.168.1.20:8765/probe` uses the cable while it is in and Wi-Fi otherwise.
#            An optional third word picks the upload format: jpeg (default: smaller and faster) or png
#            (lossless); `backend usb - png` keeps the cable and sends PNG.
#            Takes effect the next time a mode opens.
#   pull-logs copies the app's Godot log files (user://logs, one per run) to dir (default reports/logs),
#            with a `seesaw probe=` line per probe: format, bytes and client/server time.
set -euo pipefail

if [[ -n "${SEESAW_ADB_PORT:-}" ]]; then
	export ANDROID_ADB_SERVER_PORT="$SEESAW_ADB_PORT"
fi
ADB="${ADB:-adb}"
PACKAGE="org.seesaw.quest"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

check() {
	local devices
	# adb starts a local server when it finds none, which would take the tunnel's port: look first.
	if [[ -n "${ANDROID_ADB_SERVER_PORT:-}" ]] && ! (exec 3<>"/dev/tcp/127.0.0.1/$ANDROID_ADB_SERVER_PORT") 2>/dev/null; then
		echo "Nothing listens on port $ANDROID_ADB_SERVER_PORT: open the ssh tunnel from the computer with the Quest first" >&2
		echo "(see the comment at the top of this script)." >&2
		exit 1
	fi
	if ! devices="$("$ADB" devices 2>&1)"; then
		echo "adb could not reach its server${ANDROID_ADB_SERVER_PORT:+ on port $ANDROID_ADB_SERVER_PORT}:" >&2
		echo "$devices" >&2
		echo "Is the ssh tunnel from the computer with the Quest open? See the comment at the top of this script." >&2
		exit 1
	fi
	if ! grep -qE $'\tdevice$' <<<"$devices"; then
		echo "$devices" >&2
		echo "No headset ready: plug it in, turn on developer mode and accept 'Allow USB debugging' in the headset." >&2
		exit 1
	fi
	grep -E $'\tdevice$' <<<"$devices"
}

connect() {
	"$ADB" reverse tcp:8765 tcp:8765 >/dev/null
	echo "Headset port 8765 now reaches the sidecar here."
}

case "${1:-}" in
	check)
		check
		;;
	connect)
		check >/dev/null
		connect
		;;
	install)
		check >/dev/null
		apk="${2:-$ROOT/build/seesaw-quest.apk}"
		"$ADB" install -r "$apk"
		connect
		"$ADB" shell monkey -p "$PACKAGE" -c android.intent.category.LAUNCHER 1 >/dev/null
		echo "Started $PACKAGE: put the headset on."
		;;
	backend)
		check >/dev/null
		target="${2:-}"
		fallback="${3:-}"
		[[ "$fallback" == "-" ]] && fallback=""
		format="${4:-}"
		url='^https?://[A-Za-z0-9.:_/-]+$'
		if [[ -n "$format" && "$format" != "png" && "$format" != "jpeg" ]]; then
			echo "Usage: tools/quest.sh backend <http://<address>:8765/probe | usb> [http://<address>:8765/probe | -] [png | jpeg]" >&2
			exit 2
		fi
		if [[ -n "$fallback" && ! "$fallback" =~ $url ]]; then
			echo "Usage: tools/quest.sh backend <http://<address>:8765/probe | usb> [http://<address>:8765/probe | -] [png | jpeg]" >&2
			exit 2
		fi
		if [[ "$target" == "usb" && -z "$fallback" && -z "$format" ]]; then
			"$ADB" shell "run-as $PACKAGE rm -f files/seesaw_backend.txt"
			echo "The app uses the cable again (127.0.0.1:8765 through adb reverse)."
		elif [[ "$target" == "usb" || "$target" =~ $url ]]; then
			[[ "$target" == "usb" ]] && target="http://127.0.0.1:8765/probe"
			"$ADB" shell "run-as $PACKAGE sh -c 'mkdir -p files && printf \"%s\n%s\n%s\n\" $target \"$fallback\" $format > files/seesaw_backend.txt'"
			echo "The app sends probes to $target${fallback:+, or to $fallback when that cannot be reached}${format:+, as $format} (reopen the mode, or restart the app)."
		else
			echo "Usage: tools/quest.sh backend <http://<address>:8765/probe | usb> [http://<address>:8765/probe | -] [png | jpeg]" >&2
			exit 2
		fi
		;;
	logs)
		check >/dev/null
		"$ADB" logcat -s godot:V
		;;
	pull-logs)
		check >/dev/null
		dir="${2:-reports/logs}"
		mkdir -p "$dir"
		stamp="$(date +%Y-%m-%d-%H%M%S)"
		files="$("$ADB" shell "run-as $PACKAGE ls files/logs 2>/dev/null" | tr -d '\r')"
		if [[ -z "$files" ]]; then
			echo "No Godot logs on the headset yet (open the app once with this build)." >&2
			exit 1
		fi
		for name in $files; do
			"$ADB" exec-out run-as "$PACKAGE" cat "files/logs/$name" > "$dir/${name%.log}-$stamp.log"
			echo "$dir/${name%.log}-$stamp.log"
		done
		;;
	*)
		sed -n '2,23p' "$0"
		exit 2
		;;
esac
