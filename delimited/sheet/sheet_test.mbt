// SPDX-License-Identifier: MIT
// Copyright (c) 2026 xlz-star

///|
fn doc(bytes : Bytes) -> @sheet.Document {
  @sheet.Document::new(@csv.parse(bytes, delimiter=','))
}

///|
fn column(d : @sheet.Document, c : Int32) -> Array[String] {
  Array::makei(d.row_count(), r => d.cell(r, c))
}

///|
fn condition(
  op : String,
  value : String,
  value2~ : String = "",
) -> @sheet.Filter {
  { op, value, value2, values: None, }
}

///|
test "currency, grouping, exponents and percentages share one numeric grammar" {
  assert_eq(@sheet.parse_number("\u{a0}-€1,234.50\t"), Some(-1234.5))
  assert_eq(@sheet.parse_number("+£5e-1"), Some(0.5))
  assert_eq(@sheet.parse_number(".5%"), Some(0.005))
  assert_eq(@sheet.parse_number("$1,234,000%"), Some(12340.0))
  for
    s in [
      "1,23", "123,456,7", "1.1,000", "1_000", "1e500", "NaN", "-inf", "", "  ",
    ] {
    assert_eq(@sheet.parse_number(s), None)
  }
}

///|
test "stable sort keeps blanks last in either direction and cycles back to physical order" {
  let d = doc(
    b"key,id\nfile10,A\n,B\n10,C\nFile02,D\n  ,E\n$2,F\n2.0,G\nfile2a,H\n",
  )
  d.toggle_sort(0)
  assert_eq(column(d, 1), ["F", "G", "C", "D", "H", "A", "B", "E"])
  d.toggle_sort(0)
  assert_eq(column(d, 1), ["A", "H", "D", "C", "F", "G", "B", "E"])
  d.toggle_sort(0)
  assert_eq(column(d, 1), ["A", "B", "C", "D", "E", "F", "G", "H"])
  d.set_sort(0, -1)
  d.set_sort(1, 0)
  assert_eq(d.sort_dir(0), 0)
  assert_eq(d.cell(1, 1), "B")
  assert_false(d.is_dirty())
}

///|
test "integer ties stay in file order with filtering, sparse keys and signed zero" {
  let d = doc(b"key,id\n01,A\n-1,B\n+1,C\n0,D\n-1,E\n")
  d.set_sort(0, -1)
  assert_eq(column(d, 1), ["A", "C", "D", "B", "E"])
  d.set_filter(1, condition("Does not equal", "B"))
  d.set_sort(0, 1)
  assert_eq(column(d, 1), ["E", "D", "A", "C"])
  d.set_cell(2, 0, "-0")
  d.set_sort(0, 1)
  assert_eq(column(d, 1), ["E", "A", "D", "C"])
  d.set_cell(0, 0, "999999999")
  d.set_cell(1, 0, "-999999999")
  d.set_sort(0, 1)
  assert_eq(column(d, 1), ["A", "D", "C", "E"])
  d.set_sort(0, 0)
  assert_eq(column(d, 1), ["A", "C", "D", "E"])
}

///|
test "supplementary characters sort by scalar and preserve the following case mapping" {
  let d = doc(b"v\n1\n2\n3\n")
  d.paste(0, 0, [["𠀀Y"], ["Ａ"], ["𠀀x"]])
  d.toggle_sort(0)
  assert_eq(column(d, 0), ["Ａ", "𠀀x", "𠀀Y"])
  d.set_filter(0, condition("Equals", "𠀀y"))
  assert_eq(column(d, 0), ["𠀀Y"])
}

///|
test "every condition handles blanks and mixed types with natural text bounds" {
  let d = doc(b"v\nA2\na10\n  \n2.0\n50%\n")
  d.set_cell(2, 0, "\u{2003}")
  let cases : Array[(@sheet.Filter, Array[String])] = [
    (condition("Contains", "A"), ["A2", "a10"]),
    (condition("Does not contain", "2"), ["a10", "\u{2003}", "50%"]),
    (condition("Equals", " 2"), ["2.0"]),
    (condition("Does not equal", "a2 "), ["a10", "\u{2003}", "2.0", "50%"]),
    (condition("Begins with", "a1"), ["a10"]),
    (condition("Ends with", "%"), ["50%"]),
    (condition("Is empty", ""), ["\u{2003}"]),
    (condition("Is not empty", ""), ["A2", "a10", "2.0", "50%"]),
    (condition("Greater than", "A3"), ["a10"]),
    (condition("Greater than or equal to", "2"), ["2.0"]),
    (condition("Less than", "1"), ["50%"]),
    (condition("Less than or equal to", "A2"), ["A2"]),
    (condition("Between", "2", value2=".5"), ["2.0", "50%"]),
    (condition("Not between", "A10", value2="a2"), ["2.0", "50%"]),
  ]
  for (filter, expected) in cases {
    d.set_filter(0, filter)
    assert_eq(column(d, 0), expected, msg=filter.op)
  }
  d.clear_filters()
  d.set_cell(0, 0, "École")
  d.set_filter(0, condition("Equals", " ÉCOLE"))
  assert_eq(column(d, 0), ["École"])
}

