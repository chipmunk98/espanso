// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#import <AppKit/AppKit.h>
#include <Carbon/Carbon.h>
#include <cstdlib>
#include "layout_chord.h"

namespace espanso {
namespace manual_layout {

static LayoutChord chord;
static CFMachPortRef tap = nullptr;
static CFStringRef english = nullptr;
static CFStringRef russian = nullptr;
static CGEventTimestamp started = 0;
static pid_t foreground_pid = 0;

static bool has(CGEventFlags flags, CGEventFlags mask) {
  return (flags & mask) != 0;
}

static bool conflicting(CGEventFlags flags) {
  return has(flags, kCGEventFlagMaskControl | kCGEventFlagMaskAlternate |
                    kCGEventFlagMaskSecondaryFn);
}

static bool neutral(CGEventFlags flags) {
  return !has(flags, kCGEventFlagMaskShift | kCGEventFlagMaskCommand) &&
         !conflicting(flags);
}

static void reset() {
  chord.observe(LayoutChord::Event::Reset, false, false, false);
  started = 0;
}

static void select_other_source() {
  if (IsSecureEventInputEnabled()) return;
  // Never select while another physical shortcut is still held.
  if (!neutral(CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState))) return;

  TISInputSourceRef current = TISCopyCurrentKeyboardInputSource();
  if (!current) return;
  CFStringRef id = static_cast<CFStringRef>(
      TISGetInputSourceProperty(current, kTISPropertyInputSourceID));
  CFStringRef target = nullptr;
  if (id && CFEqual(id, english)) target = russian;
  else if (id && CFEqual(id, russian)) target = english;
  CFRelease(current);
  // Unrelated input source? Do nothing, even if other sources are enabled.
  if (!target) return;

