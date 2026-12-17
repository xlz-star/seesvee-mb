///|
fn Grid::preferred_width(self : Grid, col : Int32, count : Int32) -> Float {
  let mut width = 72.0F.max(estimated(self.doc.header(col)) + 48.0)
  for r in 0..<self.doc.row_count().min(count) {
    width = width.max(estimated(self.doc.cell(r, col)) + 20.0)
    if width >= 340.0 {
      return 340.0
    }
  }
  width
}

///|
fn estimated(text : String) -> Float {
  let mut width = 0.0F
  for ch in text {
    width += match ch {
      '0'..<='9' => 8.5
      'W' | 'M' | 'w' | 'm' => 12.0
      '\n' | '\r' => 20.0
      _ => if ch.to_int() < 128 { 7.4 } else { 13.0 }
    }
    if width >= 340.0 {
      break
    }
  }
  width
}

///|
impl @kit.TableDelegate for Grid with fn columns_count(self, _) {
  self.doc.col_count() + 1
}

///|
impl @kit.TableDelegate for Grid with fn rows_count(self, _) {
  self.doc.row_count()
}

///|
impl @kit.TableDelegate for Grid with fn column(self, ix, _) {
  if ix == 0 {
    let digits = self.doc.total_row_count().to_string().length()
    return @kit.Column::new("number", "")
      .fixed_left()
      .p_0()
      .movable(false)
      .resizable(false)
      .min_width(44.0)
      .width((Float::from_int(digits) * 7.5 + 22.0).max(44.0))
  }
  let col = ix - 1
  let id = self.doc.column_id(col)
  @kit.Column::new("field-\{id}", self.doc.header(col))
  .min_width(52.0)
  .max_width(1500.0)
  .p_0()
  .width(self.widths.get(id).unwrap_or(120.0))
}

///|
impl @kit.TableDelegate for Grid with fn fit_column(self, ix, window, _) {
  guard ix > 0 else { return None }
  let col = ix - 1
  let style = @text.TextStyle::new(font_size=13.0)
  let fonts = window.text_system()
  let mut width = fonts.layout(self.doc.header(col), style).width() + 48.0
  for r in 0..<self.doc.row_count().min(5000) {
    let value = self.doc.cell(r, col)
    if !value.is_empty() {
      width = width.max(
        fonts.layout(display_value(value), style).width() + 20.0,
      )
      if width >= 1500.0 {
        return Some(1500.0)
      }
    }
  }
  Some(width)
}

///|
impl @kit.TableDelegate for Grid with fn move_column(self, from, to, _, _) {
  self.doc.move_columns(from - 1, from, if to > from { to } else { to - 1 })
}

///|
impl @kit.TableDelegate for Grid with fn render_header(_self, _, _) {
  @ui.div().bg(header_bg())
}

///|
impl @kit.TableDelegate for Grid with fn render_th(self, ix, _, _) {
  let col = ix - 1
  let cell = @ui.div()
    .size_full()
    .flex_row()
    .items_center()
    .text_size(13.0)
    .font_weight(600)
    .text_color(ink())
  let owner = self.owner
  guard ix > 0 else {
    return cell
      .id("select-all")
      .cursor_pointer()
      .on_click((_, window, app) => {
        if owner.upgrade() is Some(entity) {
          entity.update(app, (editor, cx) => editor.run(All, window, cx))
        }
      })
      .into_any()
  }
  if self.edit is Some({ row: None, col: c, input, }) && c == col {
    return cell.child(input).into_any()
  }
  let selected = self.selection is Some(s) &&
    s.kind != Rows &&
    s.contains(s.row, col)
  if selected {
    cell.bg(highlight()).text_color(accent()) |> ignore
  }
  let arrow = match self.doc.sort_dir(col) {
    1 => "↑"
    -1 => "↓"
    _ => ""
  }
  let filter = self.doc.filtered(col)
  cell
  .id("field-\{col}")
  .pl(8.0)
  .gap(3.0)
  .child(@ui.div().flex_1().min_w(0.0).truncate().child(self.doc.header(col)))
  .on_mouse_down(Right, (event, window, app) => {
    window.stop_propagation()
    if owner.upgrade() is Some(entity) {
      entity.update(app, (editor, cx) => {
        editor.menu_at(Columns, 0, col, event.position, window, cx)
      })
    }
  })
  .on_click((event, window, app) => {
    window.stop_propagation()
    if owner.upgrade() is Some(entity) {
      entity.update(app, (editor, cx) => {
        editor.commit(cx)
        editor.focus.focus(window)
        let mods = event.modifiers
        if mods.platform || mods.control || mods.shift {
          let first = if mods.shift &&
            self.selection is Some({ kind: Columns, row: _, col: start, .. }) {
            start
          } else {
            col
          }
          self.select(
            Some({ ..selection(0, first, kind=Columns), head_col: col, }),
          )
        } else {
          self.doc.toggle_sort(col)
        }
        editor.sync(cx)
      })
    }
  })
  |> ignore
  if arrow != "" {
    cell.child(@ui.div().text_color(accent()).child(arrow)) |> ignore
  }
  cell
  .child(
    @ui.div()
    .id("filter-\{col}")
    .w(18.0)
    .h(20.0)
    .flex_none()
    .flex_row()
    .items_center()
    .justify_center()
    .rounded(4.0)
    .cursor_pointer()
    .text_color(if filter { accent() } else { muted() })
    .hover(s => s.bg(highlight()))
    .on_mouse_down(Left, (_, w, _) => w.stop_propagation())
    .on_click((e, w, app) => {
      w.stop_propagation()
      if owner.upgrade() is Some(entity) {
        entity.update(app, (editor, cx) => {
          editor.open_filter(col, e.position.x, w, cx)
        })
      }
    })
    .child(
      @icons.icon(if filter { CircleCheck } else { ChevronDown }).size(13.0),
    ),
  )
  .into_any()
}

