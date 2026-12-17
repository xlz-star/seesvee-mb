// 移植自 https://github.com/dctanner/seesvee 的 8df3c06f 版。
// Copyright (c) 2026 Damien Tanner，MIT，见 ../LICENSE。

///|
pub(all) enum Answer {
  Yes
  No
  Cancel
}

///|
#borrow(from, dest)
extern "C" fn replace_file(from : Bytes, dest : Bytes) -> Int32 = "seesvee_replace"

///|
fn atomic_save(path : String, bytes : Bytes) -> Unit raise {
  // 独占创建同目录临时文件，避免覆盖残留文件或跟随符号链接。
  let tmp = path + ".seesvee-tmp"
  let file = @fs.create(tmp, allow_existing=false, permission=0o600)
  errdefer (@fs.remove_file(tmp) catch { _ => () })
  (fn() -> Unit raise {
    defer file.close()
    file.write(bytes[:])
    file.sync()
  })()
  let code = replace_file(
    @utf8.encode(tmp + "\u{0}"),
    @utf8.encode(path + "\u{0}"),
  )
  if code != 0 {
    fail("Could not replace the destination (OS error \{code})")
  }
}

///|
fn modified_at(path : String) -> @fs.Timestamp? {
  Some(@fs.mtime(path)) catch {
    _ => None
  }
}

///|
fn Editor::name(self : Editor) -> String {
  guard self.path is Some(path) else { return "Untitled.csv" }
  let start = path
    .rev_find("/")
    .unwrap_or(-1)
    .max(path.rev_find("\\").unwrap_or(-1)) +
    1
  path[start:].to_owned()
}

///|
fn Editor::save(self : Editor, as_new : Bool, cx : @ui.Context[Editor]) -> Bool {
  guard self.loaded else { return false }
  let doc = self.grid.doc
  let path = if as_new || self.path is None {
    (self.pick)(Some(self.name()))
  } else {
    self.path
  }
  guard path is Some(dest) else { return false }
  if @fs.path_exists(dest) && doc.row_count() < doc.total_row_count() {
    guard (self.confirm)(
        "Only \{doc.row_count()} of \{doc.total_row_count()} rows are visible. Replace \{dest} with just these rows?",
      )
      is Yes else {
      return false
    }
  }
  if Some(dest) == self.path && self.modified is Some(then) {
    let now = modified_at(dest)
    if now != Some(then) {
      guard (self.confirm)("This file has changed on disk. Overwrite it?")
        is Yes else {
        return false
      }
    }
  }
  atomic_save(dest, doc.encode()) catch {
    e => {
      self.error = Some("Unable to save \{dest} — \{e}")
      cx.notify()
      return false
    }
  }
  doc.mark_saved()
  self.path = Some(dest)
  self.modified = modified_at(dest)
  if self.format.encoding == "Windows-1252" {
    self.format = { ..self.format, encoding: "UTF-8", }
  }
  self.error = None
  self.problems = false
  self.issues = []
  self.issue_count = 0
  self.grid.invalid.clear()
  self.sync(cx)
  true
}

///|
fn Editor::can_leave(self : Editor, cx : @ui.Context[Editor]) -> Bool {
  self.commit(cx)
  @ui.can_leave_documents(
    [self],
    e => e.loaded && e.grid.doc.is_dirty(),
    (_, e) => {
      match
        (e.confirm)(
          "Save changes to \{e.name()}? Choosing No discards the unsaved changes.",
        ) {
        Yes => Save
        No => Discard
        Cancel => Cancel
      }
    },
    save=e => e.save(false, cx),
  )
}

///|
fn Editor::open(
  self : Editor,
  path : String?,
  delim : Char?,
  window : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  guard self.can_leave(cx) else { return }
  let started = cx.app().now()
  let parsed = match path {
    None => @csv.parse(b"A,B,C\n,,\n")
    Some(file) => {
      let data = @fs.read_file(file) catch {
        e => {
          self.error = Some("Unable to open \{file} — \{e}")
          cx.notify()
          return
        }
      }
      match delim {
        Some(ch) => @csv.parse(data, delimiter=ch)
        None if file.to_lower().has_suffix(".tsv") =>
          @csv.parse(data, delimiter='\t')
        None => @csv.parse(data)
      }
    }
  }
  self.load(parsed, path, window, cx)
  self.elapsed = if path is Some(_) {
    Some((cx.app().now() - started).to_int())
  } else {
    None
  }
}

///|
fn Editor::load(
  self : Editor,
  parsed : @csv.Parsed,
  path : String?,
  window : @ui.Window,
  cx : @ui.Context[Editor],
) -> Unit {
  self.loaded = true
  self.path = path
  self.modified = path.bind(modified_at)
  self.error = None
  self.popup = None
  self.problems = !parsed.issues.is_empty()
  self.issue_scroll.scroll_to(0.0)
  self.issues = parsed.issues
  self.issue_count = parsed.issue_count
  self.format = parsed.format
  let grid = self.grid
  grid.doc = @sheet.Document::new(parsed)
  grid.invalid.clear()
  for issue in parsed.issues {
    if issue.row is Some(row) && row < grid.doc.row_count() {
      grid.invalid.insert(grid.doc.row_id(row))
    }
  }
  grid.widths.clear()
  grid.selection = Some(selection(0, 0))
  grid.drag = None
  grid.edit = None
  grid.preedit = ""
  for c in 0..<grid.doc.col_count() {
    grid.widths[grid.doc.column_id(c)] = grid.preferred_width(c, 120)
  }
  self.sync(cx)
  self.reveal(0, 0, window, cx)
  self.focus.focus(window)
}
