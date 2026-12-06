///|
/// User input decoded from terminal bytes.
///
/// Unsupported, malformed, invalid UTF-8, or unclosed sequences are preserved
/// as `Unknown` bytes instead of becoming decoder errors.
#derive(Eq, Debug, Hash)
#non_exhaustive
pub(all) enum InputEvent {
  Key(KeyEvent)
  Mouse(MouseEvent)
  Paste(String)
  FocusIn
  FocusOut
  Unknown(Bytes)
}

///|
/// Decoded key event.
///
/// `text` is decoded terminal text when present. It is not a grapheme, display
/// width, or cursor-motion contract.
///
/// `shifted_code` and `base_code` are available when kitty keyboard protocol
/// alternate key reports are enabled. `shifted_code` is the shifted key in the
/// active layout; `base_code` is the key in a standard PC-101 layout.
#derive(Eq, Debug, Hash)
pub struct KeyEvent {
  code : KeyCode
  modifiers : KeyModifiers
  kind : KeyEventKind
  state : KeyEventState
  text : String?
  shifted_code : KeyCode?
  base_code : KeyCode?
}

///|
/// Construct a key event.
#alias(new, deprecated="Use KeyEvent::KeyEvent instead")
pub fn KeyEvent::KeyEvent(
  code : KeyCode,
  modifiers~ : KeyModifiers = KeyModifiers(),
  text? : String,
  kind~ : KeyEventKind = Press,
  state~ : KeyEventState = KeyEventState(),
  shifted_code? : KeyCode,
  base_code? : KeyCode,
) -> KeyEvent {
  { code, modifiers, kind, state, text, shifted_code, base_code, }
}

///|
/// Keyboard event action.
#derive(Eq, Debug, Hash)
pub(all) enum KeyEventKind {
  Press
  Repeat
  Release
}

///|
/// Logical key code decoded from terminal input.
#derive(Eq, Debug, Hash)
pub(all) enum KeyCode {
  Char(Char)
  Text
  Enter
  Tab
  Backspace
  Delete
  Escape
  Up
  Down
  Left
  Right
  Home
  End
  PageUp
  PageDown
  Insert
  F1
  F2
  F3
  F4
  F5
  F6
  F7
  F8
  F9
  F10
  F11
  F12
  F13
  F14
  F15
  F16
  F17
  F18
  F19
  F20
  F21
  F22
  F23
  F24
  F25
  F26
  F27
  F28
  F29
  F30
  F31
  F32
  F33
  F34
  F35
  CapsLock
  ScrollLock
  NumLock
  PrintScreen
  Pause
  Menu
  KeypadBegin
  Keypad0
  Keypad1
  Keypad2
  Keypad3
  Keypad4
  Keypad5
  Keypad6
  Keypad7
  Keypad8
  Keypad9
  KeypadDecimal
  KeypadDivide
  KeypadMultiply
  KeypadMinus
  KeypadPlus
  KeypadEnter
  KeypadEqual
  KeypadSeparator
  Media(MediaKeyCode)
  Modifier(ModifierKeyCode)
}

///|
/// Media key decoded from kitty keyboard functional key reports.
#derive(Eq, Debug, Hash)
pub(all) enum MediaKeyCode {
  Play
  Pause
  PlayPause
  Reverse
  Stop
  FastForward
  Rewind
  TrackNext
  TrackPrevious
  Record
  LowerVolume
  RaiseVolume
  MuteVolume
}

///|
/// Modifier key decoded from kitty keyboard functional key reports.
#derive(Eq, Debug, Hash)
pub(all) enum ModifierKeyCode {
  LeftShift
  LeftControl
  LeftAlt
  LeftSuper
  LeftHyper
  LeftMeta
  RightShift
  RightControl
  RightAlt
  RightSuper
  RightHyper
  RightMeta
  IsoLevel3Shift
  IsoLevel5Shift
}

///|
/// Set of key modifiers.
///
/// The fields are readable and pattern-matchable outside the package.
/// Construct a set with `KeyModifiers(shift=true, ...)`, which keeps default
/// arguments so adding a modifier later does not break callers.
#derive(Eq, Debug, Hash)
pub struct KeyModifiers {
  shift : Bool
  alt : Bool
  ctrl : Bool
  meta : Bool
  super_ : Bool
  hyper : Bool
}

