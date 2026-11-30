# Source this file to get the app's Xcode names from harness/platform_adapter.py (the single place
# they are defined). Exports IOS_APP_TARGET, IOS_UNIT_TEST_TARGET, IOS_UI_TEST_TARGET,
# IOS_XCODE_PROJECT, and IOS_XCODE_SCHEME; fails loudly if any cannot be read.
_ios_adapter="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/platform_adapter.py"
for _ios_name in APP_TARGET UNIT_TEST_TARGET UI_TEST_TARGET XCODE_PROJECT XCODE_SCHEME; do
  _ios_value="$(python3 "$_ios_adapter" "$_ios_name")" || {
    echo "FAIL: cannot read $_ios_name from $_ios_adapter" >&2
    return 1 2>/dev/null || exit 1
  }
  [ -n "$_ios_value" ] || { echo "FAIL: $_ios_name is empty in $_ios_adapter" >&2; return 1 2>/dev/null || exit 1; }
  export "IOS_$_ios_name=$_ios_value"
done
unset _ios_adapter _ios_name _ios_value
