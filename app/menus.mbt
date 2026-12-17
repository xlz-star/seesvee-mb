///|
priv enum Popup {
  Menu(Float, Float, Array[(String, Command)], Int32?)
  Filter(FilterPanel)
}

///|
fn row_actions() -> Array[(String, Command)] {
  [
    ("Insert Row Above", InsertRow(false)),
    ("Insert Row Below", InsertRow(true)),
    ("Duplicate Rows", Duplicate),
    ("Delete Rows", DeleteRows),
  ]
}

///|
fn column_actions() -> Array[(String, Command)] {
  [
    ("Sort A → Z", Sort(1)),
    ("Sort Z → A", Sort(-1)),
    ("Clear Sort", Sort(0)),
    ("Filter…", ShowFilter),
    ("Clear Filter", ClearFilter),
    ("Clear All Filters", ClearFilters),
    ("Insert Column Left", InsertColumn(false)),
    ("Insert Column Right", InsertColumn(true)),
    ("Rename Column…", Rename),
    ("Autofit Width", Autofit),
    ("Select Column", SelectColumn),
    ("Delete Columns", DeleteColumns),
  ]
}

///|
fn edit_actions() -> Array[(String, Command)] {
  [("Cut", Cut), ("Copy", Copy), ("Paste", Paste), ("Clear Contents", Clear)]
}

///|
fn Editor::menu_at(
  self : Editor,
  kind : Kind,
  row : Int32,
  col : Int32,
  p : @ui.Point,
  w : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  self.commit(cx)
  self.focus.focus(w)
  self.grid.drag = None
  if !(self.grid.selection is Some(s) && s.kind == kind && s.contains(row, col)) {
    self.grid.select(Some(selection(row, col, kind~)))
  }
  let actions = match kind {
    Rows => row_actions()
    Columns => column_actions()
    Cells =>
      edit_actions() +
      [
        ("Filter by This Value", FilterValue),
        ("Sort A → Z", Sort(1)),
        ("Sort Z → A", Sort(-1)),
      ] +
      row_actions() +
      [("Delete Columns", DeleteColumns)]
  }
  self.popup = Some(Menu(p.x, p.y, actions, Some(col)))
  self.table.notify(cx.app())
  cx.notify()
}

///|
fn Editor::bar_menu(
  _self : Editor,
  title : String,
  cx : @ui.Context[Editor],
) -> @ui.Div {
  @ui.div()
  .id(title)
  .px(8.0)
  .h(24.0)
  .flex_none()
  .flex_row()
  .items_center()
  .cursor_pointer()
  .rounded(4.0)
  .hover(s => s.bg(highlight()))
  .child(title)
  .on_click(
    cx.listener((editor, e, w, cx) => {
      editor.commit(cx)
      editor.focus.focus(w)
      let items : Array[(String, Command)] = match title {
        "File" =>
          [
            ("New Sheet", NewFile),
            ("Open…", OpenFile),
            ("Save", Save(false)),
            ("Save As…", Save(true)),
            ("Reopen · Comma", Reopen(',')),
            ("Reopen · Semicolon", Reopen(';')),
            ("Reopen · Tab", Reopen('\t')),
            ("Reopen · Pipe", Reopen('|')),
          ]
        "Edit" =>
          [("Undo", Undo), ("Redo", Redo)] +
          edit_actions() +
          [("Select All", All)] +
          row_actions() +
          [
            ("Insert Column Left", InsertColumn(false)),
            ("Insert Column Right", InsertColumn(true)),
            ("Delete Columns", DeleteColumns),
          ]
        _ => [("Show Problems", Problems)] + column_actions()
      }
      editor.popup = Some(Menu(e.position.x - 18.0, 32.0, items, None))
      cx.notify()
    }),
  )
}

///|
fn popover(
  x : Float,
  y : Float,
  width : Float,
  height : Float,
  w : @ui.Window,
  cx : @ui.Context[Editor],
) -> @ui.Div {
  let (vw, vh) = w.viewport_size()
  let pw = width.min((vw - 12.0).max(1.0))
  let ph = height.min((vh - 12.0).max(1.0))
  @ui.div()
  .id("popover")
  .absolute()
  .occlude()
  .left(x.clamp(min=6.0, max=(vw - pw - 6.0).max(6.0)))
  .top(y.clamp(min=6.0, max=(vh - ph - 6.0).max(6.0)))
  .w(pw)
  .h(ph)
  .rounded(9.0)
  .border(1.0)
  .border_color(border())
  .bg(surface())
  .text_color(ink())
  .text_size(13.0)
  .shadow_lg()
  .flex_col()
  .on_mouse_down_out(
    cx.listener((editor, _, window, cx) => {
      window.stop_propagation()
      editor.popup = None
      editor.focus.focus(window)
      cx.notify()
    }),
  )
}

///|
fn action_button(
  label : String,
  cmd : Command,
  cx : @ui.Context[Editor],
  primary~ : Bool = false,
) -> @ui.Div {
  button(label, primary, cx.handler((self, w, cx) => self.run(cmd, w, cx)))
}

///|
fn Editor::popup_view(
  self : Editor,
  popup : Popup,
  window : @ui.Window,
  cx : @ui.Context[Editor],
) -> @ui.Div {
  match popup {
    Filter(panel) => panel.view(self, window, cx)
    Menu(x, y, items, _) => {
      let outer = popover(
        x,
        y,
        216.0,
        10.0 + Float::from_int(items.length()) * 26.0,
        window,
        cx,
      ).p(4.0)
      let list = @ui.div()
        .size_full()
        .flex_col()
        .overflow_y_scroll(@ui.ScrollHandle::new())
      for (label, cmd) in items {
        let line = @ui.div()
          .id(label)
          .w_full()
          .h(26.0)
          .px(9.0)
          .flex_none()
          .flex_row()
          .items_center()
          .rounded(4.0)
          .cursor_pointer()
          .hover(style => style.bg(highlight()))
        if cmd is DeleteRows || cmd is DeleteColumns {
          line.text_color(danger()) |> ignore
        }
        list.child(
          line
          .child(label)
          .on_click(cx.listener((editor, _, w, cx) => editor.run(cmd, w, cx))),
        )
        |> ignore
      }
      outer.child(list)
    }
  }
}
