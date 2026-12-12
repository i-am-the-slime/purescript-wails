-- | Native desktop windows around web pages with Wails 3, for PureScript compiled to Go with Iris:
-- | the application and its menu, its pages, windows that show them, events and calls between
-- | Go and the page, the native folder picker, and native messages about problems.
-- |
-- |     main = do
-- |       application <- newApplication (ApplicationName "Notes") (goHandler pages)
-- |       addFileCommand application { label: MenuLabel "New Note", shortcut: Shortcut "CmdOrCtrl+N" } (log "new")
-- |       whenStarted application do
-- |         _ <- openWindow application { title: WindowTitle "Notes", url: ownPage, placement: Centered { width: Pixels 1200, height: Pixels 800 }, stylesheet: Stylesheet "", titleSource: FollowsPageTitle, titleBar: StandardTitleBar, backdrop: Opaque } # liftEffect
-- |         pure unit
-- |       run application >>= either (show >>> log) pure
-- |
-- | The application gets the platform's standard menu (on macOS: the app menu with Quit, File with
-- | the commands added and Close Window, Edit with Undo, Cut, Copy and Paste, View, Window and
-- | Help), follows the system's light or dark appearance, and quits when its last window is closed.
module Wails
  ( Application
  , Window
  , ApplicationName(..)
  , WindowTitle(..)
  , Url(..)
  , Pixels(..)
  , Stylesheet(..)
  , FolderPrompt(..)
  , ProblemTitle(..)
  , ProblemDetail(..)
  , MenuLabel(..)
  , Shortcut(..)
  , Script(..)
  , TitleSource(..)
  , TitleBar(..)
  , Backdrop(..)
  , GlassStyle(..)
  , Frame
  , Placement(..)
  , WindowOptions
  , MenuCommand
  , EventName(..)
  , EventData(..)
  , CallName(..)
  , CallArgument(..)
  , CallReply(..)
  , CallFailure(..)
  , newApplication
  , ownPage
  , emit
  , answerCalls
  , addFileCommand
  , whenStarted
  , run
  , quit
  , openWindow
  , frameOf
  , whenFrameChanges
  , visibleAreas
  , navigate
  , runScript
  , chooseFolder
  , showProblem
  , NativeWindow(..)
  , nativeWindow
  , ContextMenuName(..)
  , ContextMenuData(..)
  , ContextMenuItem(..)
  , ItemState(..)
  , Tooltip(..)
  , EditAction(..)
  , addContextMenu
  , copyText
  , HiddenWindowOptions
  , openHiddenWindow
  , addAppCommand
  , addViewCommand
  , EditMenuCommand
  , CommandItem
  , addEditCommand
  , changeCommand
  , SettingsWindowOptions
  , openSettingsWindow
  , showWindow
  , closeWindow
  , setFrame
  , whenClosed
  ) where

import Prelude

import Data.Either (Either(..), either)
import Data.Foldable (for_)
import Data.Maybe (Maybe(..), maybe)
import Data.Newtype (class Newtype, un)
import Effect (Effect)
import Effect.Aff (Aff, attempt)
import Effect.Exception (message)
import Go.Error (GoError)
import Go.FilePath (FilePath(..))
import Go.IO (IO)
import Go.IO.Internal (IO(..))
import Go.Net.HTTP (GoHandler)

-- | A Wails application: its menu, its windows, its dialogs.
foreign import data Application :: Type

-- | A window showing a web page.
foreign import data Window :: Type

-- | The application's name, as the menu bar shows it.
newtype ApplicationName = ApplicationName String

derive instance Newtype ApplicationName _
derive newtype instance Eq ApplicationName
derive newtype instance Show ApplicationName

newtype WindowTitle = WindowTitle String

derive instance Newtype WindowTitle _
derive newtype instance Eq WindowTitle
derive newtype instance Show WindowTitle

newtype Url = Url String

derive instance Newtype Url _
derive newtype instance Eq Url
derive newtype instance Show Url

-- | Points on the screen, as macOS counts them (a Retina screen has two pixels to a point).
newtype Pixels = Pixels Int

derive instance Newtype Pixels _
derive newtype instance Eq Pixels
derive newtype instance Ord Pixels
derive newtype instance Show Pixels

-- | CSS the window adds to every page it loads.
newtype Stylesheet = Stylesheet String

