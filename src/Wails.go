package ffi

import (
	"strings"

	"github.com/i-am-the-slime/iris-go/eventloop"
	"github.com/wailsapp/wails/v3/pkg/application"
	"github.com/wailsapp/wails/v3/pkg/events"
)

type Application = *application.App

type Window = *application.WebviewWindow

// titleMessage starts the message a window that follows its page's title sends when the title
// changes; the rest of the message is the title.
const titleMessage = "purescript-wails:title:"

// followTitle sends the page's title now and whenever it changes. Wails runs it after every
// navigation; it posts through the same bridge Wails' own runtime uses, which every page has, on
// any origin.
const followTitle = `(() => {
  if (window.__pureScriptWailsTitle) return;
  window.__pureScriptWailsTitle = true;
  const send = (message) => {
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.external) window.webkit.messageHandlers.external.postMessage(message);
    else if (window.chrome && window.chrome.webview) window.chrome.webview.postMessage(message);
  };
  const post = () => send("` + titleMessage + `" + document.title);
  post();
  new MutationObserver(post).observe(document.documentElement, { subtree: true, childList: true, characterData: true });
})();`

func NewApplicationImpl(name string) Application {
	return application.New(application.Options{
		Name: name,
		Mac: application.MacOptions{
			ApplicationShouldTerminateAfterLastWindowClosed: true,
		},
		RawMessageHandler: func(window application.Window, message string, _ *application.OriginInfo) {
			if title, isTitle := strings.CutPrefix(message, titleMessage); isTitle {
				window.SetTitle(title)
			}
		},
	})
}

// WhenStartedImpl calls started on a goroutine of its own, so the main thread is free for the
// windows and dialogs it opens.
func WhenStartedImpl(app Application, started func()) {
	app.Event.OnApplicationEvent(events.Common.ApplicationStarted, func(*application.ApplicationEvent) {
		go started()
	})
}

// RunImpl lets go of the event loop while the application runs, so fibers keep going.
func RunImpl[R any](stopped R, failed func(error) R, app Application) R {
	var err error
	eventloop.Unlocked(func() { err = app.Run() })
	if err != nil {
		return failed(err)
	}
	return stopped
}

func QuitImpl(app Application) {
	eventloop.Unlocked(app.Quit)
}

func OpenWindowImpl(app Application, title string, url string, width int, height int, css string, followsPageTitle bool) Window {
	options := application.WebviewWindowOptions{
		Title:  title,
		URL:    url,
		Width:  width,
		Height: height,
		CSS:    css,
	}
	if followsPageTitle {
		options.JS = followTitle
	}
	var window Window
	eventloop.Unlocked(func() { window = app.Window.NewWithOptions(options) })
	return window
}

func ChooseFolderImpl[R any](failed func(error) R, chosen func(string) R, app Application, prompt string) R {
	folder, err := app.Dialog.OpenFile().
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
