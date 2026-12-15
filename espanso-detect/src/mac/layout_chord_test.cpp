// SPDX-License-Identifier: GPL-3.0-or-later
#include "layout_chord.h"
#include <cassert>
#include <initializer_list>
#include <iostream>

using Chord = espanso::LayoutChord;
using Event = Chord::Event;
struct Step {
  Event event;
  bool shift;
  bool command;
  bool conflict = false;
  bool toggle = false;
};
constexpr Event M = Event::Modifier;
constexpr Event O = Event::Other;
constexpr Event R = Event::Reset;

void check(std::initializer_list<Step> steps) {
  Chord chord;
  for (const auto& s : steps) {
    assert(chord.observe(s.event, s.shift, s.command, s.conflict) == s.toggle);
  }
}

int main() {
  check({{M,0,0},{M,1,0},{M,1,1},{M,0,1},{M,0,0,0,1}});
  check({{M,0,0},{M,0,1},{M,1,1},{M,1,0},{M,0,0,0,1}});
  check({{M,0,0},{M,1,0},{M,1,1},{O,1,1},{M,0,1},{M,0,0}});
  check({{M,0,0},{M,0,1},{O,0,1},{M,1,1},{M,0,1},{M,0,0}});
  check({{M,0,0},{M,1,0},{M,1,1},{M,1,1,1},{M,1,1},{M,1,0},{M,0,0}});
  check({{M,0,0},{M,1,0},{M,1,1},{R,1,1},{M,1,0},{M,0,0}});
  check({{M,1,0},{M,1,1},{M,1,0},{M,0,0}});
  check({{M,0,0},{M,1,1},{M,1,0},{M,0,0}});
  check({{M,0,0},{M,1,0},{M,1,1},{M,0,0}});
  check({{M,0,0},{M,1,0},{M,1,1},{M,1,0},{M,1,1},{M,1,0},{M,0,0}});
  check({{M,0,0},{M,1,0},{M,0,0},{M,0,1},{M,0,0}});
  check({{M,0,0},{M,1,0},{M,1,1},{M,1,0},{M,0,0,0,1},{M,0,0},
         {M,0,1},{M,1,1},{M,0,1},{M,0,0,0,1}});
  check({{M,0,0},{M,1,0},{M,1,1},{M,1,0},{O,1,0},{M,0,0}});
  std::cout << "13 layout chord scenarios passed\n";
}
