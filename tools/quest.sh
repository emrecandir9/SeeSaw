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
#        | build | session-start [label] | session-end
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
#   build    (the computer with Godot) exports a debuggable APK to build/seesaw-quest.apk with the commit baked in,
#            so the app's log names its build. GODOT=<godot executable> if `godot` is not on the PATH.
#   session-start  (lab session, docs/lab-session.md) makes reports/lab/<time>-<label>/, records the headset,
#            the app on it, this machine and its GPU in session.txt, moves older app logs to old-logs/, connects
#            the cable, restarts the app, and prints the sidecar command that logs into that folder.
#   session-end  copies the app's logs into the session folder and writes summary.md from all its logs.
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

GODOT_BIN="${GODOT:-$(command -v godot || echo "$HOME/Downloads/Godot.app/Contents/MacOS/Godot")}"
CURRENT="$ROOT/reports/lab/.current"

build() {
	local info="$ROOT/godot/build_info.gd" commit dirty
	commit="$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
	dirty="$(git -C "$ROOT" status --porcelain --untracked-files=no 2>/dev/null | wc -l | tr -d ' ')"
	# A script, so the export always includes it; removed again after the export, so an editor build never
	# carries an old commit.
	printf 'extends RefCounted\nconst TEXT := "commit=%s dirty=%s built=%s"\n' "$commit" "$dirty" "$(date -u +%Y-%m-%dT%H:%MZ)" > "$info"
	mkdir -p "$ROOT/build"
	local status=0
	"$GODOT_BIN" --headless --path "$ROOT/godot" --export-debug "SeeSaw Quest" "$ROOT/build/seesaw-quest.apk" || status=$?
	rm -f "$info" "$info.uid"
	if [[ $status -ne 0 || ! -f "$ROOT/build/seesaw-quest.apk" ]]; then
		echo "Export failed (Godot at $GODOT_BIN; set GODOT=<path> if it is elsewhere)." >&2
		exit 1
	fi
	echo "build/seesaw-quest.apk: commit $commit, $dirty changed tracked files, sha256 $(sha "$ROOT/build/seesaw-quest.apk")"
	echo "Install it with: tools/quest.sh install"
}

sha() {
	if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

session_start() {
	check >/dev/null
	local dir="$ROOT/reports/lab/$(date +%Y-%m-%d-%H%M)-$1"
	mkdir -p "$dir"
	echo "$dir" > "$CURRENT"
	{
		echo "date: $(date '+%Y-%m-%d %H:%M %Z')"
		echo "machine: $(hostname)"
		echo "checkout: $(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo 'no git (copied files)')"
		echo "headset: $("$ADB" shell getprop ro.product.model | tr -d '\r')"
		echo "headset_os: $("$ADB" shell getprop ro.build.display.id | tr -d '\r') (Android $("$ADB" shell getprop ro.build.version.release | tr -d '\r'))"
		echo "headset_battery: $("$ADB" shell dumpsys battery | tr -d '\r' | awk -F': ' '/ level:/ {print $2 "%"}')"
		echo "app: $("$ADB" shell dumpsys package "$PACKAGE" | tr -d '\r' | grep -m1 -oE 'versionName=[^ ]+') installed $("$ADB" shell dumpsys package "$PACKAGE" | tr -d '\r' | grep -m1 -oE 'lastUpdateTime=[^ ]+ [^ ]+' | cut -d= -f2)"
		echo "connection: USB cable, adb reverse tcp:8765"
		if command -v nvidia-smi >/dev/null; then
			echo "gpu: $(nvidia-smi --query-gpu=name,driver_version,memory.total --format=csv,noheader)"
		fi
	} > "$dir/session.txt"
	# Older runs' logs go to old-logs/ and off the headset, so the session's logs hold only this session.
	"$0" pull-logs "$dir/old-logs" >/dev/null 2>&1 || true
	"$ADB" shell "run-as $PACKAGE sh -c 'rm -f files/logs/*'" >/dev/null 2>&1 || true
	connect >/dev/null
	"$ADB" shell am force-stop "$PACKAGE"
	"$ADB" shell monkey -p "$PACKAGE" -c android.intent.category.LAUNCHER 1 >/dev/null
	echo "Restarted $PACKAGE with an empty log."
	cat "$dir/session.txt"
	echo
	echo "Session folder: $dir"
	echo "Start the sidecar in another terminal, logging into it (real models; on jessica first: . /local/mucandy/seesaw/env.sh):"
	echo "  cd $ROOT/sidecar && python server.py 2>&1 | tee $dir/sidecar.log"
	echo "For the slow-backend step (A10), stop it and run instead:"
	echo "  cd $ROOT/sidecar && python server.py --mock --delay-ms 3000 2>&1 | tee $dir/sidecar-mock.log"
}

session_end() {
	check >/dev/null
	if [[ ! -f "$CURRENT" ]]; then
		echo "No session started: run tools/quest.sh session-start first." >&2
		exit 1
	fi
	local dir
	dir="$(cat "$CURRENT")"
	"$0" pull-logs "$dir"
	if curl -s --max-time 3 http://127.0.0.1:8765/health > "$dir/health.json" 2>/dev/null; then
		echo "sidecar health: $(cat "$dir/health.json")"
	else
		rm -f "$dir/health.json"
	fi
	local python="python3"
	[[ -x "$ROOT/sidecar/.venv/bin/python" ]] && python="$ROOT/sidecar/.venv/bin/python"
	"$python" "$ROOT/sidecar/tools/summarize_session.py" "$dir" --output "$dir/summary.md"
	echo "Summary: $dir/summary.md"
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
	build)
		build
		;;
	session-start)
		session_start "${2:-lab}"
		;;
	session-end)
		session_end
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
		sed -n '2,30p' "$0"
		exit 2
		;;
esac
