///|
priv enum Command {
  Up(Int32)
  Down(Int32)
  Left(Int32)
  Right(Int32)
  LineStart
  LineEnd
  Quit
  Top
  Bottom
  Goto(Int32)
  PageUp(Int32)
  PageDown(Int32)
  HalfPageUp(Int32)
  HalfPageDown(Int32)
  Resize(@tty.WindowSize)
}

///|
fn Command::parse(self : Command, keys : Array[Key]) -> Command {
  if keys.is_empty() {
    return self
  }
  let mut n = 0
  for key in keys {
    guard key.code is Char(c) && c >= '0' && c <= '9' else { return self }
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
    Left(_) => Left(n)
    Right(_) => Right(n)
    PageUp(_) => PageUp(n)
    PageDown(_) => PageDown(n)
    Bottom => Goto(n)
    self => self
  }
}

///|
#derive(Eq, Hash)
priv struct Key {
  code : @input.KeyCode
  ctrl : Bool
}

///|
fn Key::Key(code : @input.KeyCode, ctrl~ : Bool = false) -> Key {
  { code, ctrl, }
}

///|
fn Key::parse(key : @input.KeyEvent) -> Key {
  { code: key.code, ctrl: key.modifiers.ctrl(), }
}

///|
priv enum KeyBindings {
  Continue(Map[Key, KeyBindings])
  Command(Command)
}

///|
priv struct Dispatcher {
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
      Input(Key(key_event)) => {
        let key = Key::parse(key_event)
        if self.pending.get(key) is Some(binding) {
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
      }
      Input(Mouse({ kind: Scroll(Up), .. })) => commands.push(Up(1))
      Input(Mouse({ kind: Scroll(Down), .. })) => commands.push(Down(1))
      Input(Mouse({ kind: Scroll(Left), .. })) => commands.push(Left(1))
      Input(Mouse({ kind: Scroll(Right), .. })) => commands.push(Right(1))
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
  let count_binding = Continue(Map([]))
  guard! count_binding is Continue(count_map)
  for i in 0..<=9 {
    let key = Key(Char(('0'.to_int() + i).unsafe_to_char()))
    count_map[key] = count_binding
  }
  let countable : Map[Key, Command] = Map <| [
    (Key(Char('j')), Down(1)),
    (Key(Down), Down(1)),
    (Key(Char('k')), Up(1)),
    (Key(Up), Up(1)),
    (Key(Char('h')), Left(1)),
    (Key(Left), Left(1)),
    (Key(Char('l')), Right(1)),
    (Key(Right), Right(1)),
    (Key(Char('G')), Bottom),
    (Key(Char('u'), ctrl=true), HalfPageUp(1)),
    (Key(Char('b'), ctrl=true), PageUp(1)),
    (Key(PageUp), PageUp(1)),
    (Key(Char('d'), ctrl=true), HalfPageDown(1)),
    (Key(Char('f'), ctrl=true), PageDown(1)),
    (Key(PageDown), PageDown(1)),
  ]
  let root_map : Map[Key, KeyBindings] = Map([])
  for i in 1..<=9 {
    let key = Key(Char(('0'.to_int() + i).unsafe_to_char()))
    root_map[key] = count_binding
  }
  for key, cmd in countable {
    count_map[key] = Command(cmd)
    root_map[key] = Command(cmd)
  }
  root_map[Key(Char('0'))] = Command(LineStart)
  root_map[Key(Home)] = Command(LineStart)
  root_map[Key(Char('$'))] = Command(LineEnd)
  root_map[Key(End)] = Command(LineEnd)
  root_map[Key(Char('q'))] = Command(Quit)
  root_map[Key(Char('c'), ctrl=true)] = Command(Quit)
  root_map[Key(Char('g'))] = Continue(Map([(Key(Char('g')), Command(Top))]))
  let dispatcher = Dispatcher(root_map)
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
            Left(k) => pager.move_left(k)
            Right(k) => pager.move_right(k)
            LineStart => pager.goto_line_start()
            LineEnd => pager.goto_line_end()
            PageUp(k) => pager.move_up(k * pager.content.window())
            PageDown(k) => pager.move_down(k * pager.content.window())
            HalfPageUp(k) => pager.move_up(k * pager.content.window() / 2)
            HalfPageDown(k) => pager.move_down(k * pager.content.window() / 2)
            Goto(line) => pager.goto_line((line - 1).to_int64())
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
