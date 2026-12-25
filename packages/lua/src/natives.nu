// natives.nu — one name for each function of the standard library.

: | Fn {
    // base
    Assert Error GetMeta IPairs IPairsIter Load LoadFile DoFile Next Pairs PCall
    Print RawEqual RawGet RawLen RawSet Select SetMeta ToNumber ToString Type
    Warn XPCall CollectGarbage Require SearchPath SearchPreload SearchLua SearchC SearchRoot LoadLib
    // coroutine
    CoCreate CoResume CoYield CoStatus CoWrap CoWrapCall CoRunning CoIsYieldable CoClose
    // string
    StrByte StrChar StrDump StrFind StrFormat StrGmatch StrGmatchIter StrGsub
    StrLen StrLower StrMatch StrPack StrPackSize StrRep StrReverse StrSub
    StrUnpack StrUpper StrArith
    // table
    TabConcat TabInsert TabMove TabPack TabRemove TabSort TabUnpack
    // math
    MathAbs MathCeil MathFloor MathFmod MathModf MathSqrt MathSin MathCos MathTan
    MathAsin MathAcos MathAtan MathExp MathLog MathMax MathMin MathToInteger
    MathType MathUlt MathRandom MathRandomSeed MathDeg MathRad
    // utf8
    Utf8Char Utf8Codes Utf8CodesIter Utf8CodesIterLax Utf8Codepoint Utf8Len Utf8Offset
    // os
    OsClock OsTime OsDate OsGetenv OsExit OsRemove OsRename OsTmpname OsDifftime
    OsSetlocale OsExecute
    // io
    IoOpen IoClose IoRead IoWrite IoLines IoLinesIter IoInput IoOutput IoTmpfile IoType IoPopen IoFlush
    FileCloseVar FileClose FileRead FileWrite FileLines FileSeek FileFlush FileSetvbuf FileToString
    // debug
    DbgTraceback DbgGetinfo DbgGetlocal DbgSetlocal DbgGetupvalue DbgSetupvalue
    DbgUpvalueid DbgUpvaluejoin DbgSethook DbgGethook DbgGetmetatable DbgSetmetatable
    DbgGetregistry DbgGetuservalue DbgSetuservalue DbgDebug
    // The message handler of `lua_call`.
    LuaMessage
}
