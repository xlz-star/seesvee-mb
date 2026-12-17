// 序列化规则来自 dctanner/seesvee@8df3c06f 的 src/document.rs 和 src/editor.rs（MIT，Damien Tanner）。
// 直接生成编码字节，避免额外构建一份完整文档字符串。

///|
priv enum Output {
  Utf8(@buffer.Buffer)
  Utf16LE(@buffer.Buffer)
  Utf16BE(@buffer.Buffer)
  Clipboard(StringBuilder)
}

///|
fn Output::write(self : Output, text : StringView) -> Unit {
  match self {
    Utf8(out) => out.write_string_utf8(text)
    Utf16LE(out) => out.write_string_utf16le(text)
    Utf16BE(out) => out.write_string_utf16be(text)
    Clipboard(out) => out.write_view(text)
  }
}

///|
fn Output::separator(self : Output, delimiter : Char) -> Unit {
  match self {
    Utf8(out) => out.write_char_utf8(delimiter)
    Utf16LE(out) => out.write_char_utf16le(delimiter)
    Utf16BE(out) => out.write_char_utf16be(delimiter)
    Clipboard(out) => out.write_char(delimiter)
  }
}

///|
/// 一次扫描处理引号与转义。直接输出原字段片段，省去转义后的副本。
fn Output::field(
  self : Output,
  value : String,
  delimiter : Char,
  single : Bool,
) -> Unit {
  if value.is_empty() {
    // 读取文件时会跳过空白行。单独的空单元格需要加引号，重开文件时才能保留该记录。
    if single && !(self is Clipboard(_)) {
      self.write("\"\"")
    }
    return
  }
  let mut quoted = false
  let mut start = 0
  for i = 0; i < value.length(); i = i + 1 {
    let unit = value[i]
    if !quoted &&
      (unit == '"' || newline(unit) || at_delimiter(value, i, delimiter)) {
      self.separator('"')
      quoted = true
    }
    if unit == '"' {
      self.write(value[start:i + 1])
      self.separator('"')
      start = i + 1
    }
  }
  self.write(value[start:])
  if quoted {
    self.separator('"')
  }
}

///|
fn Output::rows(
  self : Output,
  rows : Int32,
  cols : Int32,
  delimiter : Char,
  ending : String,
  cell : (Int32, Int32) -> String,
) -> Unit {
  if cols == 0 {
    return
  }
  for row = 0; row < rows; row = row + 1 {
    for col = 0; col < cols; col = col + 1 {
      if col != 0 {
        self.separator(delimiter)
      }
      self.field(cell(row, col), delimiter, cols == 1)
    }
    self.write(ending)
  }
}

///|
/// 按行写出表头和指定视图，每个数据单元格调用一次 cell。
/// UTF-16 保留原字节序和 BOM，Windows-1252 转为 UTF-8 以容纳新输入的字符。
pub fn encode(
  format : Format,
  headers : Array[String],
  rows : Int32,
  cell : (Int32, Int32) -> String,
) -> Bytes {
  let cols = headers.length()
  let out = @buffer.Buffer(capacity=cols * (rows + 1))
  let writer = match format.encoding {
    "UTF-16 LE" => {
      out.write_bytesview(b"\xff\xfe")
      Utf16LE(out)
    }
    "UTF-16 BE" => {
      out.write_bytesview(b"\xfe\xff")
      Utf16BE(out)
    }
    _ => {
      if format.has_bom {
        out.write_bytesview(b"\xef\xbb\xbf")
      }
      Utf8(out)
    }
  }
  if cols > 0 {
    for i, header in headers {
      if i != 0 {
        writer.separator(format.delimiter)
      }
      writer.field(header, format.delimiter, cols == 1)
    }
    writer.write(format.line_ending)
    writer.rows(rows, cols, format.delimiter, format.line_ending, cell)
  }
  out.to_bytes()
}

///|
/// 写出不带表头的表格选区，每行末尾追加 LF。
pub fn to_tsv(
  rows : Int32,
  cols : Int32,
  cell : (Int32, Int32) -> String,
) -> String {
  let text = StringBuilder(capacity=rows * cols)
  let writer = Output::Clipboard(text)
  writer.rows(rows, cols, '\t', "\n", cell)
  text.to_string()
}
