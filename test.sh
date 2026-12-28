#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
bin=build.noindex/browser-router.app/Contents/MacOS/browser-router
export BROWSER_ROUTER_CONFIG="$PWD/config.example.json"
check() { "$bin" -check-url "$1" | grep -F -- "$2" >/dev/null; }
reject() { if "$bin" -check-url "$1" >/dev/null 2>&1; then echo "Unexpected success: $1"; exit 1; fi; }
check https://TEAM.example.org./a "--profile-directory=Profile 1"
check https://www.deep.example.org "--profile-directory=Default"
for host in example.org badexample.org example.org.evil.test bit.ly; do check "https://$host/" com.apple.Safari; done
check file:///tmp/example.html com.apple.Safari
reject 'javascript:alert(1)'
reject 'file://remote/something'
export BROWSER_ROUTER_CONFIG="$PWD/build.noindex/test.json"
for invalid in '{"default":{"bundleId":"local.portable-link"}}' \
    '{"default":{"bundleId":"a","profile":"../home"}}' \
    '{"default":{"bundleId":"a"},"hosts":{"a.*":{"bundleId":"a"}}}' \
    '{"default":{"bundleId":"a"},"expandShortUrls":1}'; do
    echo "$invalid" > "$BROWSER_ROUTER_CONFIG"
    reject https://example.org
done
echo 'PASS exact, wildcard, fallback, disabled expansion, local files and invalid settings'
