///|
let previous_row : @ui.Action = @ui.action("sheet.previous")

///|
let next_row : @ui.Action = @ui.action("sheet.next")

///|
let cancel_input : @ui.Action = @ui.action("sheet.escape")

///|
priv enum Command {
  NewFile
  OpenFile
  Save(Bool)
  Reopen(Char)
  Undo
  Redo
  Copy
  Cut
  Paste
  Clear
  All
  InsertRow(Bool)
  InsertColumn(Bool)
  DeleteRows
  DeleteColumns
  Duplicate
  Rename
  Autofit
  SelectColumn
  Sort(Int32)
  ShowFilter
  ClearFilters
  ClearFilter
  FilterValue
  Problems
  Jump(Int32)
  Apply
  Dismiss
}

///|
fn Editor::run(
  self : Editor,
  cmd : Command,
  w : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  let grid = self.grid
  if cmd is Dismiss {
    self.dismiss(w, cx)
    return
  }
  self.commit(cx)
  let popup = self.popup
  self.popup = None
  self.focus.focus(w)
  cx.notify()
  match cmd {
    NewFile => return self.open(None, None, w, cx)
    OpenFile => {
      if (self.pick)(None) is Some(path) {
        self.open(Some(path), None, w, cx)
      }
      return
    }
    Save(as_new) => {
      self.save(as_new, cx) |> ignore
      return
    }
    Reopen(delimiter) => {
      if self.path is Some(_) {
        self.open(self.path, Some(delimiter), w, cx)
      }
      return
    }
    _ => if !self.loaded { return }
  }
  let doc = grid.doc
  let sel = grid.selection.unwrap_or(selection(0, 0))
  let area = sel.span(doc)
  let col = match popup {
    Some(Filter(p)) => p.col
    Some(Menu(_, _, _, target)) => target.unwrap_or(sel.col)
    _ => sel.col
  }
  match cmd {
    NewFile | OpenFile | Save(_) | Reopen(_) | Dismiss => return
    Undo => doc.undo()
    Redo => doc.redo()
    Copy => {
      grid.copy(cx.app())
      return
    }
    Cut => {
      grid.copy(cx.app())
      grid.fill("")
    }
    Paste => grid.paste(cx.app())
    Clear => grid.fill("")
    All =>
      grid.selection = Some({
        ..selection(0, 0),
        head_row: (doc.row_count() - 1).max(0),
        head_col: (doc.col_count() - 1).max(0),
      })
    InsertRow(below) => {
      let at = if below { area.bottom } else { area.top }
      doc.insert_row(at)
      grid.selection = Some(selection(at, sel.col))
    }
    InsertColumn(right) => {
      let at = if right { area.right } else { area.left }
      doc.insert_column(at)
      grid.selection = Some(selection(sel.row, at, kind=Columns))
    }
    DeleteRows => doc.delete_rows(area.top, area.bottom)
    DeleteColumns => doc.delete_columns(area.left, area.right)
    Duplicate => doc.duplicate_rows(area.top, area.bottom)
    Rename =>
      if col < doc.col_count() {
        return self.begin(None, col, None, w, cx)
      }
    Autofit => {
      self.table.update(cx.app(), (state, tc) => state.fit_col(col + 1, w, tc))
      |> ignore
      return
    }
    SelectColumn => grid.selection = Some(selection(0, col, kind=Columns))
    Sort(dir) => if col < doc.col_count() { doc.set_sort(col, dir) }
    ShowFilter => {
      let x = match
        self.table.read(cx.app()).cell_bounds(sel.row, col + 1, cx.app()) {
        Some(rect) => rect.x
        None => 12.0
      }
      return self.open_filter(col, x, w, cx)
    }
    ClearFilters => doc.clear_filters()
    ClearFilter =>
      if col < doc.col_count() {
        doc.set_filter(col, { op: "", value: "", value2: "", values: None, })
      }
    FilterValue =>
      if sel.row < doc.row_count() && col < doc.col_count() {
        doc.set_filter(col, {
          op: "",
          value: "",
          value2: "",
          values: Some(Set([doc.cell(sel.row, col)])),
        })
      }
    Apply =>
      if popup is Some(Filter(panel)) {
        doc.set_filter(panel.col, panel.build(self, cx.app()))
      }
    Problems => self.problems = !self.problems
    Jump(index) => {
      guard self.issues.get(index) is Some(issue) else { return }
      if issue.row is Some(id) && doc.view_index_of(id) is None {
        doc.clear_filters()
      }
      let r = issue.row.bind(id => doc.view_index_of(id)).unwrap_or(0)
      let c = issue.field.bind(id => doc.column_index_of(id)).unwrap_or(0)
      self.go(r, c, false, w, cx)
    }
  }
  self.sync(cx)
}