derive instance Newtype Stylesheet _
derive newtype instance Eq Stylesheet
derive newtype instance Show Stylesheet

-- | What the folder picker asks.
newtype FolderPrompt = FolderPrompt String

derive instance Newtype FolderPrompt _
derive newtype instance Eq FolderPrompt
derive newtype instance Show FolderPrompt

-- | What went wrong, in a few words, `Couldn't open the folder`.
newtype ProblemTitle = ProblemTitle String

derive instance Newtype ProblemTitle _
derive newtype instance Eq ProblemTitle
derive newtype instance Show ProblemTitle

-- | Why it went wrong, below the title.
newtype ProblemDetail = ProblemDetail String

derive instance Newtype ProblemDetail _
derive newtype instance Eq ProblemDetail
derive newtype instance Show ProblemDetail

-- | A menu item's text, `Open…`.
newtype MenuLabel = MenuLabel String

derive instance Newtype MenuLabel _
derive newtype instance Eq MenuLabel
derive newtype instance Show MenuLabel

-- | A menu item's key, as Wails writes it: `CmdOrCtrl+O`, `CmdOrCtrl+Shift+N`.
newtype Shortcut = Shortcut String

derive instance Newtype Shortcut _
derive newtype instance Eq Shortcut
derive newtype instance Show Shortcut

-- | JavaScript for the page a window shows.
newtype Script = Script String

derive instance Newtype Script _
derive newtype instance Eq Script
derive newtype instance Show Script

-- | Whether the window keeps the title it was opened with, or takes each page's `<title>` as it
-- | loads and changes.
data TitleSource = KeepsTitle | FollowsPageTitle

derive instance Eq TitleSource

-- | The title bar on macOS: the standard one, or none, with the page reaching up under the
-- | traffic lights, which sit inset in a bar as high as a unified toolbar (52 points), as in Finder.
-- | The page then draws that strip itself; `--wails-draggable: drag` makes a part of it move the
-- | window.
data TitleBar = StandardTitleBar | InsetTitleBar

derive instance Eq TitleBar

-- | What is behind the page on macOS: the window's plain background, or Liquid Glass (macOS 26,
-- | else the sidebar's vibrant material), which shows wherever the page is transparent. A
-- | transparent page needs the program built with `-tags private_mac_apis`.
data Backdrop = Opaque | LiquidGlass GlassStyle

derive instance Eq Backdrop

-- | The glass follows the system's appearance, or is always light, dark, or clear and vibrant.
data GlassStyle = GlassAutomatic | GlassLight | GlassDark | GlassVibrant

derive instance Eq GlassStyle

-- | Where a window is and how big, or a part of a screen: from the top left of the main screen,
-- | downwards. A screen above or left of the main one has negative coordinates.
type Frame = { x :: Pixels, y :: Pixels, width :: Pixels, height :: Pixels }

-- | Where a window opens: in the middle of the screen, or exactly there.
data Placement
  = Centered { width :: Pixels, height :: Pixels }
  | Placed Frame

derive instance Eq Placement

type WindowOptions =
  { title :: WindowTitle
  , url :: Url
  , placement :: Placement
  , stylesheet :: Stylesheet
  , titleSource :: TitleSource
  , titleBar :: TitleBar
  , backdrop :: Backdrop
  }

type MenuCommand = { label :: MenuLabel, shortcut :: Shortcut }

-- | What Go tells pages it emits to: `notes:changed`.
newtype EventName = EventName String

derive instance Newtype EventName _
derive newtype instance Eq EventName
derive newtype instance Show EventName

-- | What an event carries: text, usually JSON.
newtype EventData = EventData String

derive instance Newtype EventData _
derive newtype instance Eq EventData
derive newtype instance Show EventData

-- | What a page calls Go by: `save`.
newtype CallName = CallName String

derive instance Newtype CallName _
derive newtype instance Eq CallName
derive newtype instance Show CallName

-- | What a page's call carries: text, usually JSON.
newtype CallArgument = CallArgument String

derive instance Newtype CallArgument _
derive newtype instance Eq CallArgument
derive newtype instance Show CallArgument

-- | What a call comes back to the page with: text, usually JSON.
newtype CallReply = CallReply String

derive instance Newtype CallReply _
derive newtype instance Eq CallReply
derive newtype instance Show CallReply

