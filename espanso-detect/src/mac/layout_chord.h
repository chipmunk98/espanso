// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

namespace espanso {

// Consumes physical modifier snapshots only. No text, OS calls or injection.
class LayoutChord {
 public:
  enum class Event { Modifier, Other, Reset };

  // Returns true once, after a clean Shift+Command chord is fully released.
  bool observe(Event event, bool shift, bool command, bool conflicting) {
    const bool neutral = !shift && !command && !conflicting;
    const bool both = shift && command;
    if (event == Event::Reset) {
      phase_ = Phase::Blocked;
      return false;
    }
    if (event == Event::Other || conflicting) {
      phase_ = neutral ? Phase::Idle : Phase::Blocked;
      return false;
    }
    switch (phase_) {
      case Phase::Blocked:
        if (neutral) phase_ = Phase::Idle;
        break;
      case Phase::Idle:
        // A direct transition to both is ambiguous (missing events).
        if (both) phase_ = Phase::Blocked;
        else if (!neutral) phase_ = Phase::Tracking;
        break;
      case Phase::Tracking:
        if (both) phase_ = Phase::Armed;
        else if (neutral) phase_ = Phase::Idle;
        break;
      case Phase::Armed:
        if (neutral) {
          // Require a separately observed first release.
          phase_ = Phase::Idle;
        } else if (!both) {
          phase_ = Phase::Releasing;
        }
        break;
      case Phase::Releasing:
        if (neutral) {
          phase_ = Phase::Idle;
          return true;
        }
        if (both) phase_ = Phase::Blocked;
        break;
    }
    return false;
  }

 private:
  enum class Phase { Blocked, Idle, Tracking, Armed, Releasing };
  // Require a neutral snapshot after startup or loss of event continuity.
  Phase phase_ = Phase::Blocked;
};

}  // namespace espanso
