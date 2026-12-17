///|
fn save(parsed : @delimited.Parsed) -> Bytes {
  @delimited.encode(parsed.format, parsed.headers, parsed.rows.length(), (
    row,
    col,
  ) => parsed.rows[row].get(col).unwrap_or(""))
}

///|
test "delimiter inference compares consistent widths outside quotes" {
  let semicolon = @delimited.parse(b"\na;b;c\n1;2;x,y\n2;\"a,b,c;d\";e\n")
  @test.assert_eq(semicolon.format.delimiter, ';')
  @test.assert_eq(semicolon.rows, [["1", "2", "x,y"], ["2", "a,b,c;d", "e"]])
  let tabs = @delimited.parse(b"a\tb\tc,d\r1\t2\t3,4")
  @test.assert_eq(tabs.format.delimiter, '\t')
  @test.assert_eq(tabs.rows, [["1", "2", "3,4"]])
  let pipes = @delimited.parse(b"a|b\n\"x|y\n,z\"|q\n")
  @test.assert_eq(pipes.format.delimiter, '|')
  @test.assert_eq(pipes.rows, [["x|y\n,z", "q"]])
  let explicit = @delimited.parse(b"a|b\nx,y|z,w\n", delimiter=',')
  @test.assert_eq(explicit.rows, [["x", "y|z", "w"]])
  @test.assert_eq(explicit.issues[0].line, 2)
}

///|
test "blank files and single empty file records remain distinct" {
  let blank = @delimited.parse(b"\n\r\n\r")
  @test.assert_eq(blank.headers, [])
  @test.assert_eq(save(blank), b"")
  let empty = @delimited.parse(b"\"\"\r\n\"\"\r\n")
  @test.assert_eq(empty.headers, [""])
  @test.assert_eq(empty.rows, [[""]])
  @test.assert_eq(save(empty), b"\"\"\r\n\"\"\r\n")
}

///|
test "escaped quotes, embedded line endings and trailing fields survive saving" {
  let data = b"\xef\xbb\xbf\"h,h\",note,c\r\n\"s, x\",\"said \"\"hi\"\"\",\r\n,\"multi\r\nline\",3\r\n"
  let p = @delimited.parse(data)
  @test.assert_eq(p.format.encoding, "UTF-8")
  assert_true(p.format.has_bom)
  @test.assert_eq(p.format.line_ending, "\r\n")
  @test.assert_eq(p.headers, ["h,h", "note", "c"])
  @test.assert_eq(p.rows, [
    ["s, x", "said \"hi\"", ""],
    ["", "multi\r\nline", "3"],
  ])
  @test.assert_eq(p.issues, [])
  @test.assert_eq(save(p), data)
  @test.assert_eq(@delimited.parse(b"a,b,c\n,,\n1,2,").rows, [
    ["", "", ""],
    ["1", "2", ""],
  ])
}

///|
test "diagnostics use physical lines and logical data coordinates" {
  let p = @delimited.parse(
    b"\r\na,a,,\r1,a\"b,\"c\"d,\r\r2,\"m\rn\",3\r4,5,6,7,8\r9,0,1,2\r",
    delimiter=',',
  )
  @test.assert_eq(p.format.line_ending, "\r")
  @test.assert_eq(p.headers, ["a", "a", "", "", "Column 5"])
  @test.assert_eq(p.rows, [
    ["1", "a\"b", "cd", ""],
    ["2", "m\rn", "3"],
    ["4", "5", "6", "7", "8"],
    ["9", "0", "1", "2"],
  ])
  @test.assert_eq(p.issue_count, 5)
  @test.assert_eq(p.issues.map(i => (i.line, i.row, i.field)), [
    (2, None, None),
    (3, Some(0), Some(1)),
    (3, Some(0), Some(2)),
    (5, Some(1), None),
    (7, Some(2), None),
  ])
  assert_true(p.issues[0].message.contains("Duplicate column name"))
  assert_true(p.issues[1].message.contains("unquoted field"))
  assert_true(p.issues[2].message.contains("after a closing quote"))
  assert_true(p.issues[3].message.contains("starting on line 5"))
  assert_true(p.issues[4].message.contains("Expected 4 fields, found 5"))
}

///|
test "unfinished quoted field rewinds only the broken field and keeps later rows" {
  let p = @delimited.parse(
    b"a,b,c\n\"a\"\"b\",\"x\"\"y,z\r\n1,2,3\r\n4,5,6",
    delimiter=',',
  )
  @test.assert_eq(p.rows, [
    ["a\"b", "\"x\"\"y", "z"],
    ["1", "2", "3"],
    ["4", "5", "6"],
  ])
  @test.assert_eq(p.issue_count, 1)
  @test.assert_eq(p.issues[0].field, Some(1))
  @test.assert_eq(p.issues[0].line, 2)
  assert_true(p.issues[0].message.contains("never closed"))
}

