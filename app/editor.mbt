///|
pub let background : @scene.Rgba = @scene.rgb(0xFFFFFFU)

///|
priv struct Editor {
  grid : Grid
  table : @ui.Entity[@kit.TableState[Grid]]
  focus : @ui.FocusHandle
  pick : (String?) -> String?
  confirm : (String) -> Answer
  mut path : String?
  mut loaded : Bool
  mut elapsed : Int32?
  mut modified : @fs.Timestamp?
  mut error : String?
  mut format : @csv.Format
  mut issues : Array[@csv.Issue]
  mut issue_count : Int32
  mut problems : Bool
  issue_scroll : @ui.ScrollHandle
  mut popup : Popup?
  search : @ui.Entity[@ui.TextInput]
  first : @ui.Entity[@ui.TextInput]
  second : @ui.Entity[@ui.TextInput]
}

///|
priv struct Grid {
  owner : @ui.WeakEntity[Editor]
  mut doc : @sheet.Document
  widths : Map[Int32, Float]
  invalid : Set[Int32]
  mut selection : Selection?
  mut drag : Drag?
  mut edit : Edit?
  mut preedit : String
  mut summary : String
}

///|
priv struct Edit {
  row : Int32?
  col : Int32
  input : @ui.Entity[@ui.TextInput]
}

///|
priv enum Drag {
  SelectRange
  MoveRows(Int32, Int32, Float, Int32?)
}

///|
fn table_theme(app : @ui.App) -> Unit {
  @kit.Theme::update(app, theme => {
    theme.colors.table = paper()
    theme.colors.table_head = header_bg()
    theme.colors.table_even = zebra()
    theme.colors.table_row_border = grid_line()
  })
}

///|
fn input_style(cell : Bool) -> @ui.TextInputStyle {
  {
    ..@ui.TextInputStyle::default(),
    padding_x: 6.0,
    padding_y: 2.0,
    corner_radius: if cell {
      0.0
    } else {
      5.0
    },
    border_width: if cell {
      2.0
    } else {
      1.0
    },
    background: surface(),
    text_color: Some(ink()),
    border_color: border(),
    focus_border_color: accent(),
    caret_color: accent(),
  }
}

///|
fn text_input(
  app : @ui.App,
  placeholder : String,
  cell~ : Bool = false,
) -> @ui.Entity[@ui.TextInput] {
  app.new_entity(cx => {
    let input = @ui.TextInput::new(
      cx,
      placeholder~,
      multiline=cell,
      max_lines=1,
      style=input_style(cell),
    )
    input.set_key_context(if cell { "CellEditor" } else { "FilterEditor" }, cx)
    input
  })
}

///|
fn Editor::new(
  pick : (String?) -> String?,
  confirm : (String) -> Answer,
  cx : @ui.Context[Editor],
) -> Editor {
  let parsed = @csv.parse(b"A,B,C\n,,\n")
  let grid : Grid = {
    owner: cx.weak_entity(),
    doc: @sheet.Document::new(parsed),
    widths: {},
    invalid: Set([]),
    selection: None,
    drag: None,
    edit: None,
    preedit: "",
    summary: "",
  }
  let table = cx.new_entity(tc => {
    @kit.TableState::new(grid, tc)
    .row_selectable(false)
    .col_selectable(false)
    .loop_selection(false)
  })
  cx.subscribe(table.read(cx.app()).events(), (self, event, cx) => {
    match event {
      ColumnWidthsChanged(widths) =>
        for c in 0..<self.grid.doc.col_count() {
          self.grid.widths[self.grid.doc.column_id(c)] = widths[c + 1]
        }
      MoveColumn(_, to) => {
        self.grid.select(Some(selection(0, to - 1, kind=Columns)))
        cx.notify()
      }
      _ => ()
    }
  })
  |> ignore
  let search = text_input(cx.app(), "Search values")
  cx.observe(search, (self, field, cx) => {
    if self.popup is Some(Filter(panel)) {
      let text = field.read(cx.app()).text()
      if panel.query != text {
        panel.search(text)
        cx.notify()
      }
    }
  })
  |> ignore
  {
    grid,
    table,
    pick,
    confirm,
    focus: cx.focus_handle(),
    search,
    first: text_input(cx.app(), "Value"),
    second: text_input(cx.app(), "Second value"),
    path: None,
    loaded: false,
    elapsed: None,
    modified: None,
    error: None,
    format: parsed.format,
    issues: [],
    issue_count: 0,
    problems: false,
    issue_scroll: @ui.ScrollHandle::new(),
    popup: None,
  }
}

///|
fn install(
  window : @ui.Window,
  app : @ui.App,
  path : String?,
  pick : (String?) -> String?,
  confirm : (String) -> Answer,
) -> @ui.Entity[Editor] {
  @kit.Theme::follow_system(window) |> ignore
  table_theme(app)
  app.bind_keys([
    @ui.KeyBinding::new("shift-enter", previous_row, context="CellEditor"),
    @ui.KeyBinding::new("up", previous_row, context="CellEditor"),
    @ui.KeyBinding::new("down", next_row, context="CellEditor"),
    @ui.KeyBinding::new("escape", cancel_input, context="CellEditor"),
    @ui.KeyBinding::new("escape", cancel_input, context="FilterEditor"),
  ])
  let editor = app.new_entity(cx => Editor::new(pick, confirm, cx))
  window.set_root(editor)
  window.observe_appearance((_, _, app) => {
    table_theme(app)
    let state = editor.read(app)
    for field in [state.search, state.first, state.second] {
      field.update(app, (input, cx) => input.set_style(input_style(false), cx))
    }
    if state.grid.edit is Some(edit) {
      edit.input.update(app, (input, cx) => {
        input.set_style(input_style(true), cx)
      })
    }
  })
  |> ignore
  editor.update(app, (self, cx) => {
    self.focus.focus(window)
    if path is Some(_) {
      self.open(path, None, window, cx)
    }
  })
  window.on_close_requested(() => {
    editor.update(app, (self, cx) => self.can_leave(cx))
  })
  editor
}

