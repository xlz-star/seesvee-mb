// 交互用例改编自 dctanner/seesvee 8df3c06f 的 src/ui_tests.rs。
// Copyright (c) 2026 Damien Tanner，MIT，见 ../LICENSE。

///|
priv struct Rig {
  app : @ui.App
  window : @ui.Window
  editor : @ui.Entity[Editor]
  time : Ref[Double]
}

///|
let people = b"name,age,city\nann,30,Oslo\nbob,25,Rome\ncat,41,Oslo\ndan,19,Berlin\n"

///|
fn rig(
  data~ : Bytes = people,
  path? : String,
  answer~ : (String) -> Answer = _ => Cancel,
) -> Rig {
  let app = @ui.App::new()
  let time = Ref(1000.0)
  app.set_clock(() => time.val)
  app.text_system().load_system_fonts() |> ignore
  let window = @ui.Window::new(app)
  let editor = install(window, app, path, _ => None, answer)
  if path is None {
    editor.update(app, (self, cx) => {
      self.load(@csv.parse(data), None, window, cx)
    })
  }
  let rig : Rig = { app, window, editor, time, }
  rig.draw()
  rig
}

///|
fn Rig::draw(self : Rig) -> Unit {
  for _ in 0..<3 {
    self.window.render_root(1120.0, 720.0, 1.0) |> ignore
  }
}

///|
fn Rig::state(self : Rig) -> Editor {
  self.editor.read(self.app)
}

///|
fn Rig::box(self : Rig, r : Int32, ix : Int32) -> @scene.Bounds {
  self.state().table.read(self.app).cell_bounds(r, ix, self.app).unwrap()
}

///|
fn Rig::header(self : Rig, ix : Int32) -> @ui.Point {
  let box = self.box(0, ix)
  { x: box.x + 14.0, y: box.y - 15.0, }
}

///|
fn Rig::click(
  self : Rig,
  position : @ui.Point,
  button~ : @ui.MouseButton = Left,
  gap~ : Double = 1000.0,
) -> Unit {
  self.time.val += gap
  let modifiers = @ui.Modifiers::none()
  self.window.dispatch_mouse_event(Move({ position, modifiers, }))
  self.window.dispatch_mouse_event(Down({ position, button, modifiers, }))
  self.draw()
  self.window.dispatch_mouse_event(Up({ position, button, modifiers, }))
  self.draw()
}

///|
fn Rig::drag(self : Rig, a : @ui.Point, b : @ui.Point) -> Unit {
  self.time.val += 1000.0
  let modifiers = @ui.Modifiers::none()
  self.window.dispatch_mouse_event(Move({ position: a, modifiers, }))
  self.window.dispatch_mouse_event(
    Down({ position: a, button: Left, modifiers, }),
  )
  self.draw()
  for i in 1..<=6 {
    let t = Float::from_int(i) / 6.0
    self.window.dispatch_mouse_event(
      Move({
        position: { x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t, },
        modifiers,
      }),
    )
    self.draw()
  }
  self.window.dispatch_mouse_event(
    Up({ position: b, button: Left, modifiers, }),
  )
  self.draw()
}

///|
fn Rig::key(self : Rig, name : String) -> Unit {
  let stroke = @ui.Keystroke::parse(name)
  let keystroke = if name.length() == 1 {
    { ..stroke, key_char: Some(name), }
  } else {
    stroke
  }
  self.window.dispatch_key_down({ keystroke, is_held: false, }) |> ignore
  self.draw()
}

///|
fn Rig::column(self : Rig, c : Int32) -> Array[String] {
  let doc = self.state().grid.doc
  Array::makei(doc.row_count(), r => doc.cell(r, c))
}

///|
test "click a header to cycle sort, including file order" {
  let rig = rig()
  let age = rig.header(2)
  for
    values in [
      ["19", "25", "30", "41"],
      ["41", "30", "25", "19"],
      ["30", "25", "41", "19"],
    ] {
    rig.click(age)
    assert_eq(rig.column(1), values)
  }
}

///|
test "double click edits in place, enter moves and undo restores the field" {
  let rig = rig()
  let b = rig.box(1, 1)
  let p : @ui.Point = { x: b.x + 12.0, y: b.y + 10.0, }
  rig.click(p)
  rig.click(p, gap=80.0)
  assert_true(rig.state().grid.edit is Some({ row: Some(1), col: 0, .. }))
  rig.window.dispatch_ime_commit("!")
  rig.key("enter")
  assert_eq(rig.column(0)[1], "bob!")
  assert_true(rig.state().grid.selection is Some({ row: 2, col: 0, .. }))
  rig.key("cmd-z")
  assert_eq(rig.column(0)[1], "bob")
  rig.key("cmd-shift-z")
  assert_eq(rig.column(0)[1], "bob!")
}

