// 参考 dctanner/seesvee@8df3c06f 的 src/parse.rs（MIT，Damien Tanner），按 UTF-16 码元扫描 MoonBit 字符串。

///|
priv struct Reader {
  text : String
  delimiter : Char
  diagnostics : Diagnostics?
  scratch : StringBuilder
  mut line : Int32
  mut pos : Int32
  mut ending : String?
  mut multiline : Int32?
}

///|
fn Reader::new(
  text : String,
  delimiter : Char,
  diagnostics : Diagnostics?,
) -> Reader {
  {
    text,
    delimiter,
    diagnostics,
    scratch: StringBuilder(),
    line: 1,
    pos: 0,
    ending: None,
    multiline: None,
  }
}

///|
#inline
fn at_delimiter(text : String, i : Int32, delimiter : Char) -> Bool {
  if delimiter.to_int() < 0x10000 {
    text[i].to_int() == delimiter.to_int()
  } else {
    text.get_char(i) == Some(delimiter)
  }
}

///|
#inline
fn newline(unit : UInt16) -> Bool {
  unit == '\n' || unit == '\r'
}

///|
fn Reader::consume_ending(self : Reader) -> String {
  let i = self.pos
  self.line += 1
  self.pos = i + 1
  if self.text[i] == '\n' {
    "\n"
  } else if self.pos < self.text.length() && self.text[self.pos] == '\n' {
    self.pos += 1
    "\r\n"
  } else {
    "\r"
  }
}

///|
fn Reader::skip_blanks(self : Reader) -> Unit {
  while self.pos < self.text.length() && newline(self.text[self.pos]) {
    ignore(self.consume_ending())
  }
}

///|
fn Reader::issue(
  self : Reader,
  row : Int32?,
  field : Int32,
  message : String,
) -> Unit {
  if self.diagnostics is Some(log) {
    log.add(self.line, row, Some(field), message)
  }
}

///|
/// 扫描普通或损坏字段的尾部。分隔符和记录结束符交给外层循环处理，确保文件末尾的分隔符也产生空字段。
fn Reader::plain(
  self : Reader,
  row : Int32?,
  field : Int32,
  report_stray : Bool,
) -> Unit {
  let text = self.text
  let mut i = self.pos
  let mut stray = false
  while i < text.length() &&
        !newline(text[i]) &&
        !at_delimiter(text, i, self.delimiter) {
    if text[i] == '"' {
      stray = true
    }
    i += 1
  }
  if stray && report_stray {
    self.issue(row, field, "Unexpected quote inside an unquoted field")
  }
  self.pos = i
}

///|
/// 找到闭引号前先用局部偏移试读，恢复时可直接回到开引号。仅转义或尾随杂字符需要临时缓冲区。
fn Reader::quoted(self : Reader, row : Int32?, field : Int32) -> String {
  let text = self.text
  let first = self.pos + 1
  let mut segment = first
  let mut i = first
  let mut line = self.line
  while i < text.length() {
    let unit = text[i]
    if unit == '"' {
      if i + 1 < text.length() && text[i + 1] == '"' {
        self.scratch.write_view(text[segment:i + 1])
        i += 2
        segment = i
        continue
      }
      if line != self.line && self.multiline is None {
        self.multiline = Some(self.line)
      }
      self.line = line
      self.pos = i + 1
      let suffix = self.pos < text.length() &&
        !newline(text[self.pos]) &&
        !at_delimiter(text, self.pos, self.delimiter)
      if !suffix && segment == first {
        return text[first:i].to_owned()
      }
      self.scratch.write_view(text[segment:i])
      if suffix {
        self.issue(row, field, "Unexpected text after a closing quote")
        self.plain(row, field, false)
        self.scratch.write_view(text[i + 1:self.pos])
      }
      let value = self.scratch.to_string()
      self.scratch.reset()
      return value
    }
    if unit == '\r' || (unit == '\n' && text[i - 1] != '\r') {
      line += 1
    }
    i += 1
  }
  self.scratch.reset()
  self.issue(
    row, field, "Quoted field is never closed. Read as plain text to the end of the line",
  )
  self.plain(row, field, false)
  text[first - 1:self.pos].to_owned()
}

///|
fn Reader::record(
  self : Reader,
  row : Int32?,
  capacity : Int32,
) -> Array[String] {
  self.multiline = None
  let fields = Array(capacity~)
  let text = self.text
  while true {
    let start = self.pos
    if start < text.length() && text[start] == '"' {
      fields.push(self.quoted(row, fields.length()))
    } else {
      self.plain(row, fields.length(), true)
      fields.push(
        if self.pos == start {
          ""
        } else {
          text[start:self.pos].to_owned()
        },
      )
    }
    if self.pos == text.length() {
      break
    }
    if newline(text[self.pos]) {
      let ending = self.consume_ending()
      if self.ending is None {
        self.ending = Some(ending)
      }
      break
    }
    self.pos += self.delimiter.utf16_len()
  }
  fields
}
