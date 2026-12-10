-- | Native desktop windows around web pages with Wails 3, for PureScript compiled to Go with Iris:
-- | the application and its menu, windows that show a URL, and the native folder picker.
-- |
-- |     main = do
-- |       application <- newApplication (ApplicationName "Notes")
-- |       whenStarted application do
-- |         _ <- openWindow application { title: WindowTitle "Notes", url: Url "http://127.0.0.1:4800/", width: Pixels 1200, height: Pixels 800, stylesheet: Stylesheet "", titleSource: FollowsPageTitle } # liftEffect
-- |         pure unit
-- |       run application >>= either (show >>> log) pure
-- |
-- | The application gets the platform's standard menu (on macOS: the app menu with Quit, File with
-- | Close Window, Edit with Undo, Cut, Copy and Paste, View, Window and Help), follows the system's
-- | light or dark appearance, and quits when its last window is closed.
module Wails
  ( Application
  , Window
  , ApplicationName(..)
  , WindowTitle(..)
  , Url(..)
  , Pixels(..)
  , Stylesheet(..)
  , FolderPrompt(..)
  , TitleSource(..)
  , WindowOptions
  , newApplication
  , whenStarted
  , run
  , quit
  , openWindow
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

-- | Whether the window keeps the title it was opened with, or takes each page's `<title>` as it
-- | loads and changes.
data TitleSource = KeepsTitle | FollowsPageTitle

derive instance Eq TitleSource

type WindowOptions =
  { title :: WindowTitle
  , url :: Url
  , width :: Pixels
  , height :: Pixels
  , stylesheet :: Stylesheet
  , titleSource :: TitleSource
  }

-- | An application with the platform's standard menu, which quits when its last window closes.
-- | Make one, before `run`.
newApplication :: ApplicationName -> Effect Application
newApplication name = newApplicationImpl (un ApplicationName name)

-- | What happens once the application runs: windows and dialogs can only be opened from then on.
-- | It runs on a thread of its own.
whenStarted :: Application -> IO Unit -> Effect Unit
whenStarted application (IO started) = whenStartedImpl application started

-- | Runs the application until it quits. On macOS this must be called from `main`, on the thread
-- | the program started on; Aff fibers and IO threads keep running meanwhile.
run :: Application -> Effect (Either GoError Unit)
run = runImpl (Right unit) Left

quit :: Application -> Effect Unit
quit = quitImpl

-- | Opens a window showing the URL. A URL on the network (`http://…`) is loaded from there, so a
-- | page with its own server keeps its event streams and requests as in a browser.
openWindow :: Application -> WindowOptions -> Effect Window
openWindow application options = openWindowImpl application (un WindowTitle options.title) (un Url options.url) (un Pixels options.width) (un Pixels options.height) (un Stylesheet options.stylesheet) (options.titleSource == FollowsPageTitle)

-- | The native folder picker: the folder chosen, or `Nothing` when it was cancelled.
chooseFolder :: Application -> FolderPrompt -> IO (Either GoError (Maybe FilePath))
chooseFolder application prompt = IO (chooseFolderImpl Left (Right <<< chosen) application (un FolderPrompt prompt))
  where
  chosen = case _ of
    "" -> Nothing
    folder -> Just (FilePath folder)

foreign import newApplicationImpl :: String -> Effect Application
foreign import whenStartedImpl :: Application -> Effect Unit -> Effect Unit
foreign import runImpl :: forall r. r -> (GoError -> r) -> Application -> Effect r
foreign import quitImpl :: Application -> Effect Unit
foreign import openWindowImpl :: Application -> String -> String -> Int -> Int -> String -> Boolean -> Effect Window
foreign import chooseFolderImpl :: forall r. (GoError -> r) -> (String -> r) -> Application -> String -> Effect r
