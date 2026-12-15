# Experimental manual input-source switch (macOS)

This is a development-only opt-in, not a released feature. The integrated companion now provides a persistent layout checkbox and source ID fields; see [current build guide](personal-build.md). Restart the worker after changing them. The environment variables below remain an explicit development override. The normal Espanso
keyboard monitor and expansion engine are unchanged. The additional monitor
is listen-only; it observes modifier flags and cancellation events, not typed
characters, and never intercepts shortcuts. It calls TISSelectInputSource only
after the isolated chord recognizer returns true.

Set both environment variables in the environment of the **worker process**:
`ESPANSO_MANUAL_LAYOUT_EN` and `ESPANSO_MANUAL_LAYOUT_RU`. Use the exact IDs
of your two already enabled keyboard input sources. For example, ABC often has
ID `com.apple.keylayout.ABC`, and Russian may have ID
`com.apple.keylayout.Russian`. Verify on the target Mac rather than assuming
these IDs. A launch service might not inherit shell environment variables;
foreground worker testing is recommended before configuring any service.
If either value is absent or both are identical, the feature is disabled.

Only Shift + Command alone, both released within two seconds, can toggle the
two configured sources. The current source must match one of them. A third
source is never selected, enabled or changed automatically. A third key, mouse
click, scroll, conflicting modifier, app switch, missing/disabled event tap,
secure input or process-generated modifier event cancels the candidate.
If the monitor cannot be created, standard Espanso still works.

## Validation still required on a real Mac

- Confirm Accessibility/Input Monitoring permissions and event tap delivery,
  especially the source PID of hardware modifier events on the target keyboard.
- Confirm configured IDs, actual TIS selection, both chord orders and both sides
  of the keyboard; preserve Cmd+Shift+S and system shortcuts.
- Confirm no toggle in secure input, across focus changes, or after missed events,
  sleep/wake or permission loss. Check Edge, Teams and native apps.
- Confirm normal text expansion is unaffected. Disable the feature by removing
  the variables and restarting the worker.
- Native compilation and runtime tests are not yet completed. The settings UI is implemented but unverified; arbitrary configurable modifier pairs are deferred. Do not enable by default.

## Portable chord test
From the repository root:
```sh
c++ -std=c++14 -Wall -Wextra -Werror espanso-detect/src/mac/layout_chord_test.cpp -o /tmp/espanso-layout-chord-test
/tmp/espanso-layout-chord-test
```

Verified in a Linux environment: the exact repository blobs for the standalone chord recognizer and tests were compiled with GCC and Clang using C++14, -Wall -Wextra -Werror. All 13 scenarios passed with both compilers. This does not verify the native macOS monitor or TIS calls.