-- | Why a call has no reply; the page's call fails with it.
newtype CallFailure = CallFailure String

derive instance Newtype CallFailure _
derive newtype instance Eq CallFailure
derive newtype instance Show CallFailure

-- | An application with the platform's standard menu, which quits when its last window closes.
-- | Its windows' own pages (`ownPage`) are what the handler answers, with Wails' runtime next to
-- | them at `/wails/runtime.js`, for events and calls. Make one, before `run`.
newApplication :: ApplicationName -> GoHandler -> Effect Application
newApplication name pages = newApplicationImpl (un ApplicationName name) pages

foreign import newApplicationImpl :: String -> GoHandler -> Effect Application

-- | The start of the application's own pages, for `openWindow` and `navigate`; `Url "/doc/1"` is
-- | another of them.
ownPage :: Url
ownPage = Url "/"

-- | Sends the event to every page the application's windows show; a page hears it with
-- | `Wails.Page.onEvent`.
emit :: Application -> EventName -> EventData -> Effect Unit
emit application name data_ = emitImpl application (un EventName name) (un EventData data_)

foreign import emitImpl :: Application -> String -> String -> Effect Unit

-- | How Go answers the calls pages make with `Wails.Page.call`, each on a thread of its own. What
-- | the answer fails with, or throws, the page's call fails with. Before `run`, once.
answerCalls :: Application -> (CallName -> CallArgument -> Aff (Either CallFailure CallReply)) -> Effect Unit
answerCalls application answer = answerCallsImpl application \name argument ->
  attempt (answer (CallName name) (CallArgument argument)) <#> either (failedImpl <<< message) (either (failedImpl <<< un CallFailure) (answeredImpl <<< un CallReply))

foreign import data CallOutcome :: Type

foreign import answerCallsImpl :: Application -> (String -> String -> Aff CallOutcome) -> Effect Unit

foreign import answeredImpl :: String -> CallOutcome

foreign import failedImpl :: String -> CallOutcome

-- | Adds a command to the File menu, after the ones added before and above Close Window. What it
-- | does runs holding the lock Aff fibers share, as a fiber's step would.
addFileCommand :: Application -> MenuCommand -> Effect Unit -> Effect Unit
addFileCommand application command whenChosen = addFileCommandImpl application (un MenuLabel command.label) (un Shortcut command.shortcut) whenChosen

foreign import addFileCommandImpl :: Application -> String -> String -> Effect Unit -> Effect Unit

-- | What happens once the application runs: windows and dialogs can only be opened from then on.
-- | It runs on a thread of its own.
whenStarted :: Application -> IO Unit -> Effect Unit
whenStarted application (IO started) = whenStartedImpl application started

foreign import whenStartedImpl :: Application -> Effect Unit -> Effect Unit

-- | Runs the application until it quits. On macOS this must be called from `main`, on the thread
-- | the program started on; Aff fibers and IO threads keep running meanwhile.
run :: Application -> Effect (Either GoError Unit)
run = runImpl (Right unit) Left

foreign import runImpl :: forall r. r -> (GoError -> r) -> Application -> Effect r

quit :: Application -> Effect Unit
quit = quitImpl

foreign import quitImpl :: Application -> Effect Unit

-- | Opens a window showing the URL: one of the application's own pages (`ownPage`), or one on the
-- | network (`http://…`), which keeps its event streams and requests as in a browser.
openWindow :: Application -> WindowOptions -> Effect Window
openWindow application options = openWindowImpl application (un WindowTitle options.title) (un Url options.url) placed.centered placed.x placed.y placed.width placed.height (un Stylesheet options.stylesheet) (options.titleSource == FollowsPageTitle) (options.titleBar == InsetTitleBar) glass
  where
  -- Wails' MacLiquidGlassStyle, or none.
  glass = case options.backdrop of
    Opaque -> -1
    LiquidGlass GlassAutomatic -> 0
    LiquidGlass GlassLight -> 1
    LiquidGlass GlassDark -> 2
    LiquidGlass GlassVibrant -> 3
  placed = case options.placement of
    Centered size -> { centered: true, x: 0, y: 0, width: un Pixels size.width, height: un Pixels size.height }
    Placed frame -> { centered: false, x: un Pixels frame.x, y: un Pixels frame.y, width: un Pixels frame.width, height: un Pixels frame.height }

