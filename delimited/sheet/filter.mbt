// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Damien Tanner
// Copyright (c) 2026 xlz-star (MoonBit implementation)
// 移植自 dctanner/seesvee@8df3c06f 的 src/filter.rs 和 src/document.rs，见 ../LICENSE。

///|
/// 条件和值集合必须同时匹配。值匹配区分大小写，None 接受全部值，Some 包含空集合时拒绝所有值。
#derive(Eq, Debug)
pub(all) struct Filter {
  op : String
  value : String
  value2 : String
  values : Set[String]?
}

///|
/// 按菜单顺序列出 Filter.op 支持的名称。空名称禁用条件，仍允许勾选值。
pub let operators : Array[String] = [
  "", "Contains", "Does not contain", "Equals", "Does not equal", "Begins with",
  "Ends with", "Is empty", "Is not empty", "Greater than", "Greater than or equal to",
  "Less than", "Less than or equal to", "Between", "Not between",
]

///|
priv struct CompiledFilter {
  column : Int32
  source : Filter
  matches : (String) -> Bool
}

///|
// 点击应用前，筛选面板不能修改当前生效的选项。
fn Filter::copy(self : Filter) -> Filter {
  { ..self, values: self.values.map(set => set.copy()), }
}

///|
fn text_order(a : String, b : String) -> Int32 {
  let cmp = natural(a, b)
  if cmp == 0 {
    a.lexical_compare(b)
  } else {
    cmp
  }
}

///|
fn Filter::condition(self : Filter) -> (String) -> Bool {
  let needle = lower(self.value)
  match self.op {
    "Is empty" => s => trimmed(s).is_empty()
    "Is not empty" => s => !trimmed(s).is_empty()
    "Contains" => s => lower(s).contains(needle)
    "Does not contain" => s => !lower(s).contains(needle)
    "Begins with" => s => lower(s).has_prefix(needle)
    "Ends with" => s => lower(s).has_suffix(needle)
    "Equals" | "Does not equal" => {
      let positive = self.op == "Equals"
      let text = trimmed(needle)
      let n = number(text)
      fn(s) {
        let same = if n is Some(a) && number(trimmed(s)) is Some(b) {
          a == b
        } else {
          trimmed(lower(s)) == text
        }
        same == positive
      }
    }
    "Greater than"
    | "Greater than or equal to"
    | "Less than"
    | "Less than or equal to" => {
      let direction = if self.op.has_prefix("Greater") { 1 } else { -1 }
      let inclusive = self.op.has_suffix("or equal to")
      let n = number(trimmed(needle))
      fn(s) {
        let body = trimmed(s)
        guard !body.is_empty() else { return false }
        let cmp = match (number(body), n) {
          (Some(a), Some(b)) => a.compare(b)
          (None, None) => text_order(lower(s), needle)
          _ => return false
        }
        cmp * direction > 0 || (cmp == 0 && inclusive)
      }
    }
    "Between" | "Not between" => {
      let positive = self.op == "Between"
      let other = lower(self.value2)
      let inside : (String, StringView) -> Bool = match
        (number(trimmed(needle)), number(trimmed(other))) {
        (Some(a), Some(b)) => {
          let lo = a.min(b)
          let hi = a.max(b)
          (_, body) => number(body) is Some(x) && x >= lo && x <= hi
        }
        (None, None) => {
          let (lo, hi) = if text_order(needle, other) <= 0 {
            (needle, other)
          } else {
            (other, needle)
          }
          fn(s, body) {
            guard number(body) is None else { return false }
            let x = lower(s)
            text_order(x, lo) >= 0 && text_order(x, hi) <= 0
          }
        }
        _ => (_, _) => false
      }
      fn(s) {
        let body = trimmed(s)
        !body.is_empty() && inside(s, body) == positive
      }
    }
    _ => _ => true
  }
}

///|
fn Document::passes(
  self : Document,
  row : Int32,
  filters : Array[CompiledFilter],
) -> Bool {
  for f in filters {
    let value = self.read_cell(row, f.column)
    if f.source.values is Some(set) && !set.contains(value) {
      return false
    }
    if !(f.matches)(value) {
      return false
    }
  }
  true
}

///|
pub fn Document::has_filters(self : Document) -> Bool {
  !self.filters.is_empty()
}

///|
pub fn Document::filtered(self : Document, c : Int32) -> Bool {
  let id = self.column_id(c)
  self.filters.any(f => f.column == id)
}

///|
pub fn Document::filter(self : Document, c : Int32) -> Filter {
  let id = self.column_id(c)
  for f in self.filters {
    if f.column == id {
      return f.source.copy()
    }
  }
  { op: "", value: "", value2: "", values: None, }
}

///|
pub fn Document::set_filter(
  self : Document,
  c : Int32,
  filter : Filter,
) -> Unit {
  let id = self.column_id(c)
  self.filters.retain(f => f.column != id)
  if filter.values is Some(_) || !filter.op.is_empty() {
    let source = filter.copy()
    self.filters.push({ column: id, source, matches: source.condition(), })
  }
  self.rebuild()
}

///|
pub fn Document::clear_filters(self : Document) -> Unit {
  if self.has_filters() {
    self.filters.clear()
    self.rebuild()
  }
}

///|
#derive(Eq)
priv struct CountedValue {
  key : SortKey
  value : String
  count : Int32
}

///|
impl Compare for CountedValue with fn compare(a, b) {
  let cmp = compare_keys(a.key, b.key, 1)
  if cmp == 0 {
    a.value.lexical_compare(b.value)
  } else {
    cmp
  }
}

///|
/// 先应用其他列的筛选，再统计本列所有不同写法。只对菜单所需数量的条目排序。
pub fn Document::distinct_values(
  self : Document,
  c : Int32,
  limit : Int32,
) -> (Array[(String, Int32)], Int32) {
  let id = self.column_id(c)
  let others = self.filters.filter(f => f.column != id)
  let counts : Map[String, Int32] = Map([])
  for row in self.order {
    if self.passes(row, others) {
      let value = self.read_cell(row, id)
      counts[value] = counts.get_or_default(value, 0) + 1
    }
  }
  let total = counts.length()
  if limit <= 0 {
    return ([], total)
  }
  let heap : @priority_queue.PriorityQueue[CountedValue] = @priority_queue.from_array([],
  )
  for value, count in counts {
    let entry = CountedValue::{ key: sort_key(value), value, count, }
    if heap.length() < limit {
      heap.push(entry)
    } else if heap.peek() is Some(last) && entry < last {
      ignore(heap.pop())
      heap.push(entry)
    }
  }
  let size = heap.length()
  let out = Array::make(size, ("", 0))
  for i in 0..<size {
    let entry = heap.pop().unwrap()
    out[size - i - 1] = (entry.value, entry.count)
  }
  (out, total)
}