///|
fn display_value(text : String) -> String {
  let short = if text.length() > 300 {
    String::from_iter(text.iter().take(300))
  } else {
    text
  }
  if short.contains("\n") || short.contains("\r") {
    short
    .replace_all(old="\r\n", new=" ← ")
    .replace_all(old="\n", new=" ← ")
    .replace_all(old="\r", new=" ← ")
  } else {
    short
  }
}

///|
impl @kit.TableDelegate for Grid with fn render_td(self, r, ix, _, _) {
  let col = ix - 1
  let selected = self.selection is Some(sel) &&
    sel.contains(r, if ix == 0 { sel.col } else { col })
  let invalid = !self.invalid.is_empty() &&
    self.invalid.contains(self.doc.row_id(r))
  let cell = @ui.div()
    .size_full()
    .flex_row()
    .items_center()
    .text_size(13.0)
    .line_height(18.0)
    .border_b(1.0)
    .border_r(1.0)
    .border_color(grid_line())
  if ix == 0 {
    cell
    .bg(if selected { highlight() } else { header_bg() })
    .text_color(
      if invalid {
        danger()
      } else if selected {
        accent()
      } else {
        muted()
      },
    )
    .justify_end()
    .pr(8.0)
    .child((r + 1).to_string())
    |> ignore
  } else if self.edit is Some({ row: Some(row), col: c, input, }) &&
    row == r &&
    c == col {
    return @ui.div()
      .size_full()
      .flex_col()
      .justify_center()
      .child(input)
      .into_any()
  } else {
    let composing = !self.preedit.is_empty() &&
      self.selection is Some(s) &&
      s.row == r &&
      s.col == col
    let value = if composing { self.preedit } else { self.doc.cell(r, col) }
    let fill = if selected {
      highlight()
    } else if invalid {
      danger().opacity(0.09)
    } else if r % 2 == 1 {
      zebra()
    } else {
      paper()
    }
    cell.bg(fill).px(8.0).text_color(ink()) |> ignore
    if !value.is_empty() {
      let text = @ui.div().w_full().truncate().child(display_value(value))
      if composing {
        text.text_color(accent()).border_b(1.0).border_color(accent()) |> ignore
      } else if value.length() < 80 && @sheet.parse_number(value) is Some(_) {
        text.text_right() |> ignore
      }
      cell.child(text) |> ignore
    }
    if selected && self.selection is Some(s) {
      let span = s.span(self.doc)
      let outline = @ui.div()
        .absolute()
        .left(0.0)
        .top(0.0)
        .right(0.0)
        .bottom(0.0)
        .border_color(accent())
      if r == span.top {
        outline.border_t(1.5) |> ignore
      }
      if r + 1 == span.bottom {
        outline.border_b(1.5) |> ignore
      }
      if col == span.left {
        outline.border_l(1.5) |> ignore
      }
      if col + 1 == span.right {
        outline.border_r(1.5) |> ignore
      }
      cell.child(outline) |> ignore
    }
  }
  if self.drag is Some(MoveRows(_, _, _, Some(place))) {
    if r == place {
      cell.border_t(2.0).border_color(accent()) |> ignore
    }
    if r + 1 == place && place == self.doc.row_count() {
      cell.border_b(2.0).border_color(accent()) |> ignore
    }
  }
  cell.into_any()
}

///|
impl @kit.TableDelegate for Grid with fn render_empty(self, _, _) {
  let owner = self.owner
  let filtered = self.doc.has_filters()
  @ui.div()
  .size_full()
  .flex_col()
  .items_center()
  .justify_center()
  .gap(10.0)
  .text_color(muted())
  .child(if filtered { "No matching rows" } else { "No data rows" })
  .child(
    button(if filtered { "Clear filters" } else { "Insert row" }, false, (
      w,
      app,
    ) => {
      if owner.upgrade() is Some(entity) {
        entity.update(app, (editor, cx) => {
          editor.run(
            if filtered {
              ClearFilters
            } else {
              InsertRow(false)
            },
            w,
            cx,
          )
        })
      }
    }),
  )
  .into_any()
}