foreign import openWindowImpl :: Application -> String -> String -> Boolean -> Int -> Int -> Int -> Int -> String -> Boolean -> Boolean -> Int -> Effect Window

-- | Where the window is now, and how big.
frameOf :: Window -> Effect Frame
frameOf = frameOfImpl frame

foreign import frameOfImpl :: forall f. (Int -> Int -> Int -> Int -> f) -> Window -> Effect f

-- | Calls back with the window's frame whenever it was moved or resized, holding the lock Aff
-- | fibers share. Dragging a window calls back many times.
whenFrameChanges :: Window -> (Frame -> Effect Unit) -> Effect Unit
whenFrameChanges = whenFrameChangesImpl frame

foreign import whenFrameChangesImpl :: forall f. (Int -> Int -> Int -> Int -> f) -> Window -> (f -> Effect Unit) -> Effect Unit

-- | The part of every screen that windows may use: without the menu bar and the Dock. The main
-- | screen comes first. Known once the application runs.
visibleAreas :: Application -> Effect (Array Frame)
visibleAreas = visibleAreasImpl frame

foreign import visibleAreasImpl :: forall f. (Int -> Int -> Int -> Int -> f) -> Application -> Effect (Array f)

-- | Shows the URL in the window, as following a link would.
navigate :: Window -> Url -> Effect Unit
navigate window url = navigateImpl window (un Url url)

foreign import navigateImpl :: Window -> String -> Effect Unit

-- | Runs the script in the page the window shows, without waiting for it.
runScript :: Window -> Script -> Effect Unit
runScript window script = runScriptImpl window (un Script script)

foreign import runScriptImpl :: Window -> String -> Effect Unit

-- | The native folder picker: the folder chosen, or `Nothing` when it was cancelled. It can be
-- | shown before any window is open: the application keeps running while it is.
chooseFolder :: Application -> FolderPrompt -> IO (Either GoError (Maybe FilePath))
chooseFolder application prompt = IO (chooseFolderImpl Left (Right <<< chosen) application (un FolderPrompt prompt))
  where
  chosen = case _ of
    "" -> Nothing
    folder -> Just (FilePath folder)

foreign import chooseFolderImpl :: forall r. (GoError -> r) -> (String -> r) -> Application -> String -> Effect r

-- | A native message that something went wrong, with an OK button; done once it was dismissed.
showProblem :: Application -> ProblemTitle -> ProblemDetail -> IO Unit
showProblem application title detail = IO (showProblemImpl application (un ProblemTitle title) (un ProblemDetail detail))

foreign import showProblemImpl :: Application -> String -> String -> Effect Unit

frame :: Int -> Int -> Int -> Int -> Frame
frame x y width height = { x: Pixels x, y: Pixels y, width: Pixels width, height: Pixels height }

-- | The window as the platform knows it, by its address in memory: the NSWindow on macOS, for
-- | native bindings such as purescript-appkit's toolbar.
newtype NativeWindow = NativeWindow Int

derive instance Newtype NativeWindow _
derive newtype instance Eq NativeWindow
derive newtype instance Show NativeWindow

-- | The window's NSWindow (macOS), once Wails has made it and set it up: what is done to it from
-- | then on isn't undone by Wails' own setup, such as its toolbar.
nativeWindow :: Window -> Effect NativeWindow
nativeWindow window = NativeWindow <$> nativeWindowImpl window

foreign import nativeWindowImpl :: Window -> Effect Int

-- | A right-click menu by its name: an element of a page offers it with
-- | `Wails.Page.offerContextMenu`, `note`.
newtype ContextMenuName = ContextMenuName String

derive instance Newtype ContextMenuName _
derive newtype instance Eq ContextMenuName
derive newtype instance Show ContextMenuName

-- | What the element the menu was opened on says about itself, given with the menu's name: text,
-- | usually JSON.
newtype ContextMenuData = ContextMenuData String

derive instance Newtype ContextMenuData _
derive newtype instance Eq ContextMenuData
derive newtype instance Show ContextMenuData

-- | Whether a menu item can be chosen, or is greyed out; greyed out, it can say why when the
-- | pointer rests on it.
data ItemState = Enabled | Disabled | DisabledBecause Tooltip

derive instance Eq ItemState

