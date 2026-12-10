# purescript-wails

Native desktop windows around web pages, with [Wails 3](https://v3.wails.io), for PureScript compiled to Go with Iris (googoo).

```purescript
main = do
  application <- newApplication (ApplicationName "Notes")
  whenStarted application do
    folder <- chooseFolder application (FolderPrompt "Where are your notes?")
    _ <- openWindow application
      { title: WindowTitle "Notes", url: Url "http://127.0.0.1:4800/"
      , width: Pixels 1200, height: Pixels 800
      , stylesheet: Stylesheet "html, body { overscroll-behavior: none; }"
      , titleSource: FollowsPageTitle
      } # liftEffect
    pure unit
  run application >>= either (show >>> log) pure
```

You get the platform's standard menu (Quit, Close Window, Undo, Cut, Copy, Paste …), light or dark like the system, and the app quits when its last window closes. With `FollowsPageTitle` the window's title is the page's `<title>`, even for a page from a server of your own.

`run` has to be called from `main`; fibers keep running while it does. The callback of `whenStarted` and `chooseFolder` are `IO` (from go-io): they run on threads of their own.

googoo's `go.mod` doesn't know Wails yet, so add it before `go build`:

```sh
googoo go -p my-app build/app
(cd build/app && go get github.com/wailsapp/wails/v3@v3.1.0)
go build -C build/app -o MyApp .
```
