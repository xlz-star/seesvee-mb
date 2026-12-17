// 配色改编自 dctanner/seesvee 的 src/theme.rs（MIT）。

///|
fn tone(light : UInt32, dark : UInt32) -> @scene.Rgba {
  @scene.rgb(if @kit.Theme::global().is_dark() { dark } else { light })
}

///|
fn paper() -> @scene.Rgba {
  tone(0xFFFFFFU, 0x1C1C1EU)
}

///|
fn zebra() -> @scene.Rgba {
  tone(0xFAFAFBU, 0x202022U)
}

///|
fn header_bg() -> @scene.Rgba {
  tone(0xF6F6F7U, 0x252527U)
}

///|
fn surface() -> @scene.Rgba {
  tone(0xFFFFFFU, 0x2A2A2DU)
}

///|
fn ink() -> @scene.Rgba {
  tone(0x1D1D1FU, 0xE9E9EBU)
}

///|
fn muted() -> @scene.Rgba {
  tone(0x6E6E73U, 0xA1A1A6U)
}

///|
fn accent() -> @scene.Rgba {
  tone(0x0A6CFFU, 0x3D8BFFU)
}

///|
fn danger() -> @scene.Rgba {
  tone(0xD93036U, 0xFF706AU)
}

///|
fn border() -> @scene.Rgba {
  tone(0xE1E1E4U, 0x38383BU)
}

///|
fn grid_line() -> @scene.Rgba {
  tone(0xEDEDEFU, 0x2C2C2FU)
}

///|
fn highlight() -> @scene.Rgba {
  tone(0xE5EFFEU, 0x233653U)
}

///|
fn button(
  label : String,
  primary : Bool,
  action : (@ui.Window, @ui.App) -> Unit,
) -> @ui.Div {
  @ui.div()
  .id(label)
  .px(10.0)
  .h(26.0)
  .flex_row()
  .items_center()
  .justify_center()
  .rounded(5.0)
  .cursor_pointer()
  .border(1.0)
  .border_color(if primary { accent() } else { border() })
  .text_size(12.5)
  .text_color(if primary { background } else { ink() })
  .bg(if primary { accent() } else { surface() })
  .hover(s => s.bg(if primary { @scene.rgb(0x005BDEU) } else { highlight() }))
  .on_click((_, window, app) => action(window, app))
  .child(label)
}

///|
fn Editor::toolbar(
  self : Editor,
  width : Float,
  cx : @ui.Context[Editor],
) -> @ui.Div {
  let bar = @ui.div()
    .w_full()
    .h(34.0)
    .flex_row()
    .flex_none()
    .items_center()
    .gap(3.0)
    .px(7.0)
    .border_b(1.0)
    .border_color(border())
  for title in ["File", "Edit", "Data"] {
    bar.child(self.bar_menu(title, cx)) |> ignore
  }
  let dirty = if self.grid.doc.is_dirty() { " •" } else { "" }
  bar.child(
    @ui.div()
    .flex_1()
    .min_w(0.0)
    .text_center()
    .font_weight(600)
    .truncate()
    .child(self.name() + dirty),
  )
  |> ignore
  if width >= 580.0 {
    bar
    .child(
      action_button("Undo", Undo, cx).text_color(
        if self.grid.doc.can_undo() {
          ink()
        } else {
          muted()
        },
      ),
    )
    .child(
      action_button("Redo", Redo, cx).text_color(
        if self.grid.doc.can_redo() {
          ink()
        } else {
          muted()
        },
      ),
    )
    |> ignore
  }
  bar.child(
    action_button("Save", Save(false), cx, primary=self.grid.doc.is_dirty()),
  )
}

///|
fn Editor::status(
  self : Editor,
  width : Float,
  cx : @ui.Context[Editor],
) -> @ui.Div {
  let doc = self.grid.doc
  let rows = if doc.has_filters() {
    "\{doc.row_count()} of \{doc.total_row_count()}"
  } else {
    doc.row_count().to_string()
  }
  let line = @ui.div()
    .w_full()
    .h(26.0)
    .flex_none()
    .px(9.0)
    .flex_row()
    .gap(9.0)
    .items_center()
    .bg(header_bg())
    .border_t(1.0)
    .border_color(border())
    .text_color(muted())
    .text_size(11.5)
    .child("\{rows} rows · \{doc.col_count()} columns")
  if doc.has_filters() {
    line.child(
      @ui.div()
      .id("filtered")
      .cursor_pointer()
      .rounded(4.0)
      .px(5.0)
      .bg(highlight())
      .text_color(accent())
      .child(
        if width < 610.0 {
          "Filtered ×"
        } else {
          "Only visible rows will be saved  ×"
        },
      )
      .on_click(
        cx.listener((editor, _, w, cx) => editor.run(ClearFilters, w, cx)),
      ),
    )
    |> ignore
  }
  if self.issue_count > 0 {
    line.child(
      @ui.div()
      .id("issues")
      .cursor_pointer()
      .text_color(danger())
      .child("\{self.issue_count} issues")
      .on_click(cx.listener((editor, _, w, cx) => editor.run(Problems, w, cx))),
    )
    |> ignore
  }
  let delim = match self.format.delimiter {
    '\t' => "Tab"
    ',' => "Comma"
    ';' => "Semicolon"
    _ => "Pipe"
  }
  let eol = match self.format.line_ending {
    "\r\n" => "CRLF"
    "\r" => "CR"
    _ => "LF"
  }
  let elapsed = match self.elapsed {
    Some(t) => " · opened in \{t} ms"
    None => ""
  }
  let format = if width >= 730.0 {
    "    \{delim} · \{self.format.encoding} · \{eol}\{elapsed}"
  } else {
    ""
  }
  line.child(
    @ui.div()
    .flex_1()
    .min_w(0.0)
    .truncate()
    .text_right()
    .child(self.grid.summary + format),
  )
}