///|
test "an unbalanced multiline quote identifies the start and end lines" {
  let p = @delimited.parse(b"a,b\n\"1,2\r\n3,4\n5,\"6\n7,8\n", delimiter=',')
  @test.assert_eq(p.rows, [["1,2\r\n3,4\n5,6"], ["7", "8"]])
  @test.assert_eq(p.issues[0].line, 4)
  @test.assert_eq(p.issues[0].field, Some(0))
  @test.assert_eq(p.issues[1].line, 2)
  assert_true(p.issues[1].message.contains("line 2"))
}

///|
test "UTF-16 endian markers, CR terminators and non-BMP text round trip" {
  let little = b"\xff\xfeA\x00\r\x00\x40\xd8\x00\xdc\r\x00"
  let big = b"\xfe\xff\x00A\x00\r\xd8\x40\xdc\x00\x00\r"
  for (data, encoding) in [(little, "UTF-16 LE"), (big, "UTF-16 BE")] {
    let p = @delimited.parse(data)
    @test.assert_eq(p.format.encoding, encoding)
    @test.assert_eq(p.format.line_ending, "\r")
    assert_true(p.format.has_bom)
    @test.assert_eq(p.rows, [["\u{20000}"]])
    @test.assert_eq(save(p), data)
  }
  let damaged = @delimited.parse(
    b"\xfe\xff\x00x\x00\n\xd8\x00\x00A\xdc\x00\x00",
  )
  @test.assert_eq(damaged.rows, [["\u{fffd}A\u{fffd}"]])
}

///|
test "Windows-1252 fallback reports the first bad line and saves edited UTF-8" {
  let p = @delimited.parse(b"\xef\xbb\xbfh\r\nx\r\x93caf\xe9\x94 \x80\r\n")
  @test.assert_eq(p.format.encoding, "Windows-1252")
  assert_true(p.format.has_bom)
  @test.assert_eq(p.rows, [["x"], ["“café” €"]])
  @test.assert_eq(p.issue_count, 1)
  @test.assert_eq(p.issues[0].line, 3)
  @test.assert_eq(p.issues[0].row, None)
  p.rows[1][0] += " 茶"
  let saved = @delimited.parse(save(p))
  @test.assert_eq(saved.format.encoding, "UTF-8")
  assert_true(saved.format.has_bom)
  @test.assert_eq(saved.rows[1], ["“café” € 茶"])
  @test.assert_eq(saved.issues, [])
  let latin = @delimited.parse(b"word\nna\xefve\n")
  @test.assert_eq(save(latin), b"word\nna\xc3\xafve\n")
}

///|
test "one unusually wide record keeps all fields and the original diagnostic width" {
  let data = "a,b\n1,2\n" + ",".repeat(65536) + "last\n3,4\n"
  let p = @delimited.parse(@utf8.encode(data))
  @test.assert_eq(p.issue_count, 1)
  @test.assert_eq(p.headers[65536], "Column 65537")
  @test.assert_eq(p.rows[1][65536], "last")
  @test.assert_eq(p.rows[0], ["1", "2"])
  @test.assert_eq(p.rows[2], ["3", "4"])
  let reparsed = @delimited.parse(save(p))
  @test.assert_eq(reparsed.rows[1][65536], "last")
  @test.assert_eq(reparsed.rows[2][65536], "")
  @test.assert_eq(reparsed.issue_count, 0)
}

///|
test "issue storage is bounded while totals and row data remain complete" {
  let p = @delimited.parse(
    @utf8.encode("a,b\n" + "x\n".repeat(10001) + "y,z\n"),
  )
  @test.assert_eq(p.issue_count, 10001)
  @test.assert_eq(p.issues.length(), 10000)
  @test.assert_eq(p.issues[9999].line, 10001)
  @test.assert_eq(p.rows[10001], ["y", "z"])
}

///|
test "writer visits the requested view once in order and quotes a Unicode delimiter" {
  let d = '\u{20000}'
  let format : @delimited.Format = {
    delimiter: d,
    encoding: "UTF-8",
    line_ending: "\n",
    has_bom: false,
  }
  let data = [["left\{d}right", "a\"b"], ["岳", ""]]
  let visits = []
  let encoded = @delimited.encode(format, ["x", "y"], 2, (r, c) => {
    visits.push((r, c))
    data[r][c]
  })
  @test.assert_eq(visits, [(0, 0), (0, 1), (1, 0), (1, 1)])
  @test.assert_eq(@delimited.parse(encoded, delimiter=d).rows, data)
}

///|
test "clipboard preserves first row, tabs, quotes, embedded and terminal line breaks" {
  let cells = [["same", "same"], ["x\ty", "a\"b"], ["x\r\ny", ""], ["", ""]]
  let text = @delimited.to_tsv(4, 2, (r, c) => cells[r][c])
  @test.assert_eq(text, "same\tsame\n\"x\ty\"\t\"a\"\"b\"\n\"x\r\ny\"\t\n\t\n")
  @test.assert_eq(@delimited.parse_tsv(text), cells)
  @test.assert_eq(@delimited.parse_tsv("A\r\n\r\nB\r\n"), [["A"], [""], ["B"]])
  @test.assert_eq(@delimited.parse_tsv(""), [[""]])
  @test.assert_eq(@delimited.parse_tsv("a,b\n1\t2\t"), [["a,b"], ["1", "2", ""]])
}