///|
test "type to replace, tab to commit, escape cancels, option-enter inserts line break" {
  let rig = rig()
  for key in ["down", "right", "9", "9", "tab", "x", "escape"] {
    rig.key(key)
  }
  assert_eq(rig.column(1)[1], "99")
  assert_eq(rig.column(2)[1], "Rome")
  for key in ["f2", "alt-enter"] {
    rig.key(key)
  }
  rig.window.dispatch_ime_commit("北京")
  rig.key("shift-enter")
  assert_eq(rig.column(2)[1], "Rome\n北京")
  assert_true(rig.state().grid.selection is Some({ row: 0, col: 2, .. }))
}

///|
test "range copy and paste start from the anchor, delete, undo and fill" {
  let rig = rig()
  for key in ["shift-down", "shift-right", "cmd-c"] {
    rig.key(key)
  }
  assert_eq(rig.app.read_clipboard(), Some("ann\t30\nbob\t25\n"))
  for key in ["down", "down", "cmd-v"] {
    rig.key(key)
  }
  assert_eq(rig.column(0), ["ann", "bob", "ann", "bob"])
  rig.key("backspace")
  assert_eq(rig.column(1), ["30", "25", "", ""])
  rig.key("cmd-z")
  assert_eq(rig.column(1), ["30", "25", "30", "25"])
  rig.app.write_clipboard("one")
  rig.key("cmd-v")
  assert_eq(rig.column(0), ["ann", "bob", "one", "one"])
  assert_eq(rig.column(1), ["30", "25", "one", "one"])
}

///|
test "dragging selected cells copies only the rectangle" {
  let rig = rig()
  let a = rig.box(1, 1)
  let b = rig.box(3, 2)
  rig.drag({ x: a.x + 10.0, y: a.y + 12.0, }, { x: b.x + 20.0, y: b.y + 12.0, })
  rig.key("cmd-c")
  assert_eq(rig.app.read_clipboard(), Some("bob\t25\ncat\t41\ndan\t19\n"))
}

///|
test "row drag moves to the gap below the third row" {
  let rig = rig()
  let a = rig.box(0, 0)
  rig.drag({ x: a.x + 10.0, y: a.y + 10.0, }, {
    x: a.x + 10.0,
    y: rig.box(2, 0).bottom() - 3.0,
  })
  assert_eq(rig.column(0), ["bob", "cat", "ann", "dan"])
  rig.key("cmd-z")
  assert_eq(rig.column(0), ["ann", "bob", "cat", "dan"])
}

///|
test "column drag preserves header and content association" {
  let rig = rig()
  let p = rig.header(1)
  rig.drag(p, { x: rig.box(0, 3).right() - 10.0, y: p.y, })
  let doc = rig.state().grid.doc
  assert_eq(Array::makei(3, c => doc.header(c)), ["age", "city", "name"])
  assert_eq(rig.column(2), ["ann", "bob", "cat", "dan"])
}

///|
test "double clicking a resized border refits the contents" {
  let rig = rig()
  let b = rig.box(0, 1)
  let edge : @ui.Point = { x: b.right() - 1.0, y: b.y - 15.0, }
  rig.drag(edge, { ..edge, x: edge.x + 140.0, })
  let wide = rig.box(0, 1)
  assert_true(wide.width > b.width + 100.0)
  let end = { ..edge, x: wide.right() - 1.0, }
  rig.click(end)
  rig.click(end, gap=80.0)
  assert_true(rig.box(0, 1).width < wide.width - 80.0)
}

///|
test "right click header and row actions change only the requested axis" {
  let rig = rig()
  rig.click(rig.header(2), button=Right)
  guard rig.state().popup is Some(Menu(_, _, items, Some(1))) else {
    fail("missing column menu")
  }
  guard items.iter().find_first(pair => pair.1 is DeleteColumns)
    is Some((_, remove)) else {
    fail("missing deletion")
  }
  rig.editor.update(rig.app, (editor, cx) => editor.run(remove, rig.window, cx))
  rig.draw()
  assert_eq(rig.state().grid.doc.header(1), "city")
  let b = rig.box(1, 0)
  rig.click({ x: b.x + 10.0, y: b.y + 10.0, }, button=Right)
  guard rig.state().popup is Some(Menu(_, _, actions, _)) else {
    fail("missing row menu")
  }
  guard actions.iter().find_first(pair => pair.1 is InsertRow(false))
    is Some((_, insert)) else {
    fail("missing insertion")
  }
  rig.editor.update(rig.app, (editor, cx) => editor.run(insert, rig.window, cx))
  assert_eq(rig.column(0), ["ann", "", "bob", "cat", "dan"])
}

