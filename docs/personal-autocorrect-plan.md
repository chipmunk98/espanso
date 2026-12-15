# Personal autocorrect fork — product and engineering plan

Status: integrated development code added / native build and verification pending. See [current build guide](personal-build.md). Working branch: personal-autocorrect. Upstream: espanso/espanso. Keep the upstream dev branch intact and preserve GPL licensing and attribution. Product name is undecided.

## Product requirements
- macOS first; preserve all existing Espanso text expansion features and package compatibility. Keep new platform-specific code isolated.
- Manual Russian/English input-source switching with Shift+Command alone, on release. Support configurable bindings and left/right variants; never trigger when another key or conflicting modifier was used. Do not intercept ordinary shortcuts.
- Never automatically switch the input source, repair wrong-layout typing, or remember/restore per-app layouts. Detect text language only to select correction rules (Russian and Australian English).
- Automatic sentence-start capitalisation, standalone English I, unambiguous contractions and spelling, and user-defined canonical spellings (case-sensitive output; configurable input matching). Preserve slang, meaning, wording and existing intentional punctuation. Ambiguous tokens such as cant, ill and were must not be blindly rewritten without context.
- Contextual grammar and commas in both languages, with minimal edits only; evaluate self-hosted LanguageTool first. Optional local model later, not required. No mandatory paid API, cloud service or subscription.
- Local settings UI for add/edit/delete rules, import/export, feature toggles, app exclusions, pause, undo and optional suggestions. User dictionaries and work text must never be committed to the public fork.
- Aim for low CPU, RAM and battery usage; no per-keystroke network or heavy grammar processing. No raw input logging, telemetry, retained text history or remote requests. Use bounded ephemeral context, clear it on invalidation and stop processing in secure input / password fields, unknown targets and excluded apps. Code editors and terminals excluded by default.

## Initial source audit
- `espanso-detect/src/mac/native.mm`: NSEvent global monitor already includes key down/up and flags changed, with Carbon hotkey registration. Existing flags extraction uses an else-if chain; do not assume it captures simultaneous modifiers accurately. Validate and fix narrowly if needed for new feature. Existing raw input bridge is `espanso-detect/src/mac/mod.rs`.
- `espanso/src/cli/worker/engine/funnel/modifier.rs`: modifier state tracking; `espanso-engine/src/event/input.rs` exposes key, status and side. A pure modifier-chord state machine can be unit tested before wiring native input source selection. Evaluate TIS APIs behind `espanso-mac-utils`; do not alter enabled input sources or simulate automatic switching.
- `espanso-engine/src/process/middleware/matcher.rs`: matching pipeline/history and invalidation; worker wiring lives under `espanso/src/cli/worker/engine/`. Use a separate correction module with explicit priority versus original expansions, avoiding recursion from injected events.
- `espanso-engine/src/dispatch/executor/text_inject.rs` selects key/clipboard injection; `espanso-inject/src/mac/` contains native implementation. Existing undo middleware records match compensation/render and uses Backspace; evaluate separate correction undo rather than assuming Cmd+Z works for every app.
- `espanso-config/src/config/` and `espanso-config/src/matches/`: settings and matches. Add schema/config defaults with opt-in experimental features; keep original YAML compatible.
- `espanso-info/src/cocoa/`: active app information; worker secure-input source under `espanso/src/cli/worker/engine/funnel/secure_input.rs`; native secure-input/accessibility utilities already exist in `espanso-mac-utils/src/native.mm`. Respect secure input and never bypass it.
- `espanso-modulo` and `espanso-ui`: existing UI building blocks; evaluate reuse before adding GUI dependencies.

## Milestones
1. 0.1 baseline: native macOS build of untouched upstream, smoke test text expansion, record OS/architecture/toolchain and baseline test status; keep upstream in sync separately.
2. 0.2 manual layout chord: pure state machine, both orders, no extra key, one toggle after release, cancellation on lost state, secure input, app change and conflicting shortcuts; opt-in until tested. Native input source selection only for explicitly configured enabled Russian/English sources.
3. 0.3 basic rules: Unicode-aware token boundaries, safe capitalisation, apostrophes, sentence boundaries (abbreviations, URLs, decimals); pure functions with tests. Avoid changes inside code, URLs and identifiers.
4. 0.4 custom rules: local dictionary/config, exact canonical output, whole-word and phrase rules; explicit precedence over grammar suggestions and conflict handling. No real client names in examples or fixtures.
5. 0.5 grammar backend: benchmark locally hosted LanguageTool with en-AU/ru, validate language detection and offset handling (UTF-16 vs Rust UTF-8); timeouts, bounded requests, minimal high-confidence edits, no automatic punctuation when ambiguous. Start with on-demand testing, then automatic mode.
6. 0.6 safe live correction: debounce on word/sentence boundaries or idle; background grammar checks tagged with edit generation, active app, focused field and original text; discard stale results. Verify target and text immediately before edits. If verification/atomic replacement is unavailable, skip automatic replacement or offer manual correction. Never backspace blindly into an unverified target. Undo and protect clipboard contents.
7. 0.7 settings UI; 0.8 per-app correction profiles (not layout profiles); 0.9 performance and compatibility; 1.0 signed/packaged release where feasible, with update strategy and GPL notices.

## Baseline build (from upstream docs)
Install Rust stable and Xcode command line tools on macOS. Inspect dependencies and existing CI before installation. From repository root:
```sh
cargo build --no-default-features --features modulo,native-tls --release
bash ./scripts/create_bundle.sh
```
Upstream documents bundle output at target/mac/Espanso.app. Verify architecture, prerequisites and actual output locally. Do not run original and modified background services simultaneously; isolate config/service IDs before side-by-side installation.

## Verification and delivery
- Small reviewable commits; targeted unit tests per change, formatting and clippy for affected packages; full workspace checks at integration milestones, record failures honestly. No release or upstream PR without owner review.
- Manual matrix: Edge textareas/contenteditable, Teams chat, Telegram, Outlook, native text editor, password fields, terminal and code editor. Verify focus changes, cursor navigation, selection, paste, undo, accented/Cyrillic text, rapid typing, mixed language, shortcuts such as Cmd+Shift+S, accessibility permission loss and service shutdown.
- No native macOS tests have been run in this initial audit. Build and real typing behaviour must be verified on macOS before enabling new features by default.