-- | What a menu item says when the pointer rests on it, `Set ELEVENLABS_API_KEY`.
newtype Tooltip = Tooltip String

derive instance Newtype Tooltip _
derive newtype instance Eq Tooltip
derive newtype instance Show Tooltip

-- | Whether the item can be chosen, and what it says when the pointer rests on it, as Wails.go
-- | reads them.
stateShown :: ItemState -> { enabled :: Boolean, tooltip :: String }
stateShown = case _ of
  Enabled -> { enabled: true, tooltip: "" }
  Disabled -> { enabled: false, tooltip: "" }
  DisabledBecause (Tooltip why) -> { enabled: false, tooltip: why }

-- | The standard editing commands, as the Edit menu has them: they act on what has the focus in
-- | the page (a field, an editor, the selection), as the platform does it.
data EditAction = Cut | Copy | Paste | SelectAll

derive instance Eq EditAction

-- | A right-click menu's item: a command of the application's own, which hears the data of the
-- | element it was opened on; a standard editing command; or a line between groups. The
-- | shortcut is only shown, as a hint at the key that does the same elsewhere.
data ContextMenuItem
  = ContextCommand { label :: MenuLabel, shortcut :: Maybe Shortcut, state :: ItemState, chosen :: ContextMenuData -> Effect Unit }
  | EditCommand EditAction
  | ContextSeparator

-- | A native right-click menu (NSMenu on macOS), under its name: a right-click on an element that
-- | offers it opens it where the pointer is. What a command does runs holding the lock Aff fibers
-- | share. Adding one with a name again replaces it.
addContextMenu :: Application -> ContextMenuName -> Array ContextMenuItem -> Effect Unit
addContextMenu application name items = do
  menu <- newContextMenuImpl
  for_ items case _ of
    ContextCommand command -> addContextCommandImpl menu (un MenuLabel command.label) (maybe "" (un Shortcut) command.shortcut) (stateShown command.state).enabled (stateShown command.state).tooltip (command.chosen <<< ContextMenuData)
    EditCommand action -> addEditCommandImpl menu (roleOf action)
    ContextSeparator -> addContextSeparatorImpl menu
  addContextMenuImpl application (un ContextMenuName name) menu
  where
  -- The order of EditAction, as Wails.go reads it.
  roleOf = case _ of
    Cut -> 0
    Copy -> 1
    Paste -> 2
    SelectAll -> 3

foreign import data ContextMenu :: Type

foreign import newContextMenuImpl :: Effect ContextMenu

foreign import addContextCommandImpl :: ContextMenu -> String -> String -> Boolean -> String -> (String -> Effect Unit) -> Effect Unit

foreign import addEditCommandImpl :: ContextMenu -> Int -> Effect Unit

foreign import addContextSeparatorImpl :: ContextMenu -> Effect Unit

foreign import addContextMenuImpl :: Application -> String -> ContextMenu -> Effect Unit

-- | Puts the text on the clipboard, as plain text.
copyText :: Application -> String -> Effect Unit
copyText = copyTextImpl

foreign import copyTextImpl :: Application -> String -> Effect Unit

type HiddenWindowOptions = { url :: Url, width :: Pixels, height :: Pixels, stylesheet :: Stylesheet }

