package ffi

import (
	"errors"
	"net/http"
	"net/url"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"time"
	"unsafe"

	"github.com/i-am-the-slime/iris-go/aff"
	"github.com/i-am-the-slime/iris-go/eventloop"
	"github.com/wailsapp/wails/v3/pkg/application"
	"github.com/wailsapp/wails/v3/pkg/events"
)

// Application is the Wails application with the commands its File menu holds.
type Application = *app

type app struct {
	wails *application.App
	name  string
	// appCommands go in the application menu, after About; fileCommands in File.
	appCommands  []fileCommand
	fileCommands []fileCommand
	// viewCommands go at the top of View, above the standard ones.
	viewCommands []fileCommand
	// editCommands go at the end of Edit, after a line.
	editCommands []CommandItem
	// openWindows counts the windows openWindow opened and that aren't closed yet; when the
	// last one closes, the application quits.
	openWindows atomic.Int32
}

type fileCommand struct {
	label      string
	shortcut   string
	whenChosen func()
}

type Window = *application.WebviewWindow

// titleMessage starts the message a window that follows its page's title sends when the title
// changes; the rest of the message is the title.
const titleMessage = "purescript-wails:title:"

// pageBridge runs in every page after it loads. It tells Wails the page is ready for scripts, as
// Wails' own runtime would, which a page from a server of its own doesn't have; until then Wails
// holds back what ExecJS sends. It posts through the bridge Wails' runtime uses, which every page
// has, on any origin.
const pageBridge = `(() => {
  const send = (message) => {
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.external) window.webkit.messageHandlers.external.postMessage(message);
    else if (window.chrome && window.chrome.webview) window.chrome.webview.postMessage(message);
  };
  send("wails:runtime:ready");
  window.__pureScriptWailsSend = send;
})();`

// followTitle sends the page's title now and whenever it changes.
const followTitle = `(() => {
  if (window.__pureScriptWailsTitle) return;
  window.__pureScriptWailsTitle = true;
  const post = () => window.__pureScriptWailsSend("` + titleMessage + `" + document.title);
  post();
  new MutationObserver(post).observe(document.documentElement, { subtree: true, childList: true, characterData: true });
})();`

func NewApplicationImpl(name string, pages http.Handler) Application {
	created := &app{name: name, wails: application.New(application.Options{
		Name:   name,
		Assets: application.AssetOptions{Handler: pages, DisableLogging: true},
		// Not macOS's own "quit after the last window closed": to macOS a folder picker shown
		// before any window is the last window, so picking a folder quit the application before
		// it heard which. The application counts its own windows instead (openWindows).
		Mac: application.MacOptions{
			ApplicationShouldTerminateAfterLastWindowClosed: false,
		},
		RawMessageHandler: func(window application.Window, message string, _ *application.OriginInfo) {
			if title, isTitle := strings.CutPrefix(message, titleMessage); isTitle {
				window.SetTitle(title)
			}
		},
	})}
	created.setMenu()
	return created
}

// setMenu is the platform's standard menu, with the File menu's commands above Close Window.
func (application_ *app) setMenu() {
	menu := application.NewMenu()
	application_.addAppMenu(menu)
	file := menu.AddSubmenu("File")
	for _, command := range application_.fileCommands {
		chosen := command.whenChosen
		file.Add(command.label).SetAccelerator(command.shortcut).OnClick(func(*application.Context) {
			go eventloop.Turn(chosen)
		})
	}
	if len(application_.fileCommands) > 0 {
		file.AddSeparator()
	}
	file.AddRole(application.CloseWindow)
	application_.addEditMenu(menu)
	application_.addViewMenu(menu)
	menu.AddRole(application.WindowMenu)
	menu.AddRole(application.HelpMenu)
	application_.wails.Menu.Set(menu)
}