///|
pub fn open_editor(
  window : @ui.Window,
  app : @ui.App,
  path : String?,
  pick : (String?) -> String?,
  confirm : (String) -> Answer,
) -> Unit {
  install(window, app, path, pick, confirm) |> ignore
}

///|
fn Editor::sync(self : Editor, cx : @ui.Context[Editor]) -> Unit {
  let doc = self.grid.doc
  let rows = doc.row_count()
  let cols = doc.col_count()
  if self.grid.selection is Some(s) {
    if cols <= 0 || (rows <= 0 && s.kind != Columns) {
      self.grid.select(None)
    } else {
      self.grid.select(
        Some({
          ..s,
          row: s.row.min((rows - 1).max(0)),
          head_row: s.head_row.min((rows - 1).max(0)),
          col: s.col.min(cols - 1),
          head_col: s.head_col.min(cols - 1),
        }),
      )
    }
  }
  self.table.update(cx.app(), (state, tc) => state.refresh(tc))
  cx.notify()
}

///|
fn Editor::reveal(
  self : Editor,
  r : Int32,
  c : Int32,
  window : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  self.table.update(cx.app(), (table, tc) => {
    if r >= 0 && r < self.grid.doc.row_count() {
      table.scroll_to_row(r, window, tc)
    }
    if c >= 0 && c < self.grid.doc.col_count() {
      table.scroll_to_col(c + 1, window, tc)
    }
  })
}

///|
fn Editor::go(
  self : Editor,
  r : Int32,
  c : Int32,
  extending : Bool,
  window : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  let doc = self.grid.doc
  guard doc.row_count() > 0 && doc.col_count() > 0 else { return }
  let row = r.clamp(min=0, max=doc.row_count() - 1)
  let col = c.clamp(min=0, max=doc.col_count() - 1)
  let next = if extending && self.grid.selection is Some(old) {
    { ..old, head_row: row, head_col: col, }
  } else {
    selection(row, col)
  }
  self.grid.select(Some(next))
  self.reveal(row, col, window, cx)
  cx.notify()
}

///|
// 表格获得焦点时也接收平台文字事件。第一段组字只预览，取消后保留原值。
fn Editor::grid_input(
  self : Editor,
  window : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  let grid = self.grid
  guard self.focus.is_focused(window) &&
    self.popup is None &&
    grid.selection is Some(_) else {
    return
  }
  let app = cx.app()
  let entity = cx.entity()
  window.handle_input(self.focus, {
    text: () => grid.preedit,
    selected_range: () => (grid.preedit.length(), grid.preedit.length()),
    cursor_bounds: () => {
      guard grid.selection is Some(sel) else { return None }
      self.table.read(app).cell_bounds(sel.row, sel.col + 1, app)
    },
    replace_and_mark_text: (_, text, _) => {
      if text != grid.preedit {
        grid.preedit = text
        self.table.notify(app)
      }
    },
    replace_text: (_, text) => {
      if !text.is_empty() && grid.selection is Some(sel) {
        entity.update(app, (editor, ec) => {
          editor.begin(Some(sel.row), sel.col, Some(text), window, ec)
        })
      }
    },
  })
}

///|
fn Editor::begin(
  self : Editor,
  row : Int32?,
  col : Int32,
  initial : String?,
  window : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  let grid = self.grid
  guard col >= 0 && col < grid.doc.col_count() else { return }
  let text = match row {
    Some(r) => {
      guard r >= 0 && r < grid.doc.row_count() else { return }
      self.go(r, col, false, window, cx)
      grid.doc.cell(r, col)
    }
    None => grid.doc.header(col)
  }
  let input = text_input(cx.app(), "", cell=true)
  input.update(cx.app(), (field, ic) => {
    field.set_text(initial.unwrap_or(text), ic)
    field.focus_handle().focus(window)
  })
  grid.edit = Some({ row, col, input, })
  self.table.notify(cx.app())
  cx.notify()
}

///|
fn Editor::commit(self : Editor, cx : @ui.Context[Editor]) -> Unit {
  guard self.grid.edit is Some(edit) else { return }
  self.grid.edit = None
  let value = edit.input.read(cx.app()).text()
  let doc = self.grid.doc
  match edit.row {
    Some(r) => doc.set_cell(r, edit.col, value)
    None => doc.rename_column(edit.col, value)
  }
  self.sync(cx)
}

///|
fn Editor::finish(
  self : Editor,
  dr : Int32,
  dc : Int32,
  window : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  guard self.grid.edit is Some(edit) else { return }
  self.commit(cx)
  self.focus.focus(window)
  if edit.row is Some(row) {
    self.go(row + dr, edit.col + dc, false, window, cx)
  }
}

///|
fn Editor::dismiss(
  self : Editor,
  window : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  if self.grid.edit is Some(_) {
    self.grid.edit = None
  } else if self.popup is Some(Filter(panel)) && panel.show_ops {
    panel.show_ops = false
    cx.notify()
    return
  } else if self.popup is Some(_) {
    self.popup = None
  } else if self.grid.drag is Some(_) {
    self.grid.drag = None
  } else {
    self.grid.select(None)
  }
  self.focus.focus(window)
  self.table.notify(cx.app())
  cx.notify()
}
