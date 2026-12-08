#!/usr/bin/env bash
# check-test-simulator.py accepts only a simulator whose screen is the 390 x 844 pt design viewport.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
CHECK="$ROOT/harness/scripts/check-test-simulator.py"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

python3 - "$TMP" <<'PY'
import json, plistlib, sys
from pathlib import Path
tmp = Path(sys.argv[1])
types = {"Small": (1170, 2532), "Big": (1179, 2556)}  # 390 x 844 pt and 393 x 852 pt at 3x
bundles = []
for name, (width, height) in types.items():
    bundle = tmp / f"{name}.simdevicetype/Contents/Resources"
    bundle.mkdir(parents=True)
    (bundle / "profile.plist").write_bytes(plistlib.dumps(
        {"mainScreenWidth": width, "mainScreenHeight": height, "mainScreenScale": 3.0}))
    bundles.append({"identifier": f"type.{name}", "bundlePath": str(tmp / f"{name}.simdevicetype")})
(tmp / "devicetypes.json").write_text(json.dumps({"devicetypes": bundles}))
devices = [{"name": "Narrow", "udid": "AAA", "deviceTypeIdentifier": "type.Small"},
           {"name": "Wide", "udid": "BBB", "deviceTypeIdentifier": "type.Big"},
           {"name": "Mixed", "udid": "CCC", "deviceTypeIdentifier": "type.Small"},
           {"name": "Mixed", "udid": "DDD", "deviceTypeIdentifier": "type.Big"}]
(tmp / "devices.json").write_text(json.dumps({"devices": {"iOS-26": devices}}))
PY
mkdir "$TMP/bin"
cat > "$TMP/bin/xcrun" <<EOS
#!/usr/bin/env bash
case "\$*" in
  "simctl list -j devices available") cat "$TMP/devices.json" ;;
  "simctl list -j devicetypes") cat "$TMP/devicetypes.json" ;;
  *) echo "unexpected: \$*" >&2; exit 2 ;;
esac
EOS
chmod +x "$TMP/bin/xcrun"
run() { PATH="$TMP/bin:$PATH" python3 -I "$CHECK" "$1" 2>&1; }

out="$(run "platform=iOS Simulator,name=Narrow")" || fail "390 pt simulator by name rejected: $out"
out="$(run "platform=iOS Simulator,id=AAA")" || fail "390 pt simulator by id rejected: $out"
for destination in "platform=iOS Simulator,name=Wide" "platform=iOS Simulator,id=BBB" "platform=iOS Simulator,name=Mixed"; do
  if out="$(run "$destination")"; then fail "'$destination' accepted"; fi
  grep -q "390 x 844 pt" <<<"$out" || fail "'$destination' gave no size message: $out"
done
grep -q "393 x 852 pt" <<<"$(run "platform=iOS Simulator,name=Wide" || true)" || fail "wrong size not reported"
if out="$(run "platform=iOS Simulator,name=Missing")"; then fail "missing simulator accepted"; fi
grep -q "no available simulator matches" <<<"$out" || fail "missing simulator message: $out"
if out="$(run "platform=macOS")"; then fail "non-simulator destination accepted"; fi
echo "PASS: check-test-simulator accepts only a 390 x 844 pt simulator and names the size, a missing device, or a bad destination."
