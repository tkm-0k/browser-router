# Browser Router

Open a link from Mail, Messages or another Mac app in the right browser profile. I wanted school links to open in a separate profile without having to pick an account every time.

```text
team.example.org     → Chrome · Profile 1
docs.example.org     → Chrome · Default
example.org          → Safari
```

No profile picker or menu bar item. The app handles links sent to the system default browser. Links opened inside a browser usually stay there.

## Install

macOS 12 or newer, with Xcode Command Line Tools. Build locally for your Mac.

```sh
git clone https://github.com/tkm-0k/browser-router.git
cd browser-router
./build.sh --install
router="/Applications/Browser Router.app/Contents/MacOS/browser-router"
"$router" --profiles
open -e "$("$router" --config)"
```

The installer creates a Safari fallback if there is no configuration. It leaves your default browser alone. Edit `~/Library/Application Support/Browser Router/browser-router.json`. Start with this [example](config.example.json).

```json
{
  "default": { "bundleId": "com.apple.Safari" },
  "expandShortUrls": false,
  "hosts": {
    "*.example.org": { "bundleId": "com.google.Chrome", "profile": "Default" },
    "team.example.org": { "bundleId": "com.google.Chrome", "profile": "Profile 1" }
  }
}
```

Use installed bundle IDs and existing Chromium profile **directory names** from `--profiles`. Omit the profile for Safari or Firefox. The browser controls whether profile arguments are supported. A mistyped directory can create a new profile. Exact hosts win, followed by the most specific wildcard. A wildcard excludes the base domain. Hostnames are case insensitive. Use ASCII or punycode.

## Check before switching

```sh
"$router" --validate
"$router" -check-url https://team.example.org
"$router" -set-default
```

Validation checks the configuration and installed browsers. The URL check prints the launch command. Verify a real link after accepting the macOS prompt. Edit the file at any time. Rules reload for each URL. If registration fails, select Browser Router in System Settings → Desktop & Dock → Default web browser.

## Privacy and removal

Routing is local by default. Enabling `expandShortUrls` contacts recognised shortening services and redirect destinations, including during URL checks. A HEAD request can be followed by GET. Failed lookups open the original link in the fallback browser. Leave this off for sensitive or one-time links. Profile discovery reads names from local Chromium metadata. Avoid sharing output with private URLs or profile names.

Run `"$router" --restore-default` to restore the previous HTTP/HTTPS handlers recorded by `-set-default`. Check the default in System Settings before moving the app to Trash. Remove the settings folder only if you want to discard your rules.

## Development

`./build.sh && ./test.sh` builds and checks routing without changing browser defaults. Set `BROWSER_ROUTER_CONFIG` to test a different JSON file. For updates, quit Browser Router and move the previous app aside before reinstalling. Your configuration stays in Application Support.

[MIT](license)
