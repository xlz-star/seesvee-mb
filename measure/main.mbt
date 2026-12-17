///|
fn main {
  let path = @env.args()[1]
  let app = @ui.App::new()
  let start = app.now()
  let data = try! @fs.read_file(path)
  let read = app.now()
  let parsed = @csv.parse(data)
  let parse = app.now()
  let doc = @sheet.Document::new(parsed)
  let ready = app.now()
  doc.toggle_sort(3)
  let numeric = app.now()
  doc.set_sort(1, 1)
  let text = app.now()
  let (_, count) = doc.distinct_values(2, 5000)
  let distinct = app.now()
  let encoded = doc.encode()
  let encode = app.now()
  doc.move_rows(5, 6, 0)
  let moved = app.now()
  println(
    "rows=\{doc.row_count()} bytes=\{encoded.length()} distinct=\{count} read=\{read-start} parse=\{parse-read} numeric=\{numeric-ready} text=\{text-numeric} distinct=\{distinct-text} encode=\{encode-distinct} move=\{moved-encode}",
  )
  if @env.args().get(2) is Some(file) {
    try! @fs.write_file(file, encoded[:])
  }
}
