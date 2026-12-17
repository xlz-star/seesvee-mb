// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Damien Tanner
// Copyright (c) 2026 xlz-star (MoonBit implementation)
// 移植自 dctanner/seesvee@8df3c06f 的 src/value.rs，见 ../LICENSE。

///|
fn whitespace(c : UInt16) -> Bool {
  match c {
    9..<=13
    | 32
    | 0x85
    | 0xa0
    | 0x1680
    | 0x2000..<=0x200a
    | 0x2028
    | 0x2029
    | 0x202f
    | 0x205f
    | 0x3000 => true
    _ => false
  }
}

///|
fn trimmed(s : String) -> StringView {
  let mut start = 0
  let mut end = s.length()
  while start < end && whitespace(s[start]) {
    start += 1
  }
  while end > start && whitespace(s[end - 1]) {
    end -= 1
  }
  s[start:end]
}

///|
fn digit(c : UInt16) -> Bool {
  c >= 48 && c <= 57
}

///|
// 常见的全小写文本无需重新分配。
fn lower(s : String) -> String {
  for i in 0..<s.length() {
    let c = s[i]
    if c >= 128 {
      guard s.get_char(i) is Some(ch) else { continue }
      if ch != '\u{130}' && @unicode.to_lowercase(ch) == ch {
        continue
      }
    } else if c < 65 || c > 90 {
      continue
    }
    let out = StringBuilder(capacity=s.length())
    out.write_stringview(s[:i])
    for ch in s[i:] {
      if ch.is_ascii() {
        out.write_char(ch.to_ascii_lowercase())
      } else if ch == '\u{130}' {
        out.write_string("i\u{307}")
      } else {
        out.write_char(@unicode.to_lowercase(ch))
      }
    }
    return out.to_string()
  }
  s
}

///|
// 移除逗号前先校验分组。小数逗号和指数中的逗号都不能当作千位分隔符。
fn grouped_integer(s : StringView) -> Bool {
  let mut group = 0
  let mut first = true
  for i in 0..<s.length() {
    if digit(s[i]) {
      group += 1
    } else if s[i] == 44 {
      if group == 0 || group > 3 || (!first && group != 3) {
        return false
      }
      first = false
      group = 0
    } else {
      return !first && group == 3 && !s[i:].contains_char(',')
    }
  }
  !first && group == 3
}

///|
// 限制为九位数字，保证带符号数值和桶跨度都在 Int32 范围内。
fn small_integer(s : String) -> Int32? {
  guard !s.is_empty() else { return None }
  let negative = s[0] == 45
  let start = if negative || s[0] == 43 { 1 } else { 0 }
  guard s.length() > start && s.length() - start <= 9 else { return None }
  let mut n = 0
  for i in start..<s.length() {
    guard digit(s[i]) else { return None }
    n = n * 10 + (s[i].to_int() - 48)
  }
  if negative && n == 0 {
    None
  } else {
    Some(if negative { -n } else { n })
  }
}

///|
/// 按筛选与排序共用的规则解析有限十进制数、科学计数法、带分组的货币和百分比。
pub fn parse_number(text : String) -> Double? {
  number(trimmed(text))
}

///|
fn number(s : StringView) -> Double? {
  guard !s.is_empty() else { return None }
  let negative = s[0] == 45
  let mut start = if negative || s[0] == 43 { 1 } else { 0 }
  guard start < s.length() else { return None }
  match s[start] {
    36 | 0xa3 | 0x20ac => start += 1
    46 | 48..<=57 => ()
    _ => return None
  }
  let percent = s.has_suffix("%")
  let end = if percent { s.length() - 1 } else { s.length() }
  guard start < end else { return None }
  let body = s[start:end]
  if body.contains_char('_') {
    return None
  }
  let plain = if body.contains_char(',') {
    guard grouped_integer(body) else { return None }
    body.replace_all(old=",", new="")
  } else {
    body
  }
  let parsed = @string.parse_double(plain) catch { _ => return None }
  guard parsed.is_finite() else { return None }
  let value = if percent { parsed / 100.0 } else { parsed }
  Some(if negative { -value } else { value })
}

///|
// 两侧均已转为小写。直接比较连续数字，避免长数字超出机器整数范围。
fn natural(a : String, b : String) -> Int32 {
  let mut i = 0
  let mut j = 0
  while i < a.length() && j < b.length() {
    if digit(a[i]) && digit(b[j]) {
      while i < a.length() && a[i] == 48 {
        i += 1
      }
      while j < b.length() && b[j] == 48 {
        j += 1
      }
      let x = i
      let y = j
      while i < a.length() && digit(a[i]) {
        i += 1
      }
      while j < b.length() && digit(b[j]) {
        j += 1
      }
      if i - x != j - y {
        return (i - x).compare(j - y)
      }
      let cmp = a[x:i].lexical_compare(b[y:j])
      if cmp != 0 {
        return cmp
      }
    } else if a[i] >= 128 || b[j] >= 128 {
      // 非 ASCII 后缀按 Unicode 标量排序，避免 UTF-16 字典序将补充平面字符排在 U+E000 至 U+FFFF 前面。
      while i < a.length() && j < b.length() {
        let x = a.get_char(i).unwrap()
        let y = b.get_char(j).unwrap()
        if x != y {
          return x.compare(y)
        }
        i += x.utf16_len()
        j += y.utf16_len()
      }
    } else if a[i] != b[j] {
      return a[i].compare(b[j])
    } else {
      i += 1
      j += 1
    }
  }
  (a.length() - i).compare(b.length() - j)
}

///|
#derive(Eq)
priv enum SortKey {
  Numeric(Double)
  Text(String, String)
  Empty
}

///|
fn sort_key(s : String) -> SortKey {
  let body = trimmed(s)
  if body.is_empty() {
    Empty
  } else if number(body) is Some(n) {
    Numeric(n)
  } else {
    Text(lower(s), s)
  }
}

///|
// 排序方向只影响非空值。文本最终按原始写法定序，例如 File2 与 file02。
fn compare_keys(a : SortKey, b : SortKey, direction : Int32) -> Int32 {
  match (a, b) {
    (Empty, Empty) => 0
    (Empty, _) => 1
    (_, Empty) => -1
    (Numeric(x), Numeric(y)) => {
      let cmp = x.compare(y)
      if cmp == 0 && x == 0.0 {
        direction * x.reinterpret_as_int64().compare(y.reinterpret_as_int64())
      } else {
        direction * cmp
      }
    }
    (Numeric(_), _) => -direction
    (_, Numeric(_)) => direction
    (Text(x, raw_x), Text(y, raw_y)) => {
      let cmp = natural(x, y)
      direction * (if cmp == 0 { raw_x.lexical_compare(raw_y) } else { cmp })
    }
  }
}
