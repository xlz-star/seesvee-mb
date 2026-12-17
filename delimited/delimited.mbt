// 移植自 dctanner/seesvee@8df3c06f 的 src/parse.rs 及 src/editor.rs。
// Copyright (c) 2026 Damien Tanner，见 LICENSE。

///|
/// 检测到的分隔符、第一条记录的结束符与源编码。line_ending 保存实际的 LF、CR 或 CRLF 序列。
#derive(Eq, @debug.Debug)
pub(all) struct Format {
  delimiter : Char
  line_ending : String
  encoding : String
  has_bom : Bool
}

///|
/// 物理行号从 1 开始，数据行和字段从 0 开始。文件与表头问题不关联数据行，整行问题不关联单个字段。
#derive(Eq, @debug.Debug)
pub(all) struct Issue {
  line : Int32
  row : Int32?
  field : Int32?
  message : String
}

///|
/// 表头覆盖最宽记录，其余各行保持实际长度，避免因单条超宽记录给每行补空单元格。矩形视图把缺失值读作空串。
pub(all) struct Parsed {
  headers : Array[String]
  rows : Array[Array[String]]
  format : Format
  issues : Array[Issue]
  issue_count : Int32
}

///|
const MaxIssues = 10000

///|
/// 读取剪贴板时跳过诊断。读取文件时即使达到显示上限也会统计所有问题。
priv struct Diagnostics {
  issues : Array[Issue]
  mut count : Int32
}

///|
fn Diagnostics::add(
  self : Diagnostics,
  line : Int32,
  row : Int32?,
  field : Int32?,
  message : String,
) -> Unit {
  self.count += 1
  if self.count <= MaxIssues {
    self.issues.push({ line, row, field, message, })
  }
}

///|
fn Diagnostics::check_header(
  self : Diagnostics,
  line : Int32,
  names : Array[String],
) -> Unit {
  let seen = @hashset.HashSet([])
  for name in names {
    if name.is_empty() {
      continue
    }
    if seen.contains(name) {
      self.add(line, None, None, "Duplicate column name \"\{name}\"")
    } else {
      seen.insert(name)
    }
  }
}

///|
fn Diagnostics::width_issue(
  self : Diagnostics,
  line : Int32,
  row : Int32,
  expected : Int32,
  found : Int32,
  multiline : Int32?,
) -> Unit {
  if self.count >= MaxIssues {
    self.count += 1
    return
  }
  let fields = if expected == 1 { "field" } else { "fields" }
  let reason = if found > expected {
    "A value may contain an unquoted delimiter"
  } else {
    "The row may be missing delimiters"
  }
  let hint = match multiline {
    None => ""
    Some(from) =>
      " (a quoted value starting on line \{from} spans several lines, check for an unbalanced quote)"
  }
  self.add(
    line,
    Some(row),
    None,
    "Expected \{expected} \{fields}, found \{found}. \{reason}\{hint}",
  )
}

///|
/// 首条非空记录作为表头。未指定分隔符时，从逗号、制表符、分号和竖线中推断。按出现顺序保留前一万条诊断。
pub fn parse(data : Bytes, delimiter? : Char) -> Parsed {
  let diagnostics : Diagnostics = { issues: [], count: 0, }
  let (text, encoding, has_bom) = decode(data, diagnostics)
  let delimiter = match delimiter {
    Some(ch) => ch
    None => sniff_delimiter(text)
  }
  let reader = Reader::new(text, delimiter, Some(diagnostics))
  reader.skip_blanks()
  let header_line = reader.line
  let headers = if reader.pos == text.length() {
    []
  } else {
    reader.record(None, 0)
  }
  diagnostics.check_header(header_line, headers)
  let expected = headers.length()
  let mut width = expected
  let rows = []
  let mut capacity = expected
  while reader.pos < text.length() {
    reader.skip_blanks()
    if reader.pos == text.length() {
      break
    }
    let line = reader.line
    let index = rows.length()
    let row = reader.record(Some(index), capacity)
    let found = row.length()
    if found != expected {
      diagnostics.width_issue(line, index, expected, found, reader.multiline)
    }
    width = width.max(found)
    // 参考前一条记录的大小分配空间，同时避免个别超宽记录影响后续所有行。
    capacity = found.min(expected)
    rows.push(row)
  }
  for i = expected; i < width; i = i + 1 {
    headers.push("Column \{i + 1}")
  }
  {
    headers,
    rows,
    format: {
      delimiter,
      line_ending: reader.ending.unwrap_or("\n"),
      encoding,
      has_bom,
    },
    issues: diagnostics.issues,
    issue_count: diagnostics.count,
  }
}

///|
/// 读取无表头的剪贴板网格，保留空行和单个空单元格，允许省略末尾的记录结束符。
pub fn parse_tsv(text : String) -> Array[Array[String]] {
  if text.is_empty() {
    return [[""]]
  }
  let reader = Reader::new(text, '\t', None)
  let rows = []
  let mut capacity = 0
  while reader.pos < text.length() {
    let row = reader.record(None, capacity)
    capacity = row.length()
    rows.push(row)
  }
  rows
}
