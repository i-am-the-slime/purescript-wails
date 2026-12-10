-- | Native desktop windows around web pages with Wails 3, for PureScript compiled to Go with Iris:
-- | the application and its menu, windows that show a URL, and the native folder picker.
-- |
-- |     main = do
-- |       application <- newApplication (ApplicationName "Notes")
-- |       addFileCommand application { label: MenuLabel "New Note", shortcut: Shortcut "CmdOrCtrl+N" } (log "new")
-- |       whenStarted application do
-- |         _ <- openWindow application { title: WindowTitle "Notes", url: Url "http://127.0.0.1:4800/", placement: Centered { width: Pixels 1200, height: Pixels 800 }, stylesheet: Stylesheet "", titleSource: FollowsPageTitle } # liftEffect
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
  , MenuLabel(..)
  , Shortcut(..)
  , Script(..)
  , TitleSource(..)
  , Frame
  , Placement(..)
  , WindowOptions
  , MenuCommand
  , newApplication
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
  ) where

import Prelude

import Data.Either (Either(..))
import Data.Maybe (Maybe(..))
import Data.Newtype (class Newtype, un)
import Effect (Effect)
import Go.Error (GoError)
import Go.FilePath (FilePath(..))
import Go.IO (IO)
import Go.IO.Internal (IO(..))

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
  }

type MenuCommand = { label :: MenuLabel, shortcut :: Shortcut }

-- | An application with the platform's standard menu, which quits when its last window closes.
-- | Make one, before `run`.
newApplication :: ApplicationName -> Effect Application
newApplication name = newApplicationImpl (un ApplicationName name)

foreign import newApplicationImpl :: String -> Effect Application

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

-- | Opens a window showing the URL. A URL on the network (`http://…`) is loaded from there, so a
-- | page with its own server keeps its event streams and requests as in a browser.
openWindow :: Application -> WindowOptions -> Effect Window
openWindow application options = openWindowImpl application (un WindowTitle options.title) (un Url options.url) placed.centered placed.x placed.y placed.width placed.height (un Stylesheet options.stylesheet) (options.titleSource == FollowsPageTitle)
  where
  placed = case options.placement of
    Centered size -> { centered: true, x: 0, y: 0, width: un Pixels size.width, height: un Pixels size.height }
    Placed frame -> { centered: false, x: un Pixels frame.x, y: un Pixels frame.y, width: un Pixels frame.width, height: un Pixels frame.height }

foreign import openWindowImpl :: Application -> String -> String -> Boolean -> Int -> Int -> Int -> Int -> String -> Boolean -> Effect Window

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

-- | The native folder picker: the folder chosen, or `Nothing` when it was cancelled.
chooseFolder :: Application -> FolderPrompt -> IO (Either GoError (Maybe FilePath))
chooseFolder application prompt = IO (chooseFolderImpl Left (Right <<< chosen) application (un FolderPrompt prompt))
  where
  chosen = case _ of
    "" -> Nothing
    folder -> Just (FilePath folder)

foreign import chooseFolderImpl :: forall r. (GoError -> r) -> (String -> r) -> Application -> String -> Effect r

frame :: Int -> Int -> Int -> Int -> Frame
frame x y width height = { x: Pixels x, y: Pixels y, width: Pixels width, height: Pixels height }
