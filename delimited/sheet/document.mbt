// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Damien Tanner
// Copyright (c) 2026 xlz-star (MoonBit implementation)
// 移植自 dctanner/seesvee@8df3c06f 的 src/document.rs、src/store.rs 和 src/editor.rs，见 ../LICENSE。

///|
priv struct Sort {
  column : Int32
  direction : Int32
}

///|
priv struct CellEdit {
  row : Int32
  column : Int32
  mut value : String
}

///|
priv enum Change {
  Cells(Array[CellEdit])
  Rename(Int32, String, String)
  Columns(Shift)
  Rows(Shift)
  Reorder(PreviousOrder)
}

///|
/// 可变表格文档。公开坐标按显示位置从 0 开始，行列标识在视图变化时保持稳定。
/// 解析结果用作只读底层存储，使用期间禁止修改原始行。
pub struct Document {
  priv rows : Array[Array[String]]
  priv edits : Map[Int64, String]
  priv mut next_row : Int32
  priv headers : Array[String]
  priv columns : Array[Int32]
  priv mut order : Array[Int32]
  priv mut view : Array[Int32]
  priv mut sort : Sort?
  priv filters : Array[CompiledFilter]
  priv past : Array[Change]
  priv mut future : Array[Change]
  priv mut saved_at : Int32?
  priv mut format : @csv.Format
}

///|
pub fn Document::new(parsed : @csv.Parsed) -> Document {
  let order = Array::makei(parsed.rows.length(), i => i)
  {
    rows: parsed.rows,
    edits: {},
    next_row: parsed.rows.length(),
    headers: parsed.headers.copy(),
    columns: Array::makei(parsed.headers.length(), i => i),
    order,
    view: order,
    sort: None,
    filters: [],
    past: [],
    future: [],
    saved_at: Some(0),
    format: parsed.format,
  }
}

///|
pub fn Document::row_count(self : Document) -> Int32 {
  self.view.length()
}

///|
pub fn Document::total_row_count(self : Document) -> Int32 {
  self.order.length()
}

///|
pub fn Document::col_count(self : Document) -> Int32 {
  self.columns.length()
}

///|
pub fn Document::row_id(self : Document, r : Int32) -> Int32 {
  self.view[r]
}

///|
pub fn Document::column_id(self : Document, c : Int32) -> Int32 {
  self.columns[c]
}

///|
pub fn Document::view_index_of(self : Document, id : Int32) -> Int32? {
  self.view.search(id)
}

///|
pub fn Document::column_index_of(self : Document, id : Int32) -> Int32? {
  self.columns.search(id)
}

///|
pub fn Document::header(self : Document, c : Int32) -> String {
  self.headers[self.column_id(c)]
}

///|
fn address(row : Int32, column : Int32) -> Int64 {
  (row.to_int64() << 32) | column.to_int64()
}

///|
fn Document::original(self : Document, row : Int32, column : Int32) -> String {
  if row < self.rows.length() && column < self.rows[row].length() {
    self.rows[row][column]
  } else {
    ""
  }
}

///|
fn Document::read_cell(self : Document, row : Int32, column : Int32) -> String {
  if !self.edits.is_empty() &&
    self.edits.get(address(row, column)) is Some(value) {
    return value
  }
  self.original(row, column)
}

///|
fn Document::write_cell(
  self : Document,
  row : Int32,
  column : Int32,
  value : String,
) -> Unit {
  let key = address(row, column)
  if value == self.original(row, column) {
    self.edits.remove(key)
  } else {
    self.edits[key] = value
  }
}

///|
pub fn Document::cell(self : Document, r : Int32, c : Int32) -> String {
  self.read_cell(self.row_id(r), self.column_id(c))
}

///|
pub fn Document::is_dirty(self : Document) -> Bool {
  self.saved_at != Some(self.past.length())
}

///|
pub fn Document::can_undo(self : Document) -> Bool {
  !self.past.is_empty()
}

///|
pub fn Document::can_redo(self : Document) -> Bool {
  !self.future.is_empty()
}

///|
/// 升序返回 1，降序返回 -1，未排序返回 0。
pub fn Document::sort_dir(self : Document, c : Int32) -> Int32 {
  if self.sort is Some(sort) && sort.column == self.column_id(c) {
    sort.direction
  } else {
    0
  }
}

///|
pub fn Document::toggle_sort(self : Document, c : Int32) -> Unit {
  let direction = match self.sort_dir(c) {
    0 => 1
    1 => -1
    _ => 0
  }
  self.set_sort(c, direction)
}

///|
/// 1 表示升序，-1 表示降序。传入 0 恢复文件顺序，与此前排序的列无关。
pub fn Document::set_sort(
  self : Document,
  c : Int32,
  direction : Int32,
) -> Unit {
  self.sort = if direction == 0 {
    None
  } else {
    Some({ column: self.column_id(c), direction: direction.compare(0), })
  }
  self.rebuild()
}

///|
// 密集整数列按文件顺序稳定入桶，桶数不超过行数。混合列、带符号零和其他数字格式使用通用比较器。
fn Document::sort_integers(
  self : Document,
  rows : Array[Int32],
  sort : Sort,
) -> Array[Int32]? {
  let first = self.read_cell(rows[0], sort.column)
  guard small_integer(first) is Some(value) else { return None }
  let keys = FixedArray::make(rows.length(), value)
  let mut lo = value
  let mut hi = value
  for i in 1..<rows.length() {
    guard small_integer(self.read_cell(rows[i], sort.column)) is Some(key) else {
      return None
    }
    lo = lo.min(key)
    hi = hi.max(key)
    if hi - lo >= rows.length() {
      return None
    }
    keys[i] = key
  }
  if lo == hi {
    return Some(rows.copy())
  }
  let offsets = FixedArray::make(hi - lo + 1, 0)
  for key in keys {
    offsets[key - lo] += 1
  }
  let mut start = 0
  for i in 0..<offsets.length() {
    let k = if sort.direction > 0 { i } else { offsets.length() - 1 - i }
    let count = offsets[k]
    offsets[k] = start
    start += count
  }
  let sorted = Array::make(rows.length(), 0)
  for i, id in rows {
    let k = keys[i] - lo
    sorted[offsets[k]] = id
    offsets[k] += 1
  }
  Some(sorted)
}

