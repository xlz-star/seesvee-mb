///|
priv struct FilterPanel {
  col : Int32
  x : Float
  mut op : String
  mut show_ops : Bool
  entries : Array[(String, Int32)]
  checked : Array[Bool]
  visible : Array[Int32]
  mut query : String
  scroll : @ui.ScrollHandle
  ops : @ui.ScrollHandle
}

///|
fn FilterPanel::search(self : FilterPanel, query : String) -> Unit {
  self.query = query
  let needle = query.to_lower()
  self.visible.clear()
  for i, pair in self.entries {
    if needle.is_empty() || pair.0.to_lower().contains(needle) {
      self.visible.push(i)
    }
  }
  self.scroll.scroll_to(0.0)
}

///|
fn FilterPanel::build(
  self : FilterPanel,
  editor : Editor,
  app : @ui.App,
) -> @sheet.Filter {
  let values = Set([])
  for i in self.visible {
    if self.checked[i] {
      values.insert(self.entries[i].0)
    }
  }
  {
    op: self.op,
    value: editor.first.read(app).text(),
    value2: editor.second.read(app).text(),
    values: if values.length() == self.entries.length() {
      None
    } else {
      Some(values)
    },
  }
}

///|
fn Editor::open_filter(
  self : Editor,
  col : Int32,
  x : Float,
  w : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  self.commit(cx)
  let doc = self.grid.doc
  guard col < doc.col_count() else { return }
  let filter = doc.filter(col)
  let (entries, _) = doc.distinct_values(col, doc.total_row_count())
  let panel : FilterPanel = {
    col,
    x,
    entries,
    op: filter.op,
    show_ops: false,
    visible: [],
    query: "",
    checked: entries.map(pair => {
      match filter.values {
        Some(values) => values.contains(pair.0)
        None => true
      }
    }),
    scroll: @ui.ScrollHandle::new(),
    ops: @ui.ScrollHandle::new(),
  }
  panel.search("")
  self.popup = Some(Filter(panel))
  for
    (input, text) in [
      (self.search, ""),
      (self.first, filter.value),
      (self.second, filter.value2),
    ] {
    input.update(cx.app(), (field, ic) => field.set_text(text, ic))
  }
  self.search.read(cx.app()).focus_handle().focus(w)
  cx.notify()
}

///|
fn check_box(value : Bool) -> @ui.Div {
  let box = @ui.div()
    .w(14.0)
    .h(14.0)
    .flex_none()
    .flex_row()
    .items_center()
    .justify_center()
    .rounded(3.0)
    .border(1.0)
    .border_color(if value { accent() } else { muted() })
    .text_size(11.0)
    .line_height(12.0)
    .text_color(background)
  if value {
    box.bg(accent()).child("✓") |> ignore
  }
  box
}

///|
fn condition_row(label : String) -> @ui.Div {
  @ui.div()
  .h(25.0)
  .flex_none()
  .flex_row()
  .items_center()
  .px(7.0)
  .rounded(4.0)
  .hover(style => style.bg(highlight()))
  .cursor_pointer()
  .child(if label == "" { "None" } else { label })
}

