// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Damien Tanner
// Copyright (c) 2026 xlz-star (MoonBit implementation)
// 移植自 dctanner/seesvee@8df3c06f 的 src/document.rs，见 ../LICENSE。

///|
// 仅移动可见行。连续选区中可能夹着隐藏行，存在间隔时要记录原始物理位置。
priv enum Place {
  Absent
  At(Int32)
  Scattered(Array[Int32])
}

///|
priv struct Shift {
  ids : Array[Int32]
  before : Place
  after : Place
}

///|
// 排序中的手动编辑也会固定整条轴的排列。撤销和重做时交换顺序，避免保存两份快照。
priv struct PreviousOrder {
  mut order : Array[Int32]
  sort : Sort?
}

///|
fn Place::remove(self : Place, axis : Array[Int32], count : Int32) -> Unit {
  let n = axis.length()
  match self {
    Absent => return
    At(at) => axis[at + count:].blit_to(axis, dst_offset=at)
    Scattered(slots) => {
      let mut dst = slots[0]
      let mut next = 1
      for src in (dst + 1)..<n {
        if next < count && src == slots[next] {
          next += 1
        } else {
          axis[dst] = axis[src]
          dst += 1
        }
      }
    }
  }
  axis.truncate(n - count)
}

///|
fn Place::insert(self : Place, axis : Array[Int32], ids : Array[Int32]) -> Unit {
  let n = axis.length()
  let count = ids.length()
  match self {
    Absent => ()
    At(at) =>
      if at == n {
        axis.append(ids)
      } else {
        axis.resize(n + count, 0)
        axis[at:n].blit_to(axis, dst_offset=at + count)
        ids[:].blit_to(axis, dst_offset=at)
      }
    Scattered(slots) => {
      axis.resize(n + count, 0)
      let mut src = n - 1
      let mut next = count - 1
      for dst = n + count - 1; dst >= slots[0]; dst = dst - 1 {
        if dst == slots[next] {
          axis[dst] = ids[next]
          next -= 1
        } else {
          axis[dst] = axis[src]
          src -= 1
        }
      }
    }
  }
}

///|
fn Shift::apply(self : Shift, axis : Array[Int32], undo : Bool) -> Unit {
  let (from, dest) = if undo {
    (self.after, self.before)
  } else {
    (self.before, self.after)
  }
  from.remove(axis, self.ids.length())
  dest.insert(axis, self.ids)
}

///|
// 请求位置属于原轴，存储位置属于移除选区之后缩短的轴。
fn selection(
  axis : Array[Int32],
  start : Int32,
  end : Int32,
  to : Int32?,
) -> Shift? {
  let start = start.max(0)
  let end = end.min(axis.length())
  guard end > start else { return None }
  let after = match to {
    None => Absent
    Some(gap) => {
      let gap = gap.clamp(min=0, max=axis.length())
      if gap >= start && gap <= end {
        return None
      }
      At(if gap > end { gap - (end - start) } else { gap })
    }
  }
  Some({ ids: axis[start:end].to_owned(), before: At(start), after, })
}

///|
pub fn Document::rename_column(
  self : Document,
  c : Int32,
  name : String,
) -> Unit {
  let id = self.column_id(c)
  let old = self.headers[id]
  if name != old {
    self.headers[id] = name
    self.record(Rename(id, old, name))
  }
}

///|
fn Document::shift_columns(self : Document, shift : Shift, undo : Bool) -> Unit {
  shift.apply(self.columns, undo)
  let count = self.filters.length()
  self.filters.retain(f => self.column_index_of(f.column) is Some(_))
  let lost_sort = self.sort is Some(sort) &&
    self.column_index_of(sort.column) is None
  if lost_sort {
    self.sort = None
  }
  if lost_sort || count != self.filters.length() {
    self.rebuild()
  }
}

///|
fn Document::change_columns(self : Document, shift : Shift) -> Unit {
  self.shift_columns(shift, false)
  self.record(Columns(shift))
}

///|
pub fn Document::insert_column(self : Document, at : Int32) -> Unit {
  let at = at.clamp(min=0, max=self.col_count())
  let mut index = self.col_count() + 1
  let mut name = "Column \{index}"
  while self.columns.any(id => self.headers[id] == name) {
    index += 1
    name = "Column \{index}"
  }
  let id = self.headers.length()
  self.headers.push(name)
  self.change_columns({ ids: [id], before: Absent, after: At(at), })
}

///|
pub fn Document::delete_columns(
  self : Document,
  start : Int32,
  end : Int32,
) -> Unit {
  if selection(self.columns, start, end, None) is Some(shift) {
    self.change_columns(shift)
  }
}

