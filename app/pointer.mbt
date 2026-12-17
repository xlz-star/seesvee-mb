///|
fn Editor::down(
  self : Editor,
  e : @ui.MouseDownEvent,
  w : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  let grid = self.grid
  let table = self.table.read(cx.app())
  guard table.cell_at(e.position, cx.app()) is Some((row, ix)) else { return }
  let col = (ix - 1).max(0)
  if grid.edit is Some({ row: Some(r), col: c, .. }) &&
    ix > 0 &&
    r == row &&
    c == col {
    return
  }
  self.commit(cx)
  guard row < grid.doc.row_count() && col < grid.doc.col_count() else { return }
  self.focus.focus(w)
  self.popup = None
  let kind : Kind = if ix == 0 { Rows } else { Cells }
  if e.button is Right {
    self.menu_at(kind, row, col, e.position, w, cx)
    return
  }
  if ix > 0 && w.click_count() == 2 {
    self.begin(Some(row), col, None, w, cx)
    return
  }
  if e.modifiers.shift && grid.selection is Some(old) && old.kind == kind {
    grid.select(Some({ ..old, head_row: row, head_col: col, }))
  } else if ix == 0 &&
    grid.selection is Some(s) &&
    s.kind is Rows &&
    s.contains(row, col) {
    // 按下已选中的行时移动整个选区。
  } else {
    grid.select(Some(selection(row, col, kind~)))
  }
  let area = grid.selection.unwrap().span(grid.doc)
  grid.drag = if ix == 0 && !e.modifiers.shift {
    Some(MoveRows(area.top, area.bottom, e.position.y, None))
  } else {
    Some(SelectRange)
  }
  self.table.notify(cx.app())
  cx.notify()
}

///|
fn Editor::drag(
  self : Editor,
  p : @ui.Point,
  w : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  guard self.grid.drag is Some(drag) && self.grid.selection is Some(sel) else {
    return
  }
  let t = self.table.read(cx.app())
  let b = t.bounds()
  let point : @ui.Point = {
    x: p.x.clamp(min=b.x, max=b.right() - 1.0),
    y: p.y.clamp(min=b.y + 30.0, max=(b.bottom() - 1.0).max(b.y + 30.0)),
  }
  guard t.cell_at(point, cx.app()) is Some((row, ix)) else { return }
  match drag {
    SelectRange => {
      let col = (ix - 1).max(0)
      if row == sel.head_row && col == sel.head_col {
        return
      }
      self.grid.select(Some({ ..sel, head_row: row, head_col: col, }))
      self.reveal(row, col, w, cx)
    }
    MoveRows(start, end, y, old) => {
      if (p.y - y).abs() < 4.0 && old is None {
        return
      }
      guard t.cell_bounds(row, ix, cx.app()) is Some(box) else { return }
      let gap = if point.y < box.y + box.height / 2.0 { row } else { row + 1 }
      if old == Some(gap) {
        return
      }
      self.grid.drag = Some(MoveRows(start, end, y, Some(gap)))
      self.reveal(row, (ix - 1).max(0), w, cx)
    }
  }
  self.table.notify(cx.app())
  cx.notify()
}

///|
fn Editor::up(self : Editor, cx : @ui.Context[Editor]) -> Unit {
  guard self.grid.drag is Some(drag) else { return }
  self.grid.drag = None
  if drag is MoveRows(start, end, _, Some(gap)) && (gap < start || gap > end) {
    self.grid.doc.move_rows(start, end, gap)
    let first = if gap < start { gap } else { gap - (end - start) }
    self.grid.selection = Some({
      ..selection(first, 0, kind=Rows),
      head_row: first + (end - start) - 1,
    })
  }
  self.grid.summary = self.grid.describe()
  self.table.notify(cx.app())
  cx.notify()
}