///|
// Array.sort_by 不保证稳定性。升降序均用排序前的位置打破平局，避免永久行号改变相同键的相对顺序。
fn Document::sort_rows(
  self : Document,
  rows : Array[Int32],
  sort : Sort,
) -> Array[Int32] {
  if rows.length() < 2 {
    return rows.copy()
  }
  if self.sort_integers(rows, sort) is Some(sorted) {
    return sorted
  }
  let keys = rows.mapi((i, id) => {
    (sort_key(self.read_cell(id, sort.column)), i, id)
  })
  keys.sort_by((a, b) => {
    let diff = compare_keys(a.0, b.0, sort.direction)
    if diff == 0 {
      a.1.compare(b.1)
    } else {
      diff
    }
  })
  keys.map(key => key.2)
}

///|
// 视图未经变换时共享文件顺序。原地编辑后，光标保留在原行，直到用户再次更改排序或筛选。
fn Document::rebuild(self : Document) -> Unit {
  let rows = if self.has_filters() {
    self.order.filter(row => self.passes(row, self.filters))
  } else {
    self.order
  }
  self.view = match self.sort {
    Some(sort) => self.sort_rows(rows, sort)
    None => rows
  }
}

///|
fn Document::record(self : Document, change : Change) -> Unit {
  if self.saved_at is Some(n) && n > self.past.length() {
    self.saved_at = None
  }
  self.past.push(change)
  if self.can_redo() {
    self.future = []
  }
}

///|
fn Document::edit(
  self : Document,
  r : Int32,
  c : Int32,
  value : String,
  changes : Array[CellEdit],
) -> Unit {
  let row = self.row_id(r)
  let column = self.column_id(c)
  let before = self.read_cell(row, column)
  if value != before {
    changes.push({ row, column, value: before, })
    self.write_cell(row, column, value)
  }
}

///|
pub fn Document::set_cell(
  self : Document,
  r : Int32,
  c : Int32,
  value : String,
) -> Unit {
  let changes = []
  self.edit(r, c, value, changes)
  if !changes.is_empty() {
    self.record(Cells(changes))
  }
}

///|
/// 一批编辑对应一次撤销。同一坐标多次写入时以最后一次为准。
pub fn Document::set_cells(
  self : Document,
  cells : Array[(Int32, Int32, String)],
) -> Unit {
  let changes = []
  let seen : Set[Int64] = Set([])
  for i = cells.length() - 1; i >= 0; i = i - 1 {
    let (r, c, value) = cells[i]
    if seen.insert_and_check(address(r, c)) {
      self.edit(r, c, value, changes)
    }
  }
  if !changes.is_empty() {
    self.record(Cells(changes))
  }
}

///|
/// 仅粘贴落在可见文档内的剪贴板内容。
pub fn Document::paste(
  self : Document,
  r : Int32,
  c : Int32,
  grid : Array[Array[String]],
) -> Unit {
  guard r >= 0 && c >= 0 && r < self.row_count() && c < self.col_count() else {
    return
  }
  let changes = []
  for i in 0..<grid.length().min(self.row_count() - r) {
    let line = grid[i]
    for j in 0..<line.length().min(self.col_count() - c) {
      self.edit(r + i, c + j, line[j], changes)
    }
  }
  if !changes.is_empty() {
    self.record(Cells(changes))
  }
}

///|
fn Document::apply(self : Document, change : Change, undo : Bool) -> Unit {
  match change {
    Cells(changes) =>
      for edit in changes {
        let current = self.read_cell(edit.row, edit.column)
        self.write_cell(edit.row, edit.column, edit.value)
        edit.value = current
      }
    Rename(id, before, after) =>
      self.headers[id] = if undo { before } else { after }
    Columns(shift) => self.shift_columns(shift, undo)
    Rows(shift) => {
      shift.apply(self.order, undo)
      self.sort = None
      self.rebuild()
    }
    Reorder(saved) => {
      let current = self.order
      self.order = saved.order
      saved.order = current
      self.sort = if undo { saved.sort } else { None }
      self.rebuild()
    }
  }
}

///|
pub fn Document::undo(self : Document) -> Unit {
  if self.past.pop() is Some(change) {
    self.apply(change, true)
    self.future.push(change)
  }
}

///|
pub fn Document::redo(self : Document) -> Unit {
  if self.future.pop() is Some(change) {
    self.apply(change, false)
    self.past.push(change)
  }
}

///|
/// 按显示顺序序列化当前网格，沿用源文件格式。
pub fn Document::encode(self : Document) -> Bytes {
  let headers = self.columns.map(id => self.headers[id])
  @csv.encode(self.format, headers, self.row_count(), (r, c) => self.cell(r, c))
}

///|
/// 写入成功后，将已保存的网格设为新的文件顺序。
pub fn Document::mark_saved(self : Document) -> Unit {
  if self.view != self.order {
    self.rebase_rows(self.past, true)
    self.rebase_rows(self.future, false)
  }
  self.order = self.view
  self.sort = None
  self.filters.clear()
  if self.format.encoding == "Windows-1252" {
    self.format = { ..self.format, encoding: "UTF-8", }
  }
  self.saved_at = Some(self.past.length())
}
