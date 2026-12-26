# Seesvee

CSV 与 TSV 编辑器。

> 本项目用 [Moonbow](https://github.com/xlz-star/moonbow)（mb）框架改写自 [dctanner/seesvee](https://github.com/dctanner/seesvee)。原版使用 Rust 和 GPUI，这一版使用 MoonBit。

## 功能

- 自动识别逗号、分号、制表符和竖线分隔，也可以指定分隔符重新打开
- 编辑单元格，增删行列，重命名列，支持撤销和重做
- 按列排序，按条件或按值筛选
- 列出文件里的格式问题，点击可以跳到对应位置
- 能读 UTF-8、UTF-16 和 Windows-1252，Windows-1252 文件保存时转为 UTF-8

## 运行

先安装 [MoonBit 工具链](https://www.moonbitlang.com/download/)、Node.js 和系统的 C 编译器，然后在仓库根目录执行：

```sh
moon run main
moon run main -- data.csv   # 直接打开文件
```

Linux 上选择文件需要桌面门户（xdg-desktop-portal）或 zenity。

项目使用 Moonbow 0.13。装了它的命令行工具 [mb](https://github.com/xlz-star/moonbow/tree/main/cli)（0.14.0 以上）的话，也可以用：

```sh
mb run     # 运行
mb build   # 打包成桌面应用，macOS 上是 _build/macos/release/ 里的 .app
```

目前只在 macOS 上验证过构建、测试和运行。`cmd/` 下有安卓、iOS、鸿蒙的入口代码，但没有配套的原生工程，还不能直接打包。

## 和原版的关系

基于原版的 [8df3c06f](https://github.com/dctanner/seesvee/tree/8df3c06f) 版改写。界面、表格交互、文件处理和测试用例改编自原版。没有包含原版的 Rust 库和应用图标。

这是独立维护的改写版，这一版的问题请提到本仓库，不要打扰原作者。

## 许可证

MIT，与原版相同，原作者的版权声明见 [LICENSE](LICENSE)。依赖的许可证见 [NOTICE](NOTICE) 和 [licenses/](licenses/)。
