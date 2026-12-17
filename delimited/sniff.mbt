// 分隔符优先级沿用 dctanner/seesvee@8df3c06f 的 src/parse.rs（MIT）。

///|
/// 各候选使用同一批非空记录，比较众数列宽的出现次数即可比较一致性。一次扫描至多 100 条记录或 64 KiB，统计四组直方图。
fn sniff_delimiter(text : String) -> Char {
  let candidates : FixedArray[Char] = [',', '\t', ';', '|']
  let frequencies : FixedArray[Map[Int32, Int32]] = FixedArray::makei(4, _ => {
    Map([])
  })
  let widths = FixedArray::make(4, 1)
  fn finish_record() -> Unit {
    for i = 0; i < 4; i = i + 1 {
      let counts = frequencies[i]
      let width = widths[i]
      counts[width] = counts.get_or_default(width, 0) + 1
      widths[i] = 1
    }
  }
  let mut quoted = false
  let mut content = false
  let mut lines = 0
  let mut bytes = 0
  for ch in text {
    if bytes >= 65536 {
      break
    }
    bytes += match ch.to_int() {
      _..<0x80 => 1
      _..<0x800 => 2
      _..<0x10000 => 3
      _ => 4
    }
    if ch == '"' {
      quoted = !quoted
    } else if !quoted {
      match ch {
        '\r' | '\n' => {
          if content {
            finish_record()
            content = false
            lines += 1
            if lines == 100 {
              break
            }
          }
          continue
        }
        ',' => widths[0] += 1
        '\t' => widths[1] += 1
        ';' => widths[2] += 1
        '|' => widths[3] += 1
        _ => ()
      }
    }
    content = true
  }
  if content {
    finish_record()
  }
  let mut delimiter = ','
  let mut best_count = 0
  let mut best_width = 1
  for i = 0; i < 4; i = i + 1 {
    let mut mode = 1
    let mut frequency = 0
    for width, count in frequencies[i] {
      if count > frequency || (count == frequency && width > mode) {
        mode = width
        frequency = count
      }
    }
    if mode > 1 &&
      (frequency > best_count || (frequency == best_count && mode > best_width)) {
      delimiter = candidates[i]
      best_count = frequency
      best_width = mode
    }
  }
  delimiter
}
