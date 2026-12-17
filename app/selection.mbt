///|
#derive(Eq)
priv enum Kind {
  Cells
  Rows
  Columns
}

///|
priv struct Selection {
  kind : Kind
  row : Int32
  col : Int32
  head_row : Int32
  head_col : Int32
}

///|
fn selection(row : Int32, col : Int32, kind~ : Kind = Cells) -> Selection {
  { kind, row, col, head_row: row, head_col: col, }
}

///|
priv struct Span {
  top : Int32
  bottom : Int32
  left : Int32
  right : Int32
}

///|
fn Selection::span(self : Selection, doc : @sheet.Document) -> Span {
  let rows = doc.row_count()
  let cols = doc.col_count()
  {
    top: if self.kind is Columns {
      0
    } else {
      self.row.min(self.head_row).min(rows)
    },
    bottom: if self.kind is Columns {
      rows
    } else {
      (self.row.max(self.head_row) + 1).min(rows)
    },
    left: if self.kind is Rows {
      0
    } else {
      self.col.min(self.head_col).min(cols)
    },
    right: if self.kind is Rows {
      cols
    } else {
      (self.col.max(self.head_col) + 1).min(cols)
    },
  }
}

///|
fn Selection::contains(self : Selection, row : Int32, col : Int32) -> Bool {
  (
    self.kind is Columns ||
    (row >= self.row.min(self.head_row) && row <= self.row.max(self.head_row))
  ) &&
  (
    self.kind is Rows ||
    (col >= self.col.min(self.head_col) && col <= self.col.max(self.head_col))
  )
}

///|
fn Grid::select(self : Grid, next : Selection?) -> Unit {
  self.preedit = ""
  self.selection = next
  self.summary = self.describe()
}

///|
fn Grid::describe(self : Grid) -> String {
  guard self.selection is Some(s) else { return "" }
  let doc = self.doc
  let span = s.span(doc)
  let rows = span.bottom - span.top
  let cols = span.right - span.left
  if rows <= 0 || cols <= 0 {
    return ""
  }
  if rows == 1 && cols == 1 {
    return "Row \{span.top + 1} · \{doc.header(span.left)}"
  }
  let shape = "\{rows} × \{cols}"
  if rows > 500000 / cols || self.drag is Some(_) {
    return shape
  }
  let mut count = 0
  let mut numeric = 0
  let mut sum = 0.0
  for row in span.top..<span.bottom {
    for col in span.left..<span.right {
      let text = doc.cell(row, col)
      if !text.trim().is_empty() {
        count += 1
      }
      if @sheet.parse_number(text) is Some(value) {
        sum += value
        numeric += 1
      }
    }
  }
  if numeric == 0 {
    return "\{shape} · Count \{count}"
  }
  "\{shape} · Count \{count} · Sum \{sum} · Avg \{sum / numeric.to_double()}"
}

///|
fn Grid::copy(self : Grid, app : @ui.App) -> Unit {
  guard self.selection is Some(s) else { return }
  let area = s.span(self.doc)
  app.write_clipboard(
    @csv.to_tsv(area.bottom - area.top, area.right - area.left, (r, c) => {
      self.doc.cell(r + area.top, c + area.left)
    }),
  )
}

///|
fn Grid::fill(self : Grid, value : String) -> Unit {
  guard self.selection is Some(s) else { return }
  let area = s.span(self.doc)
  let edits = []
  for r in area.top..<area.bottom {
    for c in area.left..<area.right {
      if self.doc.cell(r, c) != value {
        edits.push((r, c, value))
      }
    }
  }
  self.doc.set_cells(edits)
}

///|
fn Grid::paste(self : Grid, app : @ui.App) -> Unit {
  guard self.selection is Some(s) && app.read_clipboard() is Some(text) else {
    return
  }
  let rows = @csv.parse_tsv(text)
  let area = s.span(self.doc)
  match rows {
    [] => self.fill("")
    [[value]] => self.fill(value)
    _ => {
      self.doc.paste(area.top, area.left, rows)
      let width = rows.fold(init=1, (n, line) => n.max(line.length()))
      self.selection = Some({
        ..selection(area.top, area.left),
        head_row: area.top + rows.length() - 1,
        head_col: area.left + width - 1,
      })
    }
  }
}