///|
fn Editor::problem_list(
  self : Editor,
  height : Float,
  cx : @ui.Context[Editor],
) -> @ui.Div {
  let list = @ui.div().size_full().flex_col()
    |> @ui.uniform_list(self.issue_scroll, self.issues.length(), 26.0, (
      start,
      end,
    ) => {
      Array::makei(end - start, i => {
        let ix = start + i
        let issue = self.issues[ix]
        let field = match issue.field {
          Some(f) => ", field \{f+1}"
          None => ""
        }
        @ui.div()
        .id("issue-\{ix}")
        .flex_row()
        .items_center()
        .px(10.0)
        .w_full()
        .h(26.0)
        .gap(14.0)
        .cursor_pointer()
        .hover(style => style.bg(highlight()))
        .child(
          @ui.div().text_color(danger()).child("Line \{issue.line}\{field}"),
        )
        .child(@ui.div().flex_1().truncate().child(issue.message))
        .on_click(
          cx.listener((editor, _, w, cx) => editor.run(Jump(ix), w, cx)),
        )
      })
    })
  @ui.div()
  .w_full()
  .h((height * 0.32).min(208.0))
  .flex_none()
  .border_t(1.0)
  .border_color(border())
  .bg(surface())
  .child(list)
}

///|
impl @ui.Render for Editor with fn render(self, window, cx) {
  let (width, height) = window.viewport_size()
  let root = @ui.div()
    .size_full()
    .flex_col()
    .bg(paper())
    .text_color(ink())
    .text_size(13.0)
    .overflow_hidden()
    .track_focus(self.focus)
    .on_key_down(cx.listener((editor, e, w, cx) => editor.key(e, w, cx)))
    .on_action(
      previous_row,
      cx.handler((editor, w, cx) => editor.finish(-1, 0, w, cx)),
    )
    .on_action(
      next_row,
      cx.handler((editor, w, cx) => editor.finish(1, 0, w, cx)),
    )
    .on_action(
      cancel_input,
      cx.handler((editor, w, cx) => editor.dismiss(w, cx)),
    )
    .on_drop(
      @ui.external_paths,
      cx.listener((editor, files, w, cx) => {
        if files.paths.get(0) is Some(path) {
          editor.open(Some(path), None, w, cx)
        }
      }),
    )
    .drag_over(@ui.external_paths, (style, _, _, _) => style.bg(highlight()))
  if self.error is Some(err) {
    root.child(
      @ui.div()
      .w_full()
      .px(10.0)
      .py(7.0)
      .text_color(danger())
      .bg(header_bg())
      .flex_row()
      .items_center()
      .gap(8.0)
      .child(@ui.div().flex_1().whitespace_normal().child(err))
      .child(
        button(
          "Dismiss",
          false,
          cx.handler((editor, _, cx) => {
            editor.error = None
            cx.notify()
          }),
        ),
      ),
    )
    |> ignore
  }
  if self.loaded {
    self.grid_input(window, cx)
    let grid = @ui.div()
      .w_full()
      .flex_1()
      .min_h(0.0)
      .overflow_hidden()
      .on_mouse_down(
        Left,
        cx.listener((editor, e, w, cx) => editor.down(e, w, cx)),
      )
      .on_mouse_down(
        Right,
        cx.listener((editor, e, w, cx) => editor.down(e, w, cx)),
      )
      .child(
        @kit.DataTable::new(self.table)
        .xsmall()
        .header_row_height(30.0)
        .focus_ring(false)
        .bordered(false)
        .scrollbar_mode(Always),
      )
    root
    .child(self.toolbar(width, cx))
    .child(grid)
    .on_mouse_move(
      cx.listener((editor, e, w, cx) => {
        if editor.grid.drag is Some(_) {
          editor.drag(e.position, w, cx)
        }
      }),
    )
    .on_mouse_up(Left, cx.listener((editor, _, _, cx) => editor.up(cx)))
    |> ignore
    if self.problems && !self.issues.is_empty() {
      root.child(self.problem_list(height, cx)) |> ignore
    }
    root.child(self.status(width, cx)) |> ignore
  } else {
    root.child(
      @ui.div()
      .w_full()
      .flex_1()
      .flex_col()
      .items_center()
      .justify_center()
      .gap(15.0)
      .child(@ui.div().text_size(22.0).font_weight(600).child("Seesvee"))
      .child(
        @ui.div()
        .flex_row()
        .gap(8.0)
        .child(action_button("Open File…", OpenFile, cx, primary=true))
        .child(action_button("New Sheet", NewFile, cx)),
      )
      .child(@ui.div().text_color(muted()).child("or drop a CSV file here")),
    )
    |> ignore
  }
  if self.popup is Some(popup) {
    root.child(self.popup_view(popup, window, cx)) |> ignore
  }
  root.into_any()
}
