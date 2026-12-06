///|
enum Command {
  Up(Int32)
  Down(Int32)
  Quit
  Top
  Bottom
  Resize(@tty.WindowSize)
}

///|
fn Command::parse(self : Command, keys : Array[Key]) -> Command {
  if keys.is_empty() {
    return self
  }
  let mut n = 0
  for key in keys {
    let c = key.code
    guard c >= '0' && c <= '9' else { return self }
    n = if n >= 99_999_999 {
      999_999_999
    } else {
      n * 10 + (c.to_int() - '0'.to_int())
    }
  }
  if n == 0 {
    return self
  }
  match self {
    Up(_) => Up(n)
    Down(_) => Down(n)
    self => self
  }
}

///|
#derive(Debug, Eq, Hash, Compare)
struct Key {
  code : Char
  ctrl : Bool
}

///|
fn Key::Key(code : Char, ctrl~ : Bool = false) -> Key {
  { code, ctrl, }
}

///|
fn Key::parse(key : @input.KeyEvent) -> Key? {
  guard key.code is Char(code) else { return None }
  Some({ code, ctrl: key.modifiers.ctrl(), })
}

///|
enum KeyBindings {
  Continue(Map[Key, KeyBindings])
  Command(Command)
}

///|
struct Dispatcher {
  saved : Map[Key, KeyBindings]
  mut pending : Map[Key, KeyBindings]
  keys : Array[Key]
  mut deadline : Int64?
}

///|
fn Dispatcher::Dispatcher(key_bindings : Map[Key, KeyBindings]) -> Dispatcher {
  { saved: key_bindings, pending: key_bindings, deadline: None, keys: [], }
}

///|
fn Dispatcher::dispatch(
  self : Dispatcher,
  events : Array[@tty.Event],
) -> Array[Command] {
  if self.deadline is Some(deadline) && @async.now() > deadline {
    self.pending = self.saved
    self.keys.clear()
    self.deadline = None
  }
  let commands = []
  for event in events {
    match event {
      Input(Key(key_event)) =>
        if Key::parse(key_event) is Some(key) &&
          self.pending.get(key) is Some(binding) {
          match binding {
            Continue(cont) => {
              self.pending = cont
              self.keys.push(key)
              self.deadline = Some(@async.now() + 1_000)
            }
            Command(command) => {
              commands.push(command.parse(self.keys))
              self.pending = self.saved
              self.keys.clear()
              self.deadline = None
            }
          }
        } else {
          self.pending = self.saved
          self.keys.clear()
          self.deadline = None
        }
      Input(Mouse({ kind: Scroll(Up), .. })) => commands.push(Up(1))
      Input(Mouse({ kind: Scroll(Down), .. })) => commands.push(Down(1))
      Input(_) => ()
      Resize(size) => commands.push(Resize(size))
    }
  }
  commands
}

///|
fn main {
  guard @env.args() is [_, path] else {
    @stdio.stderr.text.write("pager: expect <path>\n")
    @env.exit(1)
  }
  let pager = Pager::open(path)
  defer pager.close()
  defer @async.protect_from_cancel() <| () => {
    pager.tty.disable_mouse()
    pager.tty.leave_alt_screen()
    pager.tty.leave_raw_mode()
  }
  pager.tty.enter_raw_mode()
  pager.tty.enter_alt_screen()
  pager.tty.enable_mouse(Click)
  let evq = @async.Queue(kind=DiscardOldest(64))
  pager.read_next(0) |> ignore()
  pager.redraw()
  let cycle_binding = Continue(Map([]))
  guard! cycle_binding is Continue(cycle_map)
  for i in 0..<=9 {
    let key = Key(('0'.to_int() + i).unsafe_to_char())
    cycle_map[key] = cycle_binding
  }
  cycle_map[Key('j')] = Command(Down(1))
  cycle_map[Key('k')] = Command(Up(1))
  cycle_map[Key('q')] = Command(Quit)
  cycle_map[Key('c', ctrl=true)] = Command(Quit)
  cycle_map[Key('j')] = Command(Down(1))
  cycle_map[Key('k')] = Command(Up(1))
  cycle_map[Key('g')] = Continue(Map([(Key('g'), Command(Top))]))
  cycle_map[Key('G')] = Command(Bottom)
  let dispatcher = Dispatcher(cycle_map)
  @async.with_task_group <| g => {
    g.spawn_bg() <| () => {
      for ;; {
        guard pager.tty.read_event() is Some(event) else {
          g.return_immediately()
          break
        }
        evq.put(event)
      }
    }
    g.spawn_bg() <| () => {
      outer~: for ;; {
        let evs = []
        for ev = Some(evq.get()); ev is Some(ev); ev = evq.try_get() {
          evs.push(ev)
        }
        let cmds = dispatcher.dispatch(evs)
        for cmd in cmds {
          match cmd {
            Quit => {
              g.return_immediately()
              break outer~
            }
            Up(k) => pager.move_up(k)
            Down(k) => pager.move_down(k)
            Top => pager.goto_top()
            Bottom => pager.goto_bottom()
            Resize(size) => {
              pager.set_window_size(size)
              pager.read_next(0) |> ignore()
            }
          }
        }
        pager.redraw()
        pager.shrink()
      }
    }
  }
}