///|
/// Set of keyboard event state flags.
///
/// The fields are readable and pattern-matchable outside the package.
/// Construct a set with `KeyEventState(keypad=true, ...)`.
#derive(Eq, Debug, Hash)
pub struct KeyEventState {
  keypad : Bool
  caps_lock : Bool
  num_lock : Bool
}

///|
/// Construct a modifier set.
#alias(new, deprecated="Use KeyModifiers::KeyModifiers instead")
pub fn KeyModifiers::KeyModifiers(
  shift~ : Bool = false,
  alt~ : Bool = false,
  ctrl~ : Bool = false,
  meta~ : Bool = false,
  super_~ : Bool = false,
  hyper~ : Bool = false,
) -> KeyModifiers {
  { shift, alt, ctrl, meta, super_, hyper, }
}

///|
/// Return whether no modifier is set.
pub fn KeyModifiers::is_empty(self : KeyModifiers) -> Bool {
  !self.shift &&
  !self.alt &&
  !self.ctrl &&
  !self.meta &&
  !self.super_ &&
  !self.hyper
}

///|
/// Return whether the Shift modifier is set.
pub fn KeyModifiers::shift(self : KeyModifiers) -> Bool {
  self.shift
}

///|
/// Return whether the Alt modifier is set.
pub fn KeyModifiers::alt(self : KeyModifiers) -> Bool {
  self.alt
}

///|
/// Return whether the Ctrl modifier is set.
pub fn KeyModifiers::ctrl(self : KeyModifiers) -> Bool {
  self.ctrl
}

///|
/// Return whether the Meta modifier is set.
pub fn KeyModifiers::meta(self : KeyModifiers) -> Bool {
  self.meta
}

///|
/// Return whether the Super modifier is set.
pub fn KeyModifiers::super_(self : KeyModifiers) -> Bool {
  self.super_
}

///|
/// Return whether the Hyper modifier is set.
pub fn KeyModifiers::hyper(self : KeyModifiers) -> Bool {
  self.hyper
}

///|
/// Construct a keyboard event state set.
#alias(new, deprecated="Use KeyEventState::KeyEventState instead")
pub fn KeyEventState::KeyEventState(
  keypad~ : Bool = false,
  caps_lock~ : Bool = false,
  num_lock~ : Bool = false,
) -> KeyEventState {
  { keypad, caps_lock, num_lock, }
}

///|
/// Return whether the event originated from the keypad.
pub fn KeyEventState::keypad(self : KeyEventState) -> Bool {
  self.keypad
}

///|
/// Return whether Caps Lock was active for the key event.
pub fn KeyEventState::caps_lock(self : KeyEventState) -> Bool {
  self.caps_lock
}

///|
/// Return whether Num Lock was active for the key event.
pub fn KeyEventState::num_lock(self : KeyEventState) -> Bool {
  self.num_lock
}

///|
/// Decoded mouse event.
///
/// Rows and columns are 1-based terminal cell coordinates.
#derive(Eq, Debug, Hash)
pub struct MouseEvent {
  kind : MouseEventKind
  row : Int32
  col : Int32
  modifiers : KeyModifiers
}

///|
/// Construct a mouse event with optional key modifiers.
#alias(new, deprecated="Use MouseEvent::MouseEvent instead")
pub fn MouseEvent::MouseEvent(
  kind : MouseEventKind,
  row : Int32,
  col : Int32,
  modifiers~ : KeyModifiers = KeyModifiers(),
) -> MouseEvent {
  { kind, row, col, modifiers, }
}

///|
/// Mouse input action decoded from an SGR mouse report.
#derive(Eq, Debug, Hash)
pub(all) enum MouseEventKind {
  Press(MouseButton)
  Release(MouseButton)
  Drag(MouseButton)
  Move
  Scroll(MouseScroll)
}

///|
/// Supported mouse buttons.
#derive(Eq, Debug, Hash)
pub(all) enum MouseButton {
  Left
  Middle
  Right
}

///|
/// Supported mouse scroll directions.
#derive(Eq, Debug, Hash)
pub(all) enum MouseScroll {
  Up
  Down
  Left
  Right
}
