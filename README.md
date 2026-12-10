# purescript-wails

Native desktop windows around web pages, with [Wails 3](https://v3.wails.io), for PureScript compiled to Go with Iris (googoo).

```purescript
main = do
  application <- newApplication (ApplicationName "Notes")
  addFileCommand application { label: MenuLabel "New Note", shortcut: Shortcut "CmdOrCtrl+N" } (log "a new note")
  whenStarted application do
    folder <- chooseFolder application (FolderPrompt "Where are your notes?")
    liftEffect do
      window <- openWindow application
        { title: WindowTitle "Notes", url: Url "http://127.0.0.1:4800/"
        , placement: Centered { width: Pixels 1200, height: Pixels 800 }
        , stylesheet: Stylesheet "html, body { overscroll-behavior: none; }"
        , titleSource: FollowsPageTitle
        }
      whenFrameChanges window \frame -> log (show frame.x <> ", " <> show frame.y)
  run application >>= either (show >>> log) pure
```

You get the platform's standard menu (Quit, Close Window, Undo, Cut, Copy, Paste …) plus your own commands in the File menu, light or dark like the system, and the app quits when its last window closes.

A window can open where it was last time: keep the frames `whenFrameChanges` gives you, and open with `Placed frame`. `visibleAreas` tells you which parts of which screens are there now, for when a screen was unplugged. `navigate` shows another URL in the window, `runScript` runs JavaScript in its page. With `FollowsPageTitle` the window's title is the page's `<title>`, even for a page from a server of your own.

`run` has to be called from `main`; fibers keep running while it does. The callback of `whenStarted` and `chooseFolder` are `IO` (from go-io): they run on threads of their own.

googoo's `go.mod` doesn't know Wails yet, so add it before `go build`:

```sh
googoo go -p my-app build/app
(cd build/app && go get github.com/wailsapp/wails/v3@v3.1.0)
go build -C build/app -o MyApp .
```
