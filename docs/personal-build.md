# Espanso Personal — integrated development build

This is a personal fork, not an upstream contribution or a stable release.
Development branch: `personal-autocorrect`. Original Espanso functionality and GPL
notices are retained. The development name is temporary.

## What is in this branch

- Original Espanso engine and packages; opt-in native Shift+Command chord with two
  explicitly configured, already enabled keyboard input sources. No automatic
  switching, wrong-layout correction or per-app layout memory.
- Bilingual basic correction, contextual contraction handling, sentence-start
  hints and longest whole-word/phrase custom rules with canonical output.
- Native macOS status-menu companion bundled inside Espanso.app; local settings,
  per-app feature profiles, rule JSON import/export, pause and undo.
- A local LanguageTool client for Russian and Australian English. It accepts
  only comma/space edits and conservative initial-letter casing suggestions;
  numeric commas and explicit dictionary spellings are protected. This is not
  full grammar rewriting, and arbitrary names cannot be recognised reliably.
- Experimental automatic correction after an idle delay; manual commands;
  verified AX text-area edits with stale-result rejection. No cloud LLM.

The UI and correction process are separate from the existing Espanso worker.
They are distributed in one app bundle; the helper launches on opening the
bundle, and can also be opened or quit separately.

## Build and test on your Mac

Install Rust stable and Xcode command line tools first (see upstream build
instructions). Clone the development branch into a new directory:

```sh
git clone --branch personal-autocorrect https://github.com/chipmunk98/espanso.git espanso-personal
cd espanso-personal
bash scripts/test_personal.sh
bash scripts/build_personal_macos.sh --dmg
```

The script attempts a native-architecture development build of the original
Espanso binary, Rust correction helper and Swift companion. Output locations:
`target/mac/Espanso.app` and optionally `target/mac/Espanso-Personal-dev.dmg`.
The script uses local ad-hoc signing, not Developer ID signing or notarisation.
No auto-update service or published release is configured.

The bundle currently retains the original Espanso identity and service paths:
back up your existing Espanso configuration and stop the existing Espanso
service before running this build. Do not install or run both versions together.
Do not replace an existing installation until the tests and smoke checks pass.
Do not bypass macOS Gatekeeper or security prompts.

## Initial setup

1. Open the locally built Espanso.app. The companion's Aa menu should appear.
   If needed, open `Espanso.app/Contents/Helpers/PersonalCorrector.app`.
2. In Aa > Settings, enter explicit allowed application bundle IDs (examples:
   `com.microsoft.edgemac`, `com.microsoft.teams2`; verify installed IDs).
   The default allowlist is empty; no automatic correction is enabled.
3. Add rules in the editor, one per line. Examples using fictional names:

   ```text
   acme => ACME
   acme group => ACME Group
   анна => Анна
   !abc => ABC
   ```

   An optional profile such as `com.microsoft.edgemac=basic,rules,auto` limits
   that app to those globally enabled features; omitted features are disabled.
   Profiles are separated by semicolons. Global automatic/grammar switches
   must also be enabled for those features to run.
4. Request Accessibility permission for the companion; Espanso's own
   permissions are separate. Manually test a supported multiline plain-text
   area with caret at the end using Ctrl+Option+Shift+K. Undo the last verified
   correction with Ctrl+Option+Shift+U within 30 seconds, if text and field
   remain unchanged. Both correction shortcuts are listen-only, so another app
   may also react to them; change/remove them if a conflict is found.
5. Enable automatic correction only after manual testing. It waits for a
   completed word/punctuation and idle time (default 1.2 seconds).
6. To use Shift+Command, check the layout option, enter the exact English and
   Russian input source IDs, and restart the Espanso worker. The IDs in the UI
   are examples, not guaranteed to match your Mac. See manual-layout-development.md.
7. Optional local LanguageTool: install the official standalone distribution
   and Java version required by that distribution. In its directory, run:

   ```sh
   java -cp languagetool-server.jar org.languagetool.server.HTTPServer --port 8081
   ```

   Use loopback only; do not pass --public. Verify the server is yours and
   configured without draft logging or external services before enabling grammar.
   See https://dev.languagetool.org/http-server. The app has no remote fallback.
   If the server is unavailable or suggestions are ambiguous, the basic
   correction can still work.

## Privacy and remaining runtime limits

Settings/rules are stored in ~/Library/Application Support/Espanso Personal/
and layout preferences in the local preferences domain. No actual client or
employee dictionary is included in this public repository. The optional local
grammar server receives the draft over 127.0.0.1; the app does not log draft
contents. Do not add personal dictionaries or sensitive text to Git.

The experimental companion only reads an explicitly allowed foreground
application's editable AXTextArea, not arbitrary global keystrokes or password
fields. It rejects secure input, unknown roles, terminals and common code
editors, limits drafts to 4096 UTF-16 units, and requires settable selected
text/range. It skips multi-line or large changed spans, non-end carets, stale
results and unsupported fields. Many Electron/browser contenteditable fields
may not meet these requirements. Native AX edits are not atomic; focus or
typing races cannot be eliminated entirely, and rich formatting is not
guaranteed to survive. Test with disposable drafts, not real work messages.
Pause/quit immediately if an app behaves unexpectedly.

The Rust rule engine uses conservative whitespace-delimited tokens; it does
not correct every possible contraction, compound, spelling or name. Mixed
language auto grammar is skipped when no language clearly dominates.

## Verification status

- Exact repository blobs of the standalone C++ chord recognizer/tests compiled
  and passed all 13 scenarios with GCC and with Clang on Linux (C++14,
  -Wall -Wextra -Werror).
- Exact repository blobs of Grammar.swift and GrammarTests.swift compiled with
  Swift 6.2.1 in Swift 5 language mode on Linux; all 15 portable grammar
  application/language detection scenarios passed. These are synthetic
  suggestion tests, not a live LanguageTool accuracy test.
- Rust unit tests are included but not yet run in the editing environment:
  no Rust toolchain is installed.
- Native Objective-C++/Swift AppKit compilation, original Espanso build,
  DMG generation/signature verification, actual local LanguageTool server,
  accessibility permissions, input-source selection, Edge/Teams compatibility,
  undo and energy/performance profiling remain unverified on macOS.
- No GitHub Actions run, release, main-branch merge, automatic updates or
  installation has been performed. The optional local LLM remains deferred.
- Keep all experimental features disabled by default until the native build
  and manual matrix pass. Do not call this 1.0 or a ready-to-install release.

## Next validation gate

Run the scripts once on a Mac. Fix compilation errors, then smoke-test normal
Espanso expansions, Shift+Command (including Ctrl/Option/third-key conflicts),
protected fields, rapid typing and focus changes, safe correction/undo in
TextEdit, Edge and Teams, and a real local LanguageTool server. Measure idle and
active CPU/memory before deciding if the polling/process design needs changes.