// addAppMenu is the platform's application menu, with the application's own commands after About,
// where macOS has Settings…; without any, Wails' own.
func (application_ *app) addAppMenu(menu *application.Menu) {
	if len(application_.appCommands) == 0 {
		menu.AddRole(application.AppMenu)
		return
	}
	appMenu := menu.AddSubmenu(application_.name)
	appMenu.AddRole(application.About)
	appMenu.AddSeparator()
	for _, command := range application_.appCommands {
		chosen := command.whenChosen
		appMenu.Add(command.label).SetAccelerator(command.shortcut).OnClick(func(*application.Context) {
			go eventloop.Turn(chosen)
		})
	}
	appMenu.AddSeparator()
	appMenu.AddRole(application.ServicesMenu)
	appMenu.AddSeparator()
	appMenu.AddRole(application.Hide)
	appMenu.AddRole(application.HideOthers)
	appMenu.AddRole(application.UnHide)
	appMenu.AddSeparator()
	appMenu.AddRole(application.Quit)
}

// addEditMenu is the platform's Edit menu, as Wails has it (on macOS with Speech), with the
// application's own commands at the end, after a line.
func (application_ *app) addEditMenu(menu *application.Menu) {
	if len(application_.editCommands) == 0 {
		menu.AddRole(application.EditMenu)
		return
	}
	edit := menu.AddSubmenu("Edit")
	edit.AddRole(application.Undo)
	edit.AddRole(application.Redo)
	edit.AddSeparator()
	edit.AddRole(application.Cut)
	edit.AddRole(application.Copy)
	edit.AddRole(application.Paste)
	if runtime.GOOS == "darwin" {
		edit.AddRole(application.PasteAndMatchStyle)
		edit.AddRole(application.Delete)
		edit.AddRole(application.SelectAll)
		edit.AddSeparator()
		edit.AddRole(application.SpeechMenu)
	} else {
		edit.AddRole(application.Delete)
		edit.AddSeparator()
		edit.AddRole(application.SelectAll)
	}
	edit.AddSeparator()
	for _, command := range application_.editCommands {
		command.show(edit.Add(command.label).SetAccelerator(command.shortcut))
	}
}

// addViewMenu is the platform's View menu, as Wails has it, with the application's own commands
// at the top, above a line.
func (application_ *app) addViewMenu(menu *application.Menu) {
	if len(application_.viewCommands) == 0 {
		menu.AddRole(application.ViewMenu)
		return
	}
	view := menu.AddSubmenu("View")
	for _, command := range application_.viewCommands {
		chosen := command.whenChosen
		view.Add(command.label).SetAccelerator(command.shortcut).OnClick(func(*application.Context) {
			go eventloop.Turn(chosen)
		})
	}
	view.AddSeparator()
	view.AddRole(application.Reload)
	view.AddRole(application.ForceReload)
	view.AddSeparator()
	view.AddRole(application.ResetZoom)
	view.AddRole(application.ZoomIn)
	view.AddRole(application.ZoomOut)
	view.AddSeparator()
	view.AddRole(application.ToggleFullscreen)
}

func AddViewCommandImpl(app Application, label string, shortcut string, whenChosen func()) {
	app.viewCommands = append(app.viewCommands, fileCommand{label: label, shortcut: shortcut, whenChosen: whenChosen})
	eventloop.Unlocked(app.setMenu)
}

func AddAppCommandImpl(app Application, label string, shortcut string, whenChosen func()) {
	app.appCommands = append(app.appCommands, fileCommand{label: label, shortcut: shortcut, whenChosen: whenChosen})
	eventloop.Unlocked(app.setMenu)
}

// CommandItem is a command of the Edit menu, its state kept here: the menu is made anew whenever a
// command is added, and the item shown then takes it.
type CommandItem = *editCommand

type editCommand struct {
	label      string
	shortcut   string
	whenChosen func()
	lock       sync.Mutex
	enabled    bool
	tooltip    string
	item       *application.MenuItem
}

// show makes the item the one the command is shown as, in its state; chosen while enabled, it
// does what the command does.
func (command *editCommand) show(item *application.MenuItem) {
	command.lock.Lock()
	command.item = item
	item.SetEnabled(command.enabled).SetTooltip(command.tooltip)
	command.lock.Unlock()
	item.OnClick(func(*application.Context) {
		command.lock.Lock()
		enabled := command.enabled
		command.lock.Unlock()
		if enabled {
			go eventloop.Turn(command.whenChosen)
		}
	})
}

func AddEditCommandItemImpl(app Application, label string, shortcut string, enabled bool, tooltip string, whenChosen func()) CommandItem {
	command := &editCommand{label: label, shortcut: shortcut, whenChosen: whenChosen, enabled: enabled, tooltip: tooltip}
	app.editCommands = append(app.editCommands, command)
	eventloop.Unlocked(app.setMenu)
	return command
}

