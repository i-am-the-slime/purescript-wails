-- | The page's side of a Wails 3 window, for PureScript compiled to JavaScript: whether the page is
-- | one of a window's own pages, and if so, the events Go emits to it and the calls it makes to Go
-- | (`Wails.emit` and `Wails.answerCalls` on the Go side).
-- |
-- |     main = do
-- |       window <- inWindow
-- |       when window $ launchAff_ do
-- |         runtime <- loadRuntime
-- |         _ <- onEvent runtime (EventName "notes:changed") (\(EventData json) -> log json) # liftEffect
-- |         reply <- call runtime (CallName "save") (CallArgument "{\"text\":\"Hello\"}")
-- |         log (show reply) # liftEffect
-- |
-- | A page from anywhere else, a browser's, has no runtime: `inWindow` is false there.
module Wails.Page
  ( Runtime
  , EventName(..)
  , EventData(..)
  , CallName(..)
  , CallArgument(..)
  , CallReply(..)
  , CallFailure(..)
  , inWindow
  , loadRuntime
  , onEvent
  , call
  ) where

import Prelude

import Control.Promise (Promise, toAffE)
import Data.Either (Either(..))
import Data.Newtype (class Newtype, un)
import Effect (Effect)
import Effect.Aff (Aff, attempt)
import Effect.Exception (message)
import Effect.Uncurried (EffectFn1, EffectFn3, EffectFn4, mkEffectFn1, runEffectFn3, runEffectFn4)

-- | Wails' runtime, `/wails/runtime.js`, which a window serves next to its own pages.
foreign import data Runtime :: Type

-- | What Go emits to pages: `notes:changed`.
newtype EventName = EventName String

derive instance Newtype EventName _
derive newtype instance Eq EventName
derive newtype instance Show EventName

-- | What an event carries: text, usually JSON.
newtype EventData = EventData String

derive instance Newtype EventData _
derive newtype instance Eq EventData
derive newtype instance Show EventData

-- | What the page calls Go by: `save`.
newtype CallName = CallName String

derive instance Newtype CallName _
derive newtype instance Eq CallName
derive newtype instance Show CallName

newtype CallArgument = CallArgument String

derive instance Newtype CallArgument _
derive newtype instance Eq CallArgument
derive newtype instance Show CallArgument

newtype CallReply = CallReply String

derive instance Newtype CallReply _
derive newtype instance Eq CallReply
derive newtype instance Show CallReply

-- | Why Go didn't answer the call: what its answer failed with, or that it couldn't be reached.
newtype CallFailure = CallFailure String

derive instance Newtype CallFailure _
derive newtype instance Eq CallFailure
derive newtype instance Show CallFailure

-- | Whether the page is one of a Wails window's own pages: those come from `wails://localhost`
-- | (macOS, Linux) or `http://wails.localhost` (Windows).
inWindow :: Effect Boolean
inWindow = inWindowImpl

foreign import inWindowImpl :: Effect Boolean

-- | The window's runtime, loaded once however often it is asked for.
loadRuntime :: Aff Runtime
loadRuntime = toAffE loadRuntimeImpl

foreign import loadRuntimeImpl :: Effect (Promise Runtime)

-- | Hears the event every time Go emits it, until the effect given back is run.
onEvent :: Runtime -> EventName -> (EventData -> Effect Unit) -> Effect (Effect Unit)
onEvent runtime name heard = runEffectFn3 onEventImpl runtime (un EventName name) (mkEffectFn1 (heard <<< EventData))

foreign import onEventImpl :: EffectFn3 Runtime String (EffectFn1 String Unit) (Effect Unit)

-- | Calls Go by name and waits for its reply.
call :: Runtime -> CallName -> CallArgument -> Aff (Either CallFailure CallReply)
call runtime name argument = attempt (toAffE (runEffectFn4 callImpl runtime callID (un CallName name) (un CallArgument argument))) <#> case _ of
  Right reply -> Right (CallReply reply)
  Left failure -> Left (CallFailure (message failure))

foreign import callImpl :: EffectFn4 Runtime Int String String (Promise String)

-- | The binding ID Go answers pages' calls under (`pageCallsID` in Wails.go).
callID :: Int
callID = 1347639137
