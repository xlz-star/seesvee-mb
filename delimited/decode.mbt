// 编码策略来自 dctanner/seesvee@8df3c06f 的 src/parse.rs（MIT）。
// 由 MoonBit 标准库处理 Unicode 校验、UTF-16 字节序和代理对。

///|
/// 只在有标记时按 UTF-16 解码。读取完整码元，替换孤立代理项时保留相邻字符。
fn decode(data : Bytes, diagnostics : Diagnostics) -> (String, String, Bool) {
  let little = data.has_prefix(b"\xff\xfe")
  if little || data.has_prefix(b"\xfe\xff") {
    let units = data[2:data.length() - data.length() % 2]
    let endianness : @utf16.Endian = if little { Little } else { Big }
    let text = @utf16.decode_lossy(units, endianness~)
    return (text, if little { "UTF-16 LE" } else { "UTF-16 BE" }, true)
  }
  let bom = data.has_prefix(b"\xef\xbb\xbf")
  let start = if bom { 3 } else { 0 }
  let text = @utf8.decode(data[start:]) catch {
    @utf8.Malformed(bad) => {
      let (text, line) = decode_windows_1252(data, start, bad.start_offset())
      diagnostics.add(
        line,
        None,
        None,
        "Invalid UTF-8 byte sequence. The file was read as Windows-1252",
      )
      return (text, "Windows-1252", bom)
    }
  }
  (text, "UTF-8", bom)
}

///|
/// Windows-1252 与 Latin-1 仅在 0x80 到 0x9f 有差异。五个未分配位置保留原 C1 控制字符，便于无损恢复。
fn decode_windows_1252(
  data : Bytes,
  start : Int32,
  bad : Int32,
) -> (String, Int32) {
  let high : FixedArray[Char] = [
    '€', '\u{81}', '‚', 'ƒ', '„', '…', '†', '‡', 'ˆ', '‰', 'Š',
    '‹', 'Œ', '\u{8D}', 'Ž', '\u{8F}', '\u{90}', '‘', '’', '“', '”',
    '•', '–', '—', '˜', '™', 'š', '›', 'œ', '\u{9D}', 'ž', 'Ÿ',
  ]
  let out = StringBuilder(capacity=data.length() - start)
  let mut line = 1
  for i = start; i < data.length(); i = i + 1 {
    let b = data[i]
    if i < bad &&
      (b == b'\r' || (b == b'\n' && (i == start || data[i - 1] != b'\r'))) {
      line += 1
    }
    out.write_char(
      if b >= 0x80 && b < 0xa0 {
        high[b.to_int() - 0x80]
      } else {
        b.to_char()
      },
    )
  }
  (out.to_string(), line)
}