func ChangeCommandImpl(command CommandItem, enabled bool, tooltip string) {
	command.lock.Lock()
	command.enabled = enabled
	command.tooltip = tooltip
	item := command.item
	command.lock.Unlock()
	if item != nil {
		eventloop.Unlocked(func() { item.SetEnabled(enabled).SetTooltip(tooltip) })
	}
}

func AddFileCommandImpl(app Application, label string, shortcut string, whenChosen func()) {
	app.fileCommands = append(app.fileCommands, fileCommand{label: label, shortcut: shortcut, whenChosen: whenChosen})
	eventloop.Unlocked(app.setMenu)
}

// WhenStartedImpl calls started on a goroutine of its own, so the main thread is free for the
// windows and dialogs it opens.
func WhenStartedImpl(app Application, started func()) {
	app.wails.Event.OnApplicationEvent(events.Common.ApplicationStarted, func(*application.ApplicationEvent) {
		go started()
	})
}

// RunImpl lets go of the event loop while the application runs, so fibers keep going.
func RunImpl[R any](stopped R, failed func(error) R, app Application) R {
	var err error
	eventloop.Unlocked(func() { err = app.wails.Run() })
	if err != nil {
		return failed(err)
	}
	return stopped
}

func QuitImpl(app Application) {
	eventloop.Unlocked(app.wails.Quit)
}

func OpenWindowImpl(app Application, title string, url string, centered bool, x int, y int, width int, height int, css string, followsPageTitle bool, insetTitleBar bool, glassStyle int) Window {
	options := application.WebviewWindowOptions{
		Title:  title,
		URL:    url,
		Width:  width,
		Height: height,
		CSS:    css,
	}
	if insetTitleBar {
		options.Mac.TitleBar = application.MacTitleBarHiddenInset
	}
	// glassStyle is a MacLiquidGlassStyle, or -1 for none. Where NSGlassEffectView is missing,
	// Wails falls back to an NSVisualEffectView: the sidebar's material, then.
	if glassStyle >= 0 {
		options.Mac.Backdrop = application.MacBackdropLiquidGlass
		options.Mac.LiquidGlass = application.MacLiquidGlass{
			Style:    application.MacLiquidGlassStyle(glassStyle),
			Material: application.NSVisualEffectMaterialSidebar,
		}
	}
	if !centered {
		options.InitialPosition = application.WindowXY
		options.X = x
		options.Y = y
	}
	options.JS = pageBridge
	if followsPageTitle {
		options.JS += followTitle
	}
	var window Window
	eventloop.Unlocked(func() {
		window = app.wails.Window.NewWithOptions(options)
		// The options' X and Y count from the screen's usable part; a frame counts from the main
		// screen's top left, as Bounds does.
		if !centered {
			window.SetBounds(application.Rect{X: x, Y: y, Width: width, Height: height})
		}
	})
	app.quitAfterLastClosed(window)
	return window
}

// quitAfterLastClosed counts the window as open until it closes, and quits the application when
// it was the last one. Dialogs aren't counted, so one shown without a window doesn't end it.
func (application_ *app) quitAfterLastClosed(window Window) {
	application_.openWindows.Add(1)
	var closed sync.Once
	window.OnWindowEvent(events.Common.WindowClosing, func(*application.WindowEvent) {
		closed.Do(func() {
			if application_.openWindows.Add(-1) == 0 {
				go application_.wails.Quit()
			}
		})
	})
}

func FrameOfImpl[F any](frame func(int) func(int) func(int) func(int) F, window Window) F {
	var bounds application.Rect
	eventloop.Unlocked(func() { bounds = window.Bounds() })
	return frameFrom(frame, bounds)
}

// WhenFrameChangesImpl reads the frame on a goroutine of its own: Wails sends window events from
// the main thread, which reading the frame needs free.
func WhenFrameChangesImpl[F any](frame func(int) func(int) func(int) func(int) F, window Window, changed func(F)) {
	callBack := func(*application.WindowEvent) {
		go func() {
			now := frameFrom(frame, window.Bounds())
			eventloop.Turn(func() { changed(now) })
		}()
	}
	window.OnWindowEvent(events.Common.WindowDidMove, callBack)
	window.OnWindowEvent(events.Common.WindowDidResize, callBack)
}

