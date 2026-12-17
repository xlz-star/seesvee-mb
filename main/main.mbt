///|
fn pick(app : @ui.App, suggested : String?) -> String? {
  let result = match suggested {
    None => app.choose_files(OpenFile, title="Open a delimited file")
    Some(name) => app.choose_files(SaveFile(name), title="Save As")
  }
  match result {
    Selected(paths) => paths.get(0)
    Cancelled => None
    Unavailable => {
      @dialog.show_error(
        "The system file picker is unavailable. On Linux, install zenity or kdialog.",
        title="Seesvee",
      )
      |> ignore
      None
    }
  }
}

///|
fn confirm(message : String) -> @app.Answer {
  match @dialog.ask_yes_no_cancel(message, title="Seesvee") {
    Ok({ response: Yes, .. }) => Yes
    Ok({ response: No, .. }) => No
    _ => Cancel
  }
}

///|
fn main {
  let app = @ui.App::new()
  if app.text_system().load_system_fonts() == 0 {
    println("Moonbow: 没有找到系统字体，文字不会显示")
  }
  let options = @host.WindowOptions::new(
    title="Seesvee",
    width=1120.0,
    height=720.0,
    background=@app.background,
  )
  let path = @env.args().get(1)
  @host.run(app, options, (window, app) => {
    @app.open_editor(
      window,
      app,
      path,
      suggestion => pick(app, suggestion),
      confirm,
    )
  })
}