///|
test "malformed rows open their problem list and remain addressable after sorting" {
  let rig = rig(data=b"a,b\n1,2\n3\n4,\"x\n")
  assert_true(rig.state().problems)
  assert_eq(rig.state().issue_count, 2)
  assert_eq(rig.state().grid.invalid.length(), 2)
  rig.click(rig.header(1))
  rig.click(rig.header(1))
  rig.editor.update(rig.app, (editor, cx) => editor.run(Jump(1), rig.window, cx))
  assert_true(rig.state().grid.selection is Some({ row: 0, col: 1, .. }))
}

///|
test "filter search and visible-only replacement require confirmation before overwriting" {
  let path = "seesvee-test-\{@env.now()}.csv"
  @fs.write_file(path, people[:], create_mode=CreateNew)
  defer (@fs.remove_file(path) catch { _ => () })
  let allow = Ref(false)
  let rig = rig(path~, answer=_ => if allow.val { Yes } else { Cancel })
  let b = rig.box(0, 3)
  rig.click({ x: b.right() - 17.0, y: b.y - 15.0, })
  assert_true(rig.state().popup is Some(Filter(_)))
  rig.window.dispatch_ime_commit("osl")
  rig.draw()
  rig.key("enter")
  assert_eq(rig.column(0), ["ann", "cat"])
  rig.key("cmd-s")
  assert_eq(@fs.read_file(path), people)
  allow.val = true
  rig.key("cmd-s")
  assert_eq(@fs.read_file(path), b"name,age,city\nann,30,Oslo\ncat,41,Oslo\n")
  assert_eq(rig.state().grid.doc.total_row_count(), 2)
}

///|
test "cancel close and a failed save both keep the edited document open" {
  let path = "seesvee-close-\{@env.now()}.csv"
  @fs.write_file(path, people[:], create_mode=CreateNew)
  defer (@fs.remove_file(path) catch { _ => () })
  let tmp = path + ".seesvee-tmp"
  @fs.write_file(tmp, b"reserved", create_mode=CreateNew)
  defer (@fs.remove_file(tmp) catch { _ => () })
  let reply : Ref[Answer] = Ref(Cancel)
  let rig = rig(path~, answer=_ => reply.val)
  rig.key("x")
  assert_false(rig.window.can_close())
  reply.val = Yes
  assert_false(rig.window.can_close())
  assert_eq(@fs.read_file(path), people)
  assert_eq(@fs.read_file(tmp), b"reserved")
  assert_true(rig.state().grid.doc.is_dirty())
  reply.val = No
  assert_true(rig.window.can_close())
}

///|
test "系统组字从选中格开始，取消不修改原值，提交后继续编辑" {
  let rig = rig()
  rig.key("right")
  rig.window.dispatch_ime_preedit("san", Some((3, 3)))
  rig.draw()
  assert_eq((rig.window.active_input_handler().unwrap().text)(), "san")
  assert_eq(rig.window.ime_cursor_bounds().unwrap().x, rig.box(0, 2).x)
  rig.window.dispatch_ime_preedit("", None)
  rig.draw()
  assert_eq(rig.column(1)[0], "30")
  assert_false(rig.state().grid.doc.is_dirty())
  rig.window.dispatch_ime_preedit("san", None)
  rig.window.dispatch_ime_commit("三")
  rig.draw()
  rig.window.dispatch_ime_commit("十")
  rig.key("enter")
  assert_eq(rig.column(1)[0], "三十")
  rig.key("cmd-z")
  assert_eq(rig.column(1)[0], "30")
}

///|
test "changing system appearance keeps both inline and filter text legible" {
  let rig = rig()
  rig.key("f2")
  let field = rig.state().grid.edit.unwrap().input
  let old_color = field.read(rig.app).style().text_color
  rig.window.set_appearance(Dark)
  rig.draw()
  assert_true(field.read(rig.app).style().text_color != old_color)
  assert_eq(field.read(rig.app).text(), "ann")
  assert_eq(rig.state().search.read(rig.app).style().text_color, Some(ink()))
  assert_eq(@kit.Theme::global().colors.table, paper())
  rig.window.set_appearance(Light)
  assert_true(field.read(rig.app).style().text_color == old_color)
}