// VisibleAreasImpl waits a little for Wails to have looked at the screens, which it does as the
// application finishes launching.
func VisibleAreasImpl[F any](frame func(int) func(int) func(int) func(int) F, app Application) []F {
	var screens []*application.Screen
	eventloop.Unlocked(func() {
		for waited := 0; waited < 50; waited++ {
			if screens = app.wails.Screen.GetAll(); len(screens) > 0 {
				return
			}
			time.Sleep(20 * time.Millisecond)
		}
	})
	areas := []F{}
	for _, screen := range screens {
		area := frameFrom(frame, screen.WorkArea)
		if screen.IsPrimary {
			areas = append([]F{area}, areas...)
		} else {
			areas = append(areas, area)
		}
	}
	return areas
}

func NavigateImpl(window Window, url string) {
	eventloop.Unlocked(func() { window.SetURL(url) })
}

func RunScriptImpl(window Window, script string) {
	eventloop.Unlocked(func() { window.ExecJS(script) })
}

func ChooseFolderImpl[R any](failed func(error) R, chosen func(string) R, app Application, prompt string) R {
	folder, err := app.wails.Dialog.OpenFile().
		CanChooseDirectories(true).
		CanChooseFiles(false).
		CanCreateDirectories(true).
		SetTitle(prompt).
		SetMessage(prompt).
		PromptForSingleSelection()
	if err != nil {
		return failed(err)
	}
	return chosen(folder)
}

func ShowProblemImpl(app Application, title string, detail string) {
	app.wails.Dialog.Error().SetTitle(title).SetMessage(detail).Show()
}

func frameFrom[F any](frame func(int) func(int) func(int) func(int) F, bounds application.Rect) F {
	return frame(bounds.X)(bounds.Y)(bounds.Width)(bounds.Height)
}

func EmitImpl(app Application, name string, data string) {
	eventloop.Unlocked(func() { app.wails.Event.Emit(name, data) })
}

// pageCallsID is the binding ID pages call pageCalls.Answer by (Wails.Page's callID): fixed, so it
// doesn't depend on the Go package path Iris gives this file.
const pageCallsID uint32 = 1347639137

// CallOutcome is what an answer to a page's call comes to: the reply, or why there is none.
type CallOutcome struct {
	reply   string
	failure error
}

func AnsweredImpl(reply string) CallOutcome { return CallOutcome{reply: reply} }

func FailedImpl(why string) CallOutcome { return CallOutcome{failure: errors.New(why)} }

// pageCalls is the one service pages call: by a name, with JSON, for JSON.
type pageCalls struct {
	answer func(string) func(string) CallOutcome
}

// Answer runs the answer as a fiber on the call's goroutine, as an HTTP handler would.
func (calls *pageCalls) Answer(name string, argument string) (string, error) {
	outcome := aff.RunHere(func() CallOutcome { return calls.answer(name)(argument) })
	return outcome.reply, outcome.failure
}

func AnswerCallsImpl(app Application, answer func(string) func(string) CallOutcome) {
	application.RegisterBindingMethodID((*pageCalls).Answer, pageCallsID)
	app.wails.RegisterService(application.NewService(&pageCalls{answer: answer}))
}

// NativeWindowImpl waits a little for Wails to have made the window, which it does on the main
// thread after NewWithOptions, and then for the rest of that setup, which comes in the same turn
// of the main thread.
func NativeWindowImpl(window Window) int {
	var native unsafe.Pointer
	eventloop.Unlocked(func() {
		for waited := 0; waited < 100; waited++ {
			if native = window.NativeWindow(); native != nil {
				break
			}
			time.Sleep(20 * time.Millisecond)
		}
		application.InvokeSync(func() {})
	})
	return int(uintptr(native))
}

// ContextMenu is a right-click menu being put together, before it is added by its name.
type ContextMenu = *application.ContextMenu

func NewContextMenuImpl() ContextMenu {
	return &application.ContextMenu{Menu: application.NewMenu()}
}