///|
fn FilterPanel::view(
  self : FilterPanel,
  editor : Editor,
  w : @ui.Window,
  cx : @ui.Context[Editor],
) -> @ui.Div {
  let doc = editor.grid.doc
  let outer = popover(self.x - 86.0, 64.0, 296.0, 482.0, w, cx).p(11.0).gap(8.0)
  let section = (text : String) => {
    @ui.div().text_size(10.5).font_weight(600).text_color(muted()).child(text)
  }
  outer
  .child(@ui.div().font_weight(600).truncate().child(doc.header(self.col)))
  .child(
    @ui.div()
    .w_full()
    .flex_row()
    .gap(7.0)
    .child(action_button("↑  Sort A → Z", Sort(1), cx).flex_1())
    .child(action_button("↓  Sort Z → A", Sort(-1), cx).flex_1()),
  )
  .child(section("FILTER BY CONDITION"))
  .child(
    condition_row(self.op)
    .id("condition")
    .border(1.0)
    .border_color(border())
    .justify_between()
    .child(
      @icons.icon(if self.show_ops { ChevronUp } else { ChevronDown }).size(
        13.0,
      ),
    )
    .on_click(
      cx.listener((_, _, _, cx) => {
        self.show_ops = !self.show_ops
        cx.notify()
      }),
    ),
  )
  |> ignore
  if self.show_ops {
    let choices = @ui.div()
      .w_full()
      .flex_1()
      .min_h(0.0)
      .flex_col()
      .overflow_y_scroll(self.ops)
    for op in @sheet.operators {
      choices.child(
        condition_row(op)
        .id("op-" + op)
        .on_click(
          cx.listener((_, _, w, cx) => {
            self.op = op
            self.show_ops = false
            if self.operands() > 0 {
              editor.first.read(cx.app()).focus_handle().focus(w)
            }
            cx.notify()
          }),
        ),
      )
      |> ignore
    }
    outer.child(choices) |> ignore
  } else {
    if self.operands() > 0 {
      let operands = @ui.div()
        .w_full()
        .flex_row()
        .gap(6.0)
        .child(@ui.div().flex_1().min_w(0.0).child(editor.first))
      if self.operands() == 2 {
        operands.child(@ui.div().flex_1().min_w(0.0).child(editor.second))
        |> ignore
      }
      outer.child(operands) |> ignore
    }
    let all = self.visible.all(i => self.checked[i]) && !self.visible.is_empty()
    let checks = @ui.div()
      .flex_row()
      .items_center()
      .h(23.0)
      .gap(7.0)
      .px(4.0)
      .id("all-values")
      .cursor_pointer()
      .child(check_box(all))
      .child("Select All")
      .on_click(
        cx.listener((_, _, _, cx) => {
          for i in self.visible {
            self.checked[i] = !all
          }
          cx.notify()
        }),
      )
    let list = @ui.div().size_full().flex_col().overflow_hidden()
      |> @ui.uniform_list(self.scroll, self.visible.length(), 24.0, (start, end) => {
        Array::makei(end - start, j => {
          let i = self.visible[start + j]
          let (value, count) = self.entries[i]
          @ui.div()
          .id("v-\{i}")
          .flex_row()
          .items_center()
          .w_full()
          .h(24.0)
          .pl(7.0)
          .pr(14.0)
          .gap(7.0)
          .cursor_pointer()
          .hover(s => s.bg(highlight()))
          .child(check_box(self.checked[i]))
          .child(
            @ui.div()
            .flex_1()
            .truncate()
            .child(if value == "" { "(Blank)" } else { display_value(value) }),
          )
          .child(
            @ui.div()
            .text_size(11.0)
            .text_color(muted())
            .child(count.to_string()),
          )
          .on_click(
            cx.listener((_, _, _, cx) => {
              self.checked[i] = !self.checked[i]
              cx.notify()
            }),
          )
        })
      })
    outer
    .child(
      @ui.div()
      .flex_row()
      .justify_between()
      .child(section("FILTER BY VALUES"))
      .child(section("\{self.entries.length()} distinct")),
    )
    .child(editor.search)
    .child(checks)
    .child(
      @ui.div()
      .flex_1()
      .w_full()
      .min_h(0.0)
      .border(1.0)
      .border_color(border())
      .rounded(5.0)
      .overflow_hidden()
      .child(list),
    )
    |> ignore
  }
  outer.child(
    @ui.div()
    .flex_row()
    .items_center()
    .gap(7.0)
    .child(action_button("Clear", ClearFilter, cx))
    .child(@ui.div().flex_1())
    .child(action_button("Cancel", Dismiss, cx))
    .child(action_button("Apply", Apply, cx, primary=true)),
  )
}

///|
fn FilterPanel::operands(self : FilterPanel) -> Int32 {
  match self.op {
    "" | "Is empty" | "Is not empty" => 0
    "Between" | "Not between" => 2
    _ => 1
  }
}