///|
test "checklist combines with a condition, ignores its own filter for counts and isolates draft sets" {
  let d = doc(
    b"category,item\nx,item10\nx,item2\ny,item2\nx,item2\nx,ITEM1\nx,\n",
  )
  let selected = Set(["item2", "ITEM1"])
  d.set_filter(0, condition("Equals", "X"))
  d.set_filter(1, {
    op: "Ends with",
    value: "2",
    value2: "",
    values: Some(selected),
  })
  assert_eq(column(d, 1), ["item2", "item2"])
  selected.clear()
  d.filter(1).values.unwrap().clear()
  assert_eq(d.distinct_values(0, 2), ([("x", 2), ("y", 1)], 2))
  assert_eq(d.distinct_values(1, 2), ([("ITEM1", 1), ("item2", 2)], 4))
  assert_eq(d.distinct_values(1, 0), ([], 4))
  d.set_filter(1, { op: "", value: "", value2: "", values: Some(selected), })
  assert_eq(d.row_count(), 0)
  assert_true(d.filtered(1))
  d.set_filter(1, condition("", ""))
  assert_false(d.filtered(1))
  assert_eq(d.row_count(), 5)
  assert_false(d.is_dirty())
}

///|
test "paste clips to the view and one undo targets the edited IDs after resorting" {
  let parsed = @csv.parse(b"k,a,b\ny,1\nx,2,3\ny,4,5\n")
  let d = @sheet.Document::new(parsed)
  d.set_filter(0, condition("Equals", "y"))
  d.set_sort(1, -1)
  d.paste(0, 1, [["40", "50", "ignored"], ["10", "20"], ["ignored"]])
  assert_eq(d.encode(), b"k,a,b\ny,40,50\ny,10,20\n")
  d.clear_filters()
  d.set_sort(0, 0)
  assert_eq(column(d, 2), ["20", "3", "50"])
  d.undo()
  assert_eq(column(d, 2), ["", "3", "5"])
  assert_false(d.is_dirty())
  assert_false(d.can_undo())
  d.redo()
  assert_eq(column(d, 1), ["10", "2", "40"])
  assert_eq(parsed.rows[0], ["y", "1"])
}

///|
test "last write wins, unchanged batches preserve redo and a branch invalidates a later save" {
  let d = doc(b"v\na\nb\n")
  d.set_cells([(1, 0, "first"), (0, 0, "x"), (1, 0, "last")])
  d.mark_saved()
  d.undo()
  assert_eq(column(d, 0), ["a", "b"])
  d.set_cells([(0, 0, "temp"), (0, 0, "a")])
  d.move_rows(0, 1, 1)
  d.delete_columns(0, 0)
  assert_true(d.can_redo())
  d.redo()
  assert_eq(column(d, 0), ["x", "last"])
  assert_false(d.is_dirty())
  d.undo()
  d.set_cell(0, 0, "branch")
  assert_true(d.is_dirty())
  assert_false(d.can_redo())
}

///|
test "filtered multirow moves preserve hidden gaps in both directions" {
  let d = doc(b"k,v\nh,0\nv,a\nh,1\nv,b\nh,2\nv,c\nh,3\nv,d\nh,4\n")
  let first = d.row_id(1)
  let last = d.row_id(8)
  d.set_filter(0, condition("Equals", "v"))
  assert_eq(d.view_index_of(last), None)
  d.move_rows(0, 2, 4)
  assert_eq(d.view_index_of(first), Some(2))
  d.clear_filters()
  assert_eq(column(d, 1), ["0", "1", "2", "c", "3", "d", "a", "b", "4"])
  d.undo()
  assert_eq(column(d, 1), ["0", "a", "1", "b", "2", "c", "3", "d", "4"])
  d.redo()
  d.set_filter(0, condition("Equals", "v"))
  d.move_rows(2, 4, 0)
  assert_eq(column(d, 1), ["a", "b", "c", "d"])
  d.delete_rows(1, 4)
  assert_eq(column(d, 1), ["a"])
  assert_eq(d.total_row_count(), 6)
  d.undo()
  d.clear_filters()
  assert_eq(column(d, 1), ["0", "1", "2", "a", "b", "c", "3", "d", "4"])
}