-- | A window that is never shown, its page transparent, for a native binding to show the page
-- | somewhere else: its web view, in a popover, say (purescript-appkit's `webViewIn` finds it).
-- | Its page is one of the application's like any window's, with events and calls; `navigate`
-- | shows another. It doesn't count as open: the application quits when its last shown window
-- | closes.
openHiddenWindow :: Application -> HiddenWindowOptions -> Effect Window
openHiddenWindow application options = openHiddenWindowImpl application (un Url options.url) (un Pixels options.width) (un Pixels options.height) (un Stylesheet options.stylesheet)

foreign import openHiddenWindowImpl :: Application -> String -> Int -> Int -> String -> Effect Window

-- | Adds a command to the application menu (macOS: the one named after the application), after
-- | About and the ones added before: Settings… (⌘,). What it does runs holding the lock Aff fibers
-- | share, as a fiber's step would.
addAppCommand :: Application -> MenuCommand -> Effect Unit -> Effect Unit
addAppCommand application command whenChosen = addAppCommandImpl application (un MenuLabel command.label) (un Shortcut command.shortcut) whenChosen

foreign import addAppCommandImpl :: Application -> String -> String -> Effect Unit -> Effect Unit

-- | Adds a command to the View menu, after the ones added before and above the standard ones
-- | (reload, zoom, full screen): a way of showing the window's content, say, with ⌘1.
-- |
-- |     addViewCommand application { label: MenuLabel "Draft", shortcut: Shortcut "CmdOrCtrl+1" } (log "draft")
-- |
-- | What it does runs holding the lock Aff fibers share, as a fiber's step would.
addViewCommand :: Application -> MenuCommand -> Effect Unit -> Effect Unit
addViewCommand application command whenChosen = addViewCommandImpl application (un MenuLabel command.label) (un Shortcut command.shortcut) whenChosen

foreign import addViewCommandImpl :: Application -> String -> String -> Effect Unit -> Effect Unit

-- | A command for the Edit menu, which can be greyed out from the start.
type EditMenuCommand = { label :: MenuLabel, shortcut :: Shortcut, state :: ItemState }

-- | A command in a menu whose state can change later (`changeCommand`).
foreign import data CommandItem :: Type

-- | Adds a command at the end of the Edit menu, after a line below the standard ones. What it
-- | does runs holding the lock Aff fibers share, as a fiber's step would; greyed out, it does
-- | nothing, and its shortcut neither.
-- |
-- |     item <- addEditCommand application { label: MenuLabel "Read Aloud", shortcut: Shortcut "CmdOrCtrl+OptionOrAlt+R", state: Disabled } (log "read")
-- |     changeCommand item Enabled
addEditCommand :: Application -> EditMenuCommand -> Effect Unit -> Effect CommandItem
addEditCommand application command whenChosen = addEditCommandItemImpl application (un MenuLabel command.label) (un Shortcut command.shortcut) shown.enabled shown.tooltip whenChosen
  where
  shown = stateShown command.state

foreign import addEditCommandItemImpl :: Application -> String -> String -> Boolean -> String -> Effect Unit -> Effect CommandItem

-- | Whether the command can be chosen from now on, and what it says when the pointer rests on it.
changeCommand :: CommandItem -> ItemState -> Effect Unit
changeCommand item state = changeCommandImpl item shown.enabled shown.tooltip
  where
  shown = stateShown state

foreign import changeCommandImpl :: CommandItem -> Boolean -> String -> Effect Unit

type SettingsWindowOptions = { title :: WindowTitle, url :: Url, width :: Pixels, height :: Pixels, stylesheet :: Stylesheet }

-- | A window for the application's settings, as macOS has them: hidden until `showWindow`, its
-- | size fixed for Mark (`setFrame` still changes it), its close button the only one that works,
-- | its title following its page's, its page and window clear: set the window's own ground with
-- | a native binding (purescript-appkit's `useWindowBackground`). It doesn't count as open: closing it never quits the
-- | application, and the application quits when its last other window closes.
openSettingsWindow :: Application -> SettingsWindowOptions -> Effect Window
openSettingsWindow application options = openSettingsWindowImpl application (un WindowTitle options.title) (un Url options.url) (un Pixels options.width) (un Pixels options.height) (un Stylesheet options.stylesheet)

foreign import openSettingsWindowImpl :: Application -> String -> String -> Int -> Int -> String -> Effect Window

-- | Shows the window in front of the others, the one keys go to.
showWindow :: Window -> Effect Unit
showWindow = showWindowImpl

foreign import showWindowImpl :: Window -> Effect Unit

-- | Closes the window, as its close button does.
closeWindow :: Window -> Effect Unit
closeWindow = closeWindowImpl

foreign import closeWindowImpl :: Window -> Effect Unit

-- | Moves and sizes the window: from the top left of the main screen, as `frameOf` tells it.
setFrame :: Window -> Frame -> Effect Unit
setFrame window placed = setFrameImpl window (un Pixels placed.x) (un Pixels placed.y) (un Pixels placed.width) (un Pixels placed.height)

foreign import setFrameImpl :: Window -> Int -> Int -> Int -> Int -> Effect Unit

-- | Calls back once the window closes, holding the lock Aff fibers share.
whenClosed :: Window -> Effect Unit -> Effect Unit
whenClosed = whenClosedImpl

foreign import whenClosedImpl :: Window -> Effect Unit -> Effect Unit
