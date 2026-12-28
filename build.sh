#!/bin/bash
set -eu
cd "$(dirname "$0")"
if [ "$#" -gt 0 ] && { [ "$#" -ne 1 ] || [ "$1" != "--install" ]; }; then
    printf 'Usage: %s [--install]\n' "$0" >&2
    exit 2
fi
if [ -f ../app-install/swift-cache.sh ]; then
    . ../app-install/swift-cache.sh
else
    cache="$PWD/build.noindex/module-cache"
    mkdir -p "$cache"
    export CLANG_MODULE_CACHE_PATH="$cache"
fi
/usr/bin/swift -module-cache-path "$cache" "$PWD/browser-router.swift" -build
destination="$PWD/build.noindex/browser-router.app"
name="Browser Router.app"
if [[ $# -eq 1 ]]; then
    config=$("$destination/Contents/MacOS/browser-router" --config)
    mkdir -p "$(dirname "$config")"
    if [[ ! -e "$config" ]]; then
        if [[ -f browser-router.json ]]; then
            (umask 077; set -C; cat browser-router.json > "$config")
            if ! /usr/bin/plutil -extract expandShortUrls raw "$config" >/dev/null 2>&1; then
                /usr/bin/plutil -insert expandShortUrls -bool YES "$config" -o - | /usr/bin/plutil -convert json -o "$config" -
            fi
        else
            (umask 077; set -C; printf '%s\n' '{"default":{"bundleId":"com.apple.Safari"}}' > "$config")
        fi
    fi
    echo "Settings: $config"
fi
# A checkout can also use the workspace installer when available.
if [[ $# -eq 1 ]]; then
    if [[ -f ../app-install/install-app.sh ]]; then
        ../app-install/install-app.sh "$destination" "$name"
    else
        target="/Applications/$name"
        if [[ -e "$target" || -L "$target" ]]; then
            echo "Move the existing $target aside before installing." >&2
            exit 1
        fi
        ditto "$destination" "$target"
        codesign --verify --deep --strict "$target"
    fi
fi