///|
test "structural changes in sorted views commit display order and undo restores the sort" {
  let d = doc(b"k,n\nv,3\nh,2\nv,1\nv,4\n")
  d.set_filter(0, condition("Equals", "v"))
  d.toggle_sort(1)
  d.move_rows(2, 3, 0)
  assert_eq(column(d, 1), ["4", "1", "3"])
  assert_eq(d.sort_dir(1), 0)
  d.undo()
  assert_eq(column(d, 1), ["1", "3", "4"])
  assert_eq(d.sort_dir(1), 1)
  d.redo()
  d.clear_filters()
  assert_eq(column(d, 1), ["4", "1", "2", "3"])
  d.duplicate_rows(0, 2)
  assert_not_eq(d.row_id(0), d.row_id(2))
  d.set_cell(2, 1, "copy")
  assert_eq(column(d, 1), ["4", "1", "copy", "1", "2", "3"])
  d.undo()
  d.undo()
  d.insert_row(1)
  assert_eq(column(d, 1), ["4", "", "1", "2", "3"])
}

///|
test "moving a column carries the filter and sort, deleting it clears both" {
  let d = doc(b"k,n,Column 4\nx,3,C\ny,2,B\nx,1,A\n")
  let id = d.column_id(0)
  d.insert_column(3)
  assert_eq(d.header(3), "Column 5")
  d.rename_column(3, "note")
  d.set_cell(2, 3, "new")
  d.set_filter(0, condition("Equals", "x"))
  d.toggle_sort(0)
  d.move_columns(0, 2, 4)
  assert_eq(d.column_index_of(id), Some(2))
  assert_true(d.filtered(2))
  assert_eq(d.sort_dir(2), 1)
  assert_eq(d.encode(), b"Column 4,note,k,n\nC,,x,3\nA,new,x,1\n")
  d.delete_columns(1, 3)
  assert_eq(d.column_index_of(id), None)
  assert_false(d.has_filters())
  assert_eq(d.row_count(), 3)
  assert_eq(d.encode(), b"Column 4,n\nC,3\nB,2\nA,1\n")
  for _ in 0..<5 {
    d.undo()
  }
  assert_eq(d.encode(), b"k,n,Column 4\nx,3,C\ny,2,B\nx,1,A\n")
  assert_false(d.is_dirty())
}

///|
test "save preserves format, quotes edits and rebases adjacent row deltas on both history stacks" {
  let d = @sheet.Document::new(
    @csv.parse(b"k;n\r\nx;2\r\ny;3\r\nx;1\r\n", delimiter=';'),
  )
  d.insert_row(2)
  d.set_cell(2, 0, "z")
  d.delete_rows(1, 3)
  d.undo()
  d.set_filter(0, condition("Equals", "x"))
  d.set_sort(1, 1)
  let saved = b"k;n\r\nx;1\r\nx;2\r\n"
  assert_eq(d.encode(), saved)
  d.mark_saved()
  assert_eq(d.total_row_count(), 2)
  assert_false(d.has_filters())
  assert_eq(d.sort_dir(1), 0)
  d.redo()
  assert_eq(column(d, 1), ["2", "1"])
  d.undo()
  assert_eq(d.encode(), saved)
  assert_false(d.is_dirty())
  d.undo()
  d.undo()
  assert_eq(column(d, 1), ["2", "3", "1"])
  d.redo()
  d.redo()
  assert_eq(d.encode(), saved)
  d.set_cell(0, 0, "a;\"b\n")
  assert_eq(d.encode(), b"k;n\r\n\"a;\"\"b\n\";1\r\nx;2\r\n")
}

///|
test "empty views allow insertion, editing, and deletion of the last row or column" {
  let d = doc(b"")
  d.insert_column(0)
  d.set_filter(0, condition("Is not empty", ""))
  d.insert_row(0)
  d.set_cell(0, 0, "a")
  assert_eq(d.encode(), b"Column 1\na\n")
  d.delete_rows(0, 1)
  assert_eq(d.encode(), b"Column 1\n")
  d.delete_columns(0, 1)
  assert_eq(d.encode(), b"")
  d.undo()
  d.undo()
  assert_eq(d.encode(), b"Column 1\na\n")
}
