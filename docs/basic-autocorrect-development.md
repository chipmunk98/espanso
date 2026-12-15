# Basic autocorrection — initial module snapshot

The integrated text rules, grammar client and UI were added subsequently; see [current build guide](personal-build.md). The notes below describe the original isolated module.

The first pure Rust correction module is implemented in espanso-engine/src/autocorrect.rs.
It has no new dependencies and does not read keyboard events, write text, or run a service.

- Explicit English/Russian language selection (not keyboard switching).
- Standalone I and common contractions; preserve existing casing and apostrophe style.
- Sentence-initial capitalisation only when the caller knows the position or uses the conservative boundary hint.
- cant/wont only after a subject pronoun; ambiguous forms such as ill, were, its and id remain unchanged.
- Skip compound tokens, links, email addresses, numerals, acronyms and mixed-case identifiers.
- No automatic correction of names or brands until the custom rules module.
- No general spelling, punctuation insertion or grammar analysis yet.
- The caller must verify an editable natural-language field and full token boundaries; the module is not a security filter and cannot classify code made of plain words.

Targeted test (from repo root):
    cargo test -p espanso-engine --lib autocorrect::tests

Dependency-free alternative:
    rustc --edition=2021 --test espanso-engine/src/autocorrect.rs -o /tmp/espanso-autocorrect-tests
    /tmp/espanso-autocorrect-tests

Six unit tests with multiple cases are included. Rust compiler is not available in the current editing environment, so execution and rustfmt are pending. No claim of passing tests is made. Full CI and native macOS testing are pending. No live integration or default behaviour changes in this commit.