///|
pub fn Document::move_columns(
  self : Document,
  start : Int32,
  end : Int32,
  to : Int32,
) -> Unit {
  if selection(self.columns, start, end, Some(to)) is Some(shift) {
    self.change_columns(shift)
  }
}

///|
// 以后一条可见行为插入锚点。在末尾插入时紧跟最后一条可见行，位于尾部隐藏行之前。
fn Document::gap(self : Document, at : Int32) -> Int32 {
  if at < self.row_count() {
    self.order.search(self.view[at]).unwrap()
  } else if at > 0 {
    self.order.search(self.view[at - 1]).unwrap() + 1
  } else {
    self.order.length()
  }
}

///|
fn Document::physical_shift(self : Document, shift : Shift) -> Shift {
  let count = shift.ids.length()
  let before = if shift.before is At(start) {
    let first = self.gap(start)
    if self.order[first + count - 1] == shift.ids[count - 1] {
      At(first)
    } else {
      let slots = Array(capacity=count)
      for i in first..<self.order.length() {
        if self.order[i] == shift.ids[slots.length()] {
          slots.push(i)
          if slots.length() == count {
            break
          }
        }
      }
      Scattered(slots)
    }
  } else {
    Absent
  }
  let after = if shift.after is At(dest) {
    let skipped = if shift.before is At(start) && dest > start {
      count
    } else {
      0
    }
    At(self.gap(dest + skipped) - skipped)
  } else {
    Absent
  }
  { ids: shift.ids, before, after, }
}

///|
fn Document::commit_sort(self : Document, sort : Sort) -> Unit {
  self.sort = None
  if !self.has_filters() {
    self.order = self.view
    return
  }
  let sorted = self.sort_rows(self.order, sort)
  // 此前的编辑可能改变排序键但没有移动行。插回隐藏行时保留用户看到的顺序。
  let visible = Set(self.view)
  let mut next = 0
  for i, id in sorted {
    if visible.contains(id) {
      sorted[i] = self.view[next]
      next += 1
    }
  }
  self.order = sorted
}

///|
fn Document::change_rows(self : Document, shift : Shift) -> Unit {
  let previous = if self.sort is Some(sort) {
    let old = self.order
    self.commit_sort(sort)
    Some(PreviousOrder::{ order: old, sort: Some(sort), })
  } else {
    None
  }
  let physical = if self.has_filters() {
    let translated = self.physical_shift(shift)
    shift.apply(self.view, false)
    translated
  } else {
    shift
  }
  physical.apply(self.order, false)
  if previous is Some(old) {
    self.record(Reorder(old))
  } else {
    self.record(Rows(physical))
  }
}

///|
pub fn Document::insert_row(self : Document, at : Int32) -> Unit {
  let at = at.clamp(min=0, max=self.row_count())
  let id = self.next_row
  self.next_row += 1
  self.change_rows({ ids: [id], before: Absent, after: At(at), })
}

///|
pub fn Document::duplicate_rows(
  self : Document,
  start : Int32,
  end : Int32,
) -> Unit {
  let start = start.max(0)
  let end = end.min(self.row_count())
  guard end > start else { return }
  let ids = Array(capacity=end - start)
  for i in start..<end {
    let source = self.row_id(i)
    let id = self.next_row
    self.next_row += 1
    ids.push(id)
    for col in self.columns {
      let value = self.read_cell(source, col)
      if !value.is_empty() {
        self.edits[address(id, col)] = value
      }
    }
  }
  self.change_rows({ ids, before: Absent, after: At(end), })
}

///|
pub fn Document::delete_rows(
  self : Document,
  start : Int32,
  end : Int32,
) -> Unit {
  if selection(self.view, start, end, None) is Some(shift) {
    self.change_rows(shift)
  }
}

///|
pub fn Document::move_rows(
  self : Document,
  start : Int32,
  end : Int32,
  to : Int32,
) -> Unit {
  if selection(self.view, start, end, Some(to)) is Some(shift) {
    self.change_rows(shift)
  }
}

///|
// 保存筛选或排序后的视图会改变结构编辑的坐标系。只需将两个方向上最近的行编辑改为顺序交换，跨过它后更早的增量仍适用。
fn Document::rebase_rows(
  self : Document,
  history : Array[Change],
  undo : Bool,
) -> Unit {
  for i = history.length() - 1; i >= 0; i = i - 1 {
    match history[i] {
      Rows(shift) => {
        let order = self.order.copy()
        shift.apply(order, undo)
        history[i] = Reorder({ order, sort: None, })
        return
      }
      Reorder(_) => return
      _ => ()
    }
  }
}
