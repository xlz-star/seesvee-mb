///|
test "capture editor scenes for desktop review" {
  guard @env.get_env_var("SEESVEE_CHECK_DIR") is Some(dir) else { return }
  let rig = rig(path=dir + "/upstream/samples/people.csv")
  fn shot(name : String, w : Int32, h : Int32) -> Unit raise {
    for _ in 0..<3 {
      rig.window.render_root(Float::from_int(w), Float::from_int(h), 1.0)
      |> ignore
    }
    let pixels = @gpu.render_offscreen(
      rig.window.scene(),
      rig.window.atlas(),
      background,
      w.reinterpret_as_uint(),
      h.reinterpret_as_uint(),
    )
    @fs.write_file(dir + "/" + name + ".rgba", pixels[:])
  }
  rig.click(rig.header(5))
  let cell = rig.box(5, 2)
  rig.click({ x: cell.x + 12.0, y: cell.y + 10.0, })
  let city = rig.box(0, 4)
  rig.click({ x: city.right() - 17.0, y: city.y - 15.0, })
  shot("filter", 1120, 720)
  shot("compact", 460, 390)
  rig.key("escape")
  rig.key("enter")
  shot("edit", 1120, 720)
  rig.key("escape")
  rig.window.set_appearance(Dark)
  rig.editor.update(rig.app, (editor, cx) => {
    editor.open(
      Some(dir + "/upstream/samples/broken.csv"),
      None,
      rig.window,
      cx,
    )
  })
  shot("issues", 1120, 720)
}
