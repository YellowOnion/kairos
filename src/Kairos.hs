{-# LANGUAGE ForeignFunctionInterface #-}
{-# LANGUAGE OverloadedLabels #-}

module Kairos where


import Data.IORef
import Data.Word
import Data.Int
import qualified Data.HashMap.Strict as Map

import qualified Vulkan as Vk
import           Vulkan ((:::))
import qualified Vulkan.CStruct.Extends as Vk
import qualified Vulkan.Dynamic as Vk
import qualified Vulkan.Zero as Vk
import Foreign.Ptr
import Foreign.C.Types
import Foreign.C.String
import Foreign.Storable

import GHC.Exts
import System.IO.Unsafe

import Control.Concurrent
import Control.Monad
import GHC.Generics
import GHC.Clock
import Text.Printf
import Optics
import System.IO

class Dispatchable a where
  getDispatchPtr :: a -> IO Word64

instance Dispatchable (Ptr Vk.Instance_T) where
  getDispatchPtr handle = do
    peek $ castPtr handle

instance Dispatchable (Ptr Vk.Device_T) where
  getDispatchPtr handle = do
    peek $ castPtr handle

instance Dispatchable (Ptr Vk.PhysicalDevice_T) where
  getDispatchPtr handle = do
    peek $ castPtr handle

instance Dispatchable (Ptr Vk.Queue_T) where
  getDispatchPtr handle = do
    peek $ castPtr handle

type InstanceTables = Map.HashMap (Word64) (Map.HashMap String Vk.PFN_vkVoidFunction)
type DeviceTables   = Map.HashMap (Word64) (Map.HashMap String Vk.PFN_vkVoidFunction)

{-# NOINLINE instanceTables #-}
instanceTables :: IORef InstanceTables
instanceTables = unsafePerformIO $ newIORef (Map.empty)

{-# NOINLINE deviceTables #-}
deviceTables :: IORef DeviceTables
deviceTables = unsafePerformIO $ newIORef (Map.empty)

data LogLevel = LogTrace
              | LogDebug
              | LogMsg
              | LogError
              deriving (Eq, Ord, Show)

data TimeStats = TimeStats
  { tCpu  :: {-# UNPACK #-} !Int64 -- Time spent outside
  , tGpu  :: {-# UNPACK #-} !Int64 -- Time spent in PresentKHR
  , tIdle :: {-# UNPACK #-} !Int64 -- Time spent sleeping
  , tSlew :: {-# UNPACK #-} !Int64 -- the excess sleep time, i.e. clock lag
  , _t3   :: {-# UNPACK #-} !Int64 -- exit time (for calculating tCpu)
  } deriving (Eq, Show, Generic)


{-# NOINLINE timeStats #-}
timeStats :: IORef TimeStats
timeStats = unsafePerformIO $ newIORef (TimeStats 0 0 0 0 0)


logLevel :: LogLevel
logLevel = LogMsg

{-# NOINLINE logHandle #-}
logHandle :: MVar Handle
logHandle = unsafePerformIO $ newEmptyMVar

logMsg :: LogLevel -> String -> IO ()
logMsg level msg = when (level >= logLevel ) $ withMVar logHandle $ \h -> do
  hPutStr h msg
  hFlush h

logAround :: LogLevel -> String -> IO a -> IO a
logAround level msg action = do
  r <- action
  r `seq` logMsg level msg
  return r

foreign export ccall "Kairos_setupLogging" setupLogging
  :: IO ()
setupLogging :: IO ()
setupLogging = do
  openFile "Kairos.log" WriteMode >>= putMVar logHandle


type FN_vkGetInstanceProcAddr
  = Ptr Vk.Instance_T
  -> ("pName" ::: CString)
  -> IO Vk.PFN_vkVoidFunction

type PFN_vkGetInstanceProcAddr = FunPtr FN_vkGetInstanceProcAddr

foreign import ccall "dynamic"
  mkVkGetInstanceProcAddr :: PFN_vkGetInstanceProcAddr -> FN_vkGetInstanceProcAddr

foreign import ccall "&Kairos_GetInstanceProcAddr" pGetInstanceProcAddr
  :: PFN_vkGetInstanceProcAddr
foreign export ccall "Kairos_GetInstanceProcAddr" c_getInstanceProcAddr
  :: FN_vkGetInstanceProcAddr

c_getInstanceProcAddr :: FN_vkGetInstanceProcAddr
c_getInstanceProcAddr inst name' = do
  logMsg LogTrace "getInstanceProcAddr start\n"
  name <- peekCString name'
  logMsg LogDebug $ "name: " ++ name ++ "\n"

  logAround LogTrace "getInstanceProcAddr end\n" $ case name of
    "vkCreateInstance"  -> return $ castFunPtr pCreateInstance
    "vkDestroyInstance" -> return $ castFunPtr pDestroyInstance
    "vkCreateDevice"    -> return $ castFunPtr pCreateDevice
    "vkDestroyDevice"   -> return $ castFunPtr pDestroyDevice
    "vkQueuePresentKHR" -> return $ castFunPtr pQueuePresent
    "vkEnumerateInstanceLayerProperties" ->
      return $ castFunPtr pEnumerateInstanceLayerProperties
    "vkEnumerateInstanceExtensionProperties" ->
      return $ castFunPtr pEnumerateInstanceExtensionProperties
    "vkEnumerateDeviceLayerProperties"   ->
      return $ castFunPtr pEnumerateDeviceLayerProperties
    "vkEnumerateDeviceExtensionProperties" ->
      return $ castFunPtr pEnumerateDeviceExtensionProperties
    _ -> do
      key  <- getDispatchPtr inst
      table <- readIORef instanceTables
      case Map.lookup key table of
        Just m -> case Map.lookup "vkGetInstanceProcAddr" m of
          Just pgipa -> let gipa = mkVkGetInstanceProcAddr (castFunPtr pgipa)
                        in gipa inst name'
          Nothing -> error "what"
        Nothing -> error "what2"

foreign import ccall "kairos.h &Kairos_EnumerateInstanceLayerProperties"
  pEnumerateInstanceLayerProperties :: Vk.PFN_vkVoidFunction

foreign import ccall "kairos.h &Kairos_EnumerateInstanceExtensionProperties"
  pEnumerateInstanceExtensionProperties :: Vk.PFN_vkVoidFunction

foreign import ccall "kairos.h &Kairos_EnumerateDeviceLayerProperties"
  pEnumerateDeviceLayerProperties :: Vk.PFN_vkVoidFunction

foreign import ccall "kairos.h &Kairos_EnumerateDeviceExtensionProperties"
  pEnumerateDeviceExtensionProperties :: Vk.PFN_vkVoidFunction

foreign import ccall "kairos.h &Kairos_CreateInstance"
  pCreateInstance :: Vk.PFN_vkVoidFunction

foreign export ccall "Kairos_hsCreateInstance" createInstance
  :: Ptr Vk.Instance_T
  -> PFN_vkGetInstanceProcAddr
  -> IO Vk.Result

createInstance :: Ptr Vk.Instance_T -> PFN_vkGetInstanceProcAddr -> IO Vk.Result
createInstance pInst fp = do
  logMsg LogTrace "createInstance start\n"
  let vkGetInstanceProcAddr' = mkVkGetInstanceProcAddr fp
  key  <- getDispatchPtr pInst
  vkGetInstanceProcAddr <- vkGetInstanceProcAddr' pInst (Ptr "vkGetInstanceProcAddr"#)
  vkDestroyInstance     <- vkGetInstanceProcAddr' pInst (Ptr "vkDestroyInstance"#)
  vkEnumerateDeviceExtensionProperties <- vkGetInstanceProcAddr' pInst (Ptr "vkEnumerateDeviceExtensionProperties"#)
  let table = Map.fromList [
          ("vkGetInstanceProcAddr", vkGetInstanceProcAddr)
        , ("vkDestroyInstance", vkDestroyInstance)
        , ("vkEnumerateDeviceExtensionProperties", vkEnumerateDeviceExtensionProperties)
        ]
  atomicModifyIORef' instanceTables $ \m -> (Map.insert key table m, ())
  logMsg LogTrace "createInstance end\n"
  return Vk.SUCCESS

foreign import ccall "&Kairos_DestroyInstance" pDestroyInstance
  :: FunPtr a

foreign export ccall "Kairos_DestroyInstance" destroyInstance
  :: Ptr Vk.Instance_T
  -> Ptr (Vk.AllocationCallbacks)
  -> IO ()
destroyInstance :: Ptr Vk.Instance_T -> Ptr Vk.AllocationCallbacks -> IO ()
destroyInstance pInst allocaCb = do
        return ()

type FN_vkGetDeviceProcAddr = Ptr Vk.Device_T
  -> ("pName" ::: CString)
  -> IO Vk.PFN_vkVoidFunction

type PFN_vkGetDeviceProcAddr = FunPtr FN_vkGetDeviceProcAddr

foreign import ccall "dynamic"
  mkVkGetDeviceProcAddr :: PFN_vkGetDeviceProcAddr -> FN_vkGetDeviceProcAddr

foreign import ccall "&Kairos_GetDeviceProcAddr" pGetDeviceProcAddr
  :: PFN_vkGetDeviceProcAddr
foreign export ccall "Kairos_GetDeviceProcAddr" getDeviceProcAddr
  :: FN_vkGetDeviceProcAddr

getDeviceProcAddr :: FN_vkGetDeviceProcAddr
getDeviceProcAddr device name' = do
  logMsg LogTrace "getDeviceProcAddr start\n"
  name <- peekCString name'
  logMsg LogDebug $ "name: " ++ name ++ "\n"

  logAround LogTrace "getDeviceProcAddr end\n" $ case name of
    "vkCreateDevice"  -> return $ castFunPtr pCreateDevice
    "vkDestroyDevice" -> return $ castFunPtr pDestroyDevice
    "vkQueuePresentKHR" -> return $ castFunPtr pQueuePresent
    "vkEnumerateDeviceLayerProperties"   -> return $ castFunPtr pEnumerateDeviceLayerProperties
    "vkEnumerateDeviceExtensionProperties" -> return $ castFunPtr pEnumerateDeviceExtensionProperties
    _ -> do
      key  <- getDispatchPtr device
      table <- readIORef deviceTables
      itable <- readIORef instanceTables
      case Map.lookup key table of
        Just m -> case Map.lookup "vkGetDeviceProcAddr" m of
          Just pgdpa -> let gdpa = mkVkGetDeviceProcAddr (castFunPtr pgdpa)
                        in  gdpa device name'
          Nothing -> error $ "can't find DeviceProcAddr " ++ show m ++ "\n" ++ show itable
        Nothing -> error $ "getDeviceProcAddr failed: " ++ show table ++ "\n" ++ show itable


foreign import ccall "&Kairos_CreateDevice" pCreateDevice
  :: Vk.PFN_vkVoidFunction

foreign export ccall "Kairos_hsCreateDevice" createDevice
  :: Ptr Vk.Device_T
  -> PFN_vkGetDeviceProcAddr
  -> IO Vk.Result

createDevice  :: Ptr Vk.Device_T
  -> PFN_vkGetDeviceProcAddr
  -> IO Vk.Result
createDevice device fp = do
  logMsg LogTrace "createDevice start\n"
  let vkGetDeviceProcAddr' = mkVkGetDeviceProcAddr fp
  key  <- getDispatchPtr device
  vkGetDeviceProcAddr <- vkGetDeviceProcAddr' device (Ptr "vkGetDeviceProcAddr"#)
  vkQueuePresentKHR   <- vkGetDeviceProcAddr' device (Ptr "vkQueuePresentKHR"#)
  let table = Map.fromList [
          ("vkGetDeviceProcAddr", vkGetDeviceProcAddr)
        , ("vkQueuePresentKHR", vkQueuePresentKHR)
        ]
  atomicModifyIORef' deviceTables $ \m -> (Map.insert key table m, ())
  t3 <- fromIntegral <$> getMonotonicTimeNSec
  atomicWriteIORef timeStats $ TimeStats 0 0 0 0 t3
  logMsg LogTrace "createDevice end\n"
  return Vk.SUCCESS

foreign import ccall "&Kairos_DestroyDevice" pDestroyDevice
  :: Vk.PFN_vkVoidFunction

foreign export ccall "Kairos_DestroyDevice" destroyDevice
  :: Ptr Vk.Device_T
  -> Ptr Vk.AllocationCallbacks
  -> IO ()

destroyDevice
  :: Ptr Vk.Device_T
  -> Ptr Vk.AllocationCallbacks
  -> IO ()
destroyDevice _device _acbs = do
  return ()

type FN_vkQueuePresentKHR
  = Ptr Vk.Queue_T
  -> ("pPresentInfo" ::: Ptr (Vk.SomeStruct Vk.PresentInfoKHR))
  -> IO Vk.Result

foreign import ccall "dynamic"
  mkVkQueuePresentKHR :: FunPtr FN_vkQueuePresentKHR -> FN_vkQueuePresentKHR

foreign import ccall "&Kairos_QueuePresentKHR" pQueuePresent
  :: FunPtr a

foreign export ccall "Kairos_QueuePresentKHR" queuePresent
  :: FN_vkQueuePresentKHR
queuePresent :: FN_vkQueuePresentKHR
queuePresent queue pPresentInfo = do
  -- TODO: view patterns?
  logMsg LogTrace "queuePresent start\n"
  (cpu', gpu', idle', slew', t3') <- (,,,,)
                                  <$> view #tCpu
                                     <*> view #tGpu
                                     <*> view #tIdle
                                     <*> view #tSlew
                                     <*> view #_t3
                                       <$> readIORef timeStats

  t1 <- fromIntegral <$> getMonotonicTimeNSec

  key <- getDispatchPtr queue
  tables <- readIORef deviceTables
  r <- case Map.lookup key tables of
    Nothing -> return Vk.ERROR_UNKNOWN
    Just table -> case Map.lookup "vkQueuePresentKHR" table of
      Nothing -> logMsg LogError ("Can't find vkQueuePresentKHR " ++ show table) >> return Vk.ERROR_UNKNOWN
      Just fp -> let childQP = mkVkQueuePresentKHR (castFunPtr fp)
                 in childQP queue pPresentInfo

  t2 <- fromIntegral <$> getMonotonicTimeNSec
  let
    -- TODO These should be the quadratic mean for correctness
    cpu = (t1 - t3' + cpu') `div` 2
    gpu = (t2 - t1  + gpu') `div` 2
    max' = 20 * 1000 * 1000  -- 20 ms / 48 fps
    min' = 0  * 1000 * 1000  -- no limit for now
    -- the goal is to bring the swap time down to 0
    -- by submitting the frame as late as possible
    -- OLD: dyn  = (100 * max (gpu - cpu) (tIdleD - cpu)) `div` 105
    dyn  = 95 * (idle' + gpu - cpu) `div` 100
    delay = dyn `max` min' `min` max' - slew'

  r `seq` t2 `seq` when (delay > 0) $ threadDelay . fromIntegral $ delay `div` 1000

  t3 :: Int64 <- fromIntegral <$> getMonotonicTimeNSec

  let
    idle = t3 - t2
    slew = if delay > 0 then (idle - delay + slew') `div` 2 else slew'
  logMsg LogMsg $ printTime "idle" idle
        ++ printTime "delay" delay
        ++ printTime "cpu" cpu
        ++ printTime "gpu" gpu
        ++ printTimeLn "slew" slew

  atomicWriteIORef timeStats $ TimeStats cpu gpu idle slew t3
  logMsg LogTrace "queuePresent end\n"
  return r


type FN_vkEnumerateDeviceExtensionProperties = Ptr Vk.PhysicalDevice_T
  -> CString
  -> Ptr Word32
  -> Ptr ()
  -> IO Vk.Result

foreign import ccall "dynamic"
  mkVkEnumerateDeviceExtensionProperties
  :: FunPtr FN_vkEnumerateDeviceExtensionProperties
  -> FN_vkEnumerateDeviceExtensionProperties

foreign export ccall "Kairos_hsEnumerateDeviceExtensionProperties"
  enumerateDeviceExtensionProperties
  :: FN_vkEnumerateDeviceExtensionProperties

enumerateDeviceExtensionProperties
  :: FN_vkEnumerateDeviceExtensionProperties
enumerateDeviceExtensionProperties pd name pc pp = do
  key <- getDispatchPtr pd
  tables <- readIORef instanceTables
  case Map.lookup key tables of
    Nothing -> return Vk.ERROR_UNKNOWN
    Just table -> case Map.lookup "vkEnumerateDeviceExtensionProperties" table of
      Nothing -> logMsg LogError ("Can't find vkEnumerateDeviceExtensionProperties " ++ show table) >> return Vk.ERROR_UNKNOWN
      Just fp -> let childQP = mkVkEnumerateDeviceExtensionProperties (castFunPtr fp)
                 in childQP pd name pc pp


printTimeLn :: (PrintfType r, PrintfArg a, Integral a) => String -> a -> r
printTimeLn = printTime_ True

printTime :: (PrintfType r, PrintfArg a, Integral a) => String -> a -> r
printTime = printTime_ False

printTime_ :: (PrintfType r, PrintfArg a, Integral a, Num a)
  => Bool -> String -> a -> r
printTime_ nl n t = let
        (ms, us) = (t `div` 1000) `quotRem` 1000
        sign :: String = if (signum us == (-1) && signum ms == (-1)) then "-" else "+"
        end = if nl then "\n" else ", "
      in printf ("%s: %s%d.%03d ms" ++ end) n sign ms (abs us)