func AddContextCommandImpl(menu ContextMenu, label string, shortcut string, enabled bool, tooltip string, chosen func(string)) {
	item := menu.Add(label).SetEnabled(enabled).SetTooltip(tooltip)
	if shortcut != "" {
		item.SetAccelerator(shortcut)
	}
	item.OnClick(func(context *application.Context) {
		data := contextMenuData(context.ContextMenuData())
		go eventloop.Turn(func() { chosen(data) })
	})
}

// editRoles are EditAction's, in its order.
var editRoles = []application.Role{application.Cut, application.Copy, application.Paste, application.SelectAll}

func AddEditCommandImpl(menu ContextMenu, action int) {
	menu.AddRole(editRoles[action])
}

func AddContextSeparatorImpl(menu ContextMenu) {
	menu.AddSeparator()
}

func AddContextMenuImpl(app Application, name string, menu ContextMenu) {
	app.wails.ContextMenu.Add(name, menu)
}

// contextMenuData is the data as the page gave it to Wails.Page.offerContextMenu: Wails reads it
// from the element's style, where it stands as a CSS string, quoted and URI-encoded.
func contextMenuData(raw string) string {
	quoted := strings.TrimSpace(raw)
	if len(quoted) >= 2 && quoted[0] == '"' && quoted[len(quoted)-1] == '"' {
		quoted = quoted[1 : len(quoted)-1]
	}
	data, err := url.PathUnescape(quoted)
	if err != nil {
		return quoted
	}
	return data
}

func CopyTextImpl(app Application, text string) {
	eventloop.Unlocked(func() { app.wails.Clipboard.SetText(text) })
}

// OpenHiddenWindowImpl makes a frameless, transparent window that stays hidden: Wails shows a
// window once its page loaded unless it is Hidden. It isn't counted by quitAfterLastClosed.
func OpenHiddenWindowImpl(app Application, url string, width int, height int, css string) Window {
	options := application.WebviewWindowOptions{
		URL:            url,
		Width:          width,
		Height:         height,
		CSS:            css,
		JS:             pageBridge,
		Hidden:         true,
		Frameless:      true,
		BackgroundType: application.BackgroundTypeTransparent,
	}
	options.Mac.Backdrop = application.MacBackdropTransparent
	var window Window
	eventloop.Unlocked(func() { window = app.wails.Window.NewWithOptions(options) })
	return window
}

// OpenSettingsWindowImpl makes a settings window as macOS has them: hidden until ShowWindowImpl,
// not resizable by Mark, only its close button working, its title its page's. It isn't counted by
// quitAfterLastClosed, so closing it never quits the application.
func OpenSettingsWindowImpl(app Application, title string, url string, width int, height int, css string) Window {
	options := application.WebviewWindowOptions{
		Title:                 title,
		URL:                   url,
		Width:                 width,
		Height:                height,
		CSS:                   css,
		JS:                    pageBridge + followTitle,
		Hidden:                true,
		DisableResize:         true,
		MinimiseButtonState:   application.ButtonDisabled,
		MaximiseButtonState:   application.ButtonDisabled,
		FullscreenButtonState: application.ButtonDisabled,
	}
	// The page draws no ground of its own: what is behind it is the window's (see purescript-appkit's
	// useWindowBackground for macOS's own).
	options.Mac.Backdrop = application.MacBackdropTransparent
	var window Window
	eventloop.Unlocked(func() { window = app.wails.Window.NewWithOptions(options) })
	return window
}

// ShowWindowImpl shows the window in front of the others, the one keys go to.
func ShowWindowImpl(window Window) {
	eventloop.Unlocked(func() {
		window.Show()
		window.Focus()
	})
}

func CloseWindowImpl(window Window) {
	eventloop.Unlocked(window.Close)
}

func SetFrameImpl(window Window, x int, y int, width int, height int) {
	eventloop.Unlocked(func() { window.SetBounds(application.Rect{X: x, Y: y, Width: width, Height: height}) })
}

// WhenClosedImpl tells once the window closes, on a goroutine of its own: Wails tells it from the
// main thread.
func WhenClosedImpl(window Window, closed func()) {
	var once sync.Once
	window.OnWindowEvent(events.Common.WindowClosing, func(*application.WindowEvent) {
		once.Do(func() { go eventloop.Turn(closed) })
	})
}
