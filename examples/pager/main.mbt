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
  let events = @async.Queue(kind=DiscardOldest(64))
  pager.refill()
  pager.redraw()
  @async.with_task_group <| g => {
    g.spawn_bg() <| () => {
      for ;; {
        guard pager.tty.read_event() is Some(event) else {
          g.return_immediately()
          break
        }
        events.put(event)
      }
    }
    g.spawn_bg() <| () => {
      for ;; {
        for event = Some(events.get())
            event is Some(event)
            event = events.try_get() {
          match event {
            Input(Key({ code: Char('q'), modifiers, .. })) if modifiers ==
              @input.KeyModifiers() => g.return_immediately()
            Input(Key({ code: Char('c'), modifiers, .. })) if modifiers.ctrl() =>
              g.return_immediately()
            Input(Key({ code: Char('j'), .. }))
            | Input(Mouse({ kind: Scroll(Down), .. })) => pager.move_down(1)
            Input(Key({ code: Char('k'), .. }))
            | Input(Mouse({ kind: Scroll(Up), .. })) => pager.move_up(1)
            Input(_) => ()
            Resize(size) => {
              pager.set_window_size(size)
              pager.refill()
            }
          }
        }
        pager.redraw()
        pager.shrink()
      }
    }
  }
}
