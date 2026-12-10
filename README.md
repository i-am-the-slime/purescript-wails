# purescript-wails

Native desktop windows around web pages, with [Wails 3](https://v3.wails.io), for PureScript compiled to Go with Iris (googoo).

```purescript
main = do
  application <- newApplication (ApplicationName "Notes") (goHandler pages)
  addFileCommand application { label: MenuLabel "New Note", shortcut: Shortcut "CmdOrCtrl+N" } (log "a new note")
  whenStarted application do
    folder <- chooseFolder application (FolderPrompt "Where are your notes?")
    liftEffect do
      window <- openWindow application
        { title: WindowTitle "Notes", url: ownPage
        , placement: Centered { width: Pixels 1200, height: Pixels 800 }
        , stylesheet: Stylesheet "html, body { overscroll-behavior: none; }"
        , titleSource: FollowsPageTitle
        , titleBar: StandardTitleBar
        , backdrop: Opaque
        }
      whenFrameChanges window \frame -> log (show frame.x <> ", " <> show frame.y)
  run application >>= either (show >>> log) pure
```

You get the platform's standard menu (Quit, Close Window, Undo, Cut, Copy, Paste …) plus your own commands in the File menu, light or dark like the system, and the app quits when its last window closes.

A window can open where it was last time: keep the frames `whenFrameChanges` gives you, and open with `Placed frame`. `visibleAreas` tells you which parts of which screens are there now, for when a screen was unplugged. `navigate` shows another URL in the window, `runScript` runs JavaScript in its page. With `FollowsPageTitle` the window's title is the page's `<title>`, even for a page from a server of your own.

The window's own pages (`ownPage`, `Url "/notes/1"`) are what your handler answers, a `Handler` from go-http turned into Go's `http.Handler` with `goHandler`. Wails' runtime is served next to them, so the page and Go can talk without HTTP of their own:

```purescript
-- Go: send an event to every page, and answer the pages' calls by name.
emit application (EventName "notes:changed") (EventData (writeJSON note))
answerCalls application \(CallName name) (CallArgument json) -> case name of
  "save" -> save json <#> Right <<< CallReply
  _ -> pure (Left (CallFailure ("No " <> name)))
```

```purescript
-- The page, compiled to JavaScript, with the wails-page package: this repository, subdir: page.
main = do
  window <- inWindow
  when window $ launchAff_ do
    runtime <- loadRuntime
    _ <- onEvent runtime (EventName "notes:changed") (\(EventData json) -> log json) # liftEffect
    reply <- call runtime (CallName "save") (CallArgument "{\"text\":\"Hello\"}")
    log (show reply) # liftEffect
```

`inWindow` is false in a browser, so the same page can talk HTTP there and use the window when it is in one. A window can also show a page on the network (`Url "http://…"`); that one has no runtime.

`run` has to be called from `main`; fibers keep running while it does. The callback of `whenStarted` and `chooseFolder` are `IO` (from go-io): they run on threads of their own.

googoo's `go.mod` doesn't know Wails yet, so add it before `go build`:

```sh
googoo go -p my-app build/app
(cd build/app && go get github.com/wailsapp/wails/v3@v3.1.0)
go build -C build/app -o MyApp .
```