///|
fn Editor::key(
  self : Editor,
  event : @ui.KeyDownEvent,
  w : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  let stroke = event.keystroke
  let m = stroke.modifiers
  let key = stroke.key
  let command = m.platform || m.control
  let dir = if m.shift { -1 } else { 1 }
  if key == "escape" {
    self.dismiss(w, cx)
  } else if self.popup is Some(Filter(_)) {
    if key != "enter" {
      return
    }
    self.run(Apply, w, cx)
  } else if command && key == "s" {
    self.run(Save(m.shift), w, cx)
  } else if command && key == "o" {
    self.run(OpenFile, w, cx)
  } else if command && key == "n" {
    self.run(NewFile, w, cx)
  } else if self.grid.edit is Some(_) {
    match key {
      "enter" => self.finish(dir, 0, w, cx)
      "tab" => self.finish(0, dir, w, cx)
      _ => return
    }
  } else if self.loaded {
    let grid = self.grid
    let doc = grid.doc
    let sel = grid.selection.unwrap_or(selection(0, 0))
    let r = if m.shift && key != "tab" { sel.head_row } else { sel.row }
    let c = if m.shift && key != "tab" { sel.head_col } else { sel.col }
    let page = ((self.table.read(cx.app()).bounds().height - 30.0) / 26.0)
      .to_int()
      .max(1)
    match key {
      "a" if command => self.run(All, w, cx)
      "c" if command => self.run(Copy, w, cx)
      "x" if command => self.run(Cut, w, cx)
      "v" if command => self.run(Paste, w, cx)
      "f" if command => self.run(ShowFilter, w, cx)
      "z" if command => self.run(if m.shift { Redo } else { Undo }, w, cx)
      "y" if command => self.run(Redo, w, cx)
      "delete" | "backspace" => self.run(Clear, w, cx)
      "left" => self.go(r, if command { 0 } else { c - 1 }, m.shift, w, cx)
      "right" =>
        self.go(
          r,
          if command {
            doc.col_count() - 1
          } else {
            c + 1
          },
          m.shift,
          w,
          cx,
        )
      "up" => self.go(if command { 0 } else { r - 1 }, c, m.shift, w, cx)
      "down" =>
        self.go(
          if command {
            doc.row_count() - 1
          } else {
            r + 1
          },
          c,
          m.shift,
          w,
          cx,
        )
      "home" => self.go(if command { 0 } else { r }, 0, m.shift, w, cx)
      "end" =>
        self.go(
          if command {
            doc.row_count() - 1
          } else {
            r
          },
          doc.col_count() - 1,
          m.shift,
          w,
          cx,
        )
      "pageup" => self.go(r - page, c, m.shift, w, cx)
      "pagedown" => self.go(r + page, c, m.shift, w, cx)
      "tab" => self.go(r, c + dir, false, w, cx)
      "f2" | "enter" => self.begin(Some(r), c, None, w, cx)
      _ => return
    }
  } else {
    return
  }
  w.stop_propagation()
}