  const void* keys[] = {kTISPropertyInputSourceID, kTISPropertyInputSourceIsEnabled};
  const void* values[] = {target, kCFBooleanTrue};
  CFDictionaryRef filter = CFDictionaryCreate(
      kCFAllocatorDefault, keys, values, 2,
      &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
  if (!filter) return;
  CFArrayRef sources = TISCreateInputSourceList(filter, false);
  CFRelease(filter);
  if (!sources) return;
  if (CFArrayGetCount(sources) == 1) {
    TISInputSourceRef source = (TISInputSourceRef)CFArrayGetValueAtIndex(sources, 0);
    CFBooleanRef selectable = static_cast<CFBooleanRef>(
        TISGetInputSourceProperty(source, kTISPropertyInputSourceIsSelectCapable));
    if (selectable && CFBooleanGetValue(selectable) &&
        !IsSecureEventInputEnabled()) {
      if (TISSelectInputSource(source) != noErr) {
        NSLog(@"Espanso manual layout switch failed");
      }
    }
  }
  CFRelease(sources);
}

static CGEventRef observe(CGEventTapProxy, CGEventType type, CGEventRef event, void*) {
  if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
    reset();
    if (type == kCGEventTapDisabledByTimeout && tap && !IsSecureEventInputEnabled()) {
      CGEventTapEnable(tap, true);
    }
    return event;
  }
  if (!event || IsSecureEventInputEnabled()) {
    reset();
    return event;
  }
  const CGEventFlags flags = CGEventGetFlags(event);
  const bool shift = has(flags, kCGEventFlagMaskShift);
  const bool command = has(flags, kCGEventFlagMaskCommand);
  const bool conflict = conflicting(flags);
  const bool modifier = type == kCGEventFlagsChanged;
  // Ordinary typing without a chord needs no foreground-app lookup.
  if (!modifier && started == 0 && neutral(flags)) {
    chord.observe(LayoutChord::Event::Other, false, false, false);
    return event;
  }
  @autoreleasepool {
    const pid_t pid = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    if (pid <= 0 || pid != foreground_pid) {
      reset();
      foreground_pid = pid;
      if (neutral(flags)) chord.observe(LayoutChord::Event::Other, false, false, false);
      return event;
    }
  }
  const auto now = CGEventGetTimestamp(event);
  // A missed release or a long-held chord must not cause a delayed switch.
  if (started && (now < started || now - started > 2000000000ULL)) {
    reset();
  }
  bool allowed_modifier = false;
  if (modifier) {
    const auto key = CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
    allowed_modifier = key == kVK_Shift || key == kVK_RightShift ||
                       key == kVK_Command || key == kVK_RightCommand;
    // Reject process-generated modifier events. Real hardware behaviour must
    // be verified on macOS before this experimental feature is enabled widely.
    if (CGEventGetIntegerValueField(event, kCGEventSourceUnixProcessID) != 0) {
      reset();
      return event;
    }
  }
  if (allowed_modifier && !conflict && (shift || command) && !started) started = now;
  const bool toggle = chord.observe(allowed_modifier ? LayoutChord::Event::Modifier
                                                     : LayoutChord::Event::Other,
                                    shift, command, conflict);
  if (neutral(flags)) started = 0;
  if (toggle) select_other_source();
  return event;  // listen-only: never suppress or modify keyboard events
}

static CFStringRef layout_preference(CFStringRef key) {
  CFPropertyListRef value = CFPreferencesCopyAppValue(
      key, CFSTR("com.chipmunk98.espanso.personal"));
  if (!value) return nullptr;
  if (CFGetTypeID(value) != CFStringGetTypeID()) {
    CFRelease(value);
    return nullptr;
  }
  return static_cast<CFStringRef>(value);
}

// Experimental opt-in, explicit input-source IDs, no automatic switching.
static void install() {
  if (tap) return;
  const char* en = std::getenv("ESPANSO_MANUAL_LAYOUT_EN");
  const char* ru = std::getenv("ESPANSO_MANUAL_LAYOUT_RU");
  if (en || ru) {
    if (!en || !*en || !ru || !*ru) return;
    english = CFStringCreateWithCString(kCFAllocatorDefault, en, kCFStringEncodingUTF8);
    russian = CFStringCreateWithCString(kCFAllocatorDefault, ru, kCFStringEncodingUTF8);
  } else {
    const CFStringRef domain = CFSTR("com.chipmunk98.espanso.personal");
    CFPreferencesAppSynchronize(domain);
    Boolean valid = false;
    if (!CFPreferencesGetAppBooleanValue(CFSTR("layoutEnabled"), domain, &valid) || !valid) return;
    english = layout_preference(CFSTR("layoutEnglish"));
    russian = layout_preference(CFSTR("layoutRussian"));
  }
  if (!english || !russian || CFStringGetLength(english) == 0 ||
      CFStringGetLength(russian) == 0 || CFEqual(english, russian)) {
    if (english) CFRelease(english);
    if (russian) CFRelease(russian);
    english = russian = nullptr;
    return;
  }

  const CGEventMask mask = CGEventMaskBit(kCGEventFlagsChanged) |
      CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp) |
      CGEventMaskBit(kCGEventLeftMouseDown) | CGEventMaskBit(kCGEventRightMouseDown) |
      CGEventMaskBit(kCGEventOtherMouseDown) | CGEventMaskBit(kCGEventScrollWheel);
  tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap,
                         kCGEventTapOptionListenOnly, mask, observe, nullptr);
  CFRunLoopSourceRef source = tap ? CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) : nullptr;
  if (!source) {
    if (tap) CFRelease(tap);
    tap = nullptr;
    CFRelease(english);
    CFRelease(russian);
    english = russian = nullptr;
    NSLog(@"Espanso manual layout monitor unavailable (check Input Monitoring permissions)");
    return;
  }
  reset();
  foreground_pid = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
  if (!IsSecureEventInputEnabled() &&
      neutral(CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState))) {
    chord.observe(LayoutChord::Event::Other, false, false, false);
  }
  CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
  CFRelease(source);
  CGEventTapEnable(tap, true);
  // A focus change between keyboard events also invalidates the chord.
  [NSWorkspace.sharedWorkspace.notificationCenter
      addObserverForName:NSWorkspaceDidActivateApplicationNotification
      object:nil queue:NSOperationQueue.mainQueue
      usingBlock:^(NSNotification*) {
        reset();
        foreground_pid = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
        if (!IsSecureEventInputEnabled() &&
            neutral(CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState))) {
          chord.observe(LayoutChord::Event::Other, false, false, false);
        }
      }];
}

}  // namespace manual_layout
}  // namespace espanso
