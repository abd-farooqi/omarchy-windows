#Requires AutoHotkey v2.0
#SingleInstance Force
#UseHook true

; Prevents Start Menu from popping up when releasing Win after a Win+Key combo,
; while keeping a normal bare Win tap working to open the Start Menu.
A_MenuMaskKey := "vkE8"

; ============================================================================
; Persistent WinHTTP WebSocket IPC Client for GlazeWM (ws://127.0.0.1:6123)
; Sends commands in <1ms with zero glazewm.exe process spawning.
; ============================================================================
class GlazeIpc {
    static hSession := 0
    static hConnect := 0
    static hWebSocket := 0
    static recvBuf := Buffer(524288, 0)
    static cliPath := "C:\Program Files\glzr.io\GlazeWM\cli\glazewm.exe"
    static busy := false

    static Connect() {
        this.Disconnect()

        ; WINHTTP_ACCESS_TYPE_NO_PROXY = 1
        hSession := DllCall("winhttp\WinHttpOpen", "WStr", "OmarchyAHK/2.0", "UInt", 1, "Ptr", 0, "Ptr", 0, "UInt", 0, "Ptr")
        if !hSession
            return false

        ; Short timeouts so a dead/restarting GlazeWM never hangs a hotkey
        DllCall("winhttp\WinHttpSetTimeouts", "Ptr", hSession, "Int", 500, "Int", 500, "Int", 500, "Int", 500)

        hConnect := DllCall("winhttp\WinHttpConnect", "Ptr", hSession, "WStr", "127.0.0.1", "UShort", 6123, "UInt", 0, "Ptr")
        if !hConnect {
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", hSession)
            return false
        }

        hRequest := DllCall("winhttp\WinHttpOpenRequest", "Ptr", hConnect, "WStr", "GET", "WStr", "/", "Ptr", 0, "Ptr", 0, "Ptr", 0, "UInt", 0, "Ptr")
        if !hRequest {
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", hConnect)
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", hSession)
            return false
        }

        ; WINHTTP_OPTION_UPGRADE_TO_WEB_SOCKET = 114
        if !DllCall("winhttp\WinHttpSetOption", "Ptr", hRequest, "UInt", 114, "Ptr", 0, "UInt", 0) {
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", hRequest)
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", hConnect)
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", hSession)
            return false
        }

        ok := DllCall("winhttp\WinHttpSendRequest", "Ptr", hRequest, "Ptr", 0, "UInt", 0, "Ptr", 0, "UInt", 0, "UInt", 0, "UPtr", 0)
           && DllCall("winhttp\WinHttpReceiveResponse", "Ptr", hRequest, "Ptr", 0)

        if !ok {
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", hRequest)
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", hConnect)
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", hSession)
            return false
        }

        hWebSocket := DllCall("winhttp\WinHttpWebSocketCompleteUpgrade", "Ptr", hRequest, "UPtr", 0, "Ptr")
        DllCall("winhttp\WinHttpCloseHandle", "Ptr", hRequest)

        if !hWebSocket {
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", hConnect)
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", hSession)
            return false
        }

        this.hSession := hSession
        this.hConnect := hConnect
        this.hWebSocket := hWebSocket
        return true
    }

    static Disconnect() {
        if this.hWebSocket {
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", this.hWebSocket)
            this.hWebSocket := 0
        }
        if this.hConnect {
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", this.hConnect)
            this.hConnect := 0
        }
        if this.hSession {
            DllCall("winhttp\WinHttpCloseHandle", "Ptr", this.hSession)
            this.hSession := 0
        }
    }

    static SendAndRecv(msg) {
        if this.busy
            return ""
        this.busy := true
        try {
            if !this.hWebSocket && !this.Connect()
                return ""

            len := StrPut(msg, "UTF-8") - 1
            buf := Buffer(len, 0)
            StrPut(msg, buf, len, "UTF-8")

            ; WINHTTP_WEB_SOCKET_UTF8_MESSAGE_BUFFER_TYPE = 2
            err := DllCall("winhttp\WinHttpWebSocketSend", "Ptr", this.hWebSocket, "UInt", 2, "Ptr", buf, "UInt", len, "UInt")
            if (err != 0) {
                if !this.Connect()
                    return ""
                err := DllCall("winhttp\WinHttpWebSocketSend", "Ptr", this.hWebSocket, "UInt", 2, "Ptr", buf, "UInt", len, "UInt")
                if (err != 0) {
                    this.Disconnect()
                    return ""
                }
            }

            out := ""
            loop {
                bytesRead := 0
                bufType := 0
                rErr := DllCall("winhttp\WinHttpWebSocketReceive", "Ptr", this.hWebSocket, "Ptr", this.recvBuf, "UInt", this.recvBuf.Size, "UInt*", &bytesRead, "UInt*", &bufType, "UInt")
                if (rErr != 0) {
                    this.Disconnect()
                    return ""
                }
                if (bytesRead > 0)
                    out .= StrGet(this.recvBuf, bytesRead, "UTF-8")
                ; 2 = UTF8_MESSAGE (complete), 3 = UTF8_FRAGMENT (more coming), 4 = CLOSE
                if (bufType != 3)
                    break
            }
            return out
        } finally {
            this.busy := false
        }
    }

    static SendRaw(msg) {
        return this.SendAndRecv(msg) != ""
    }

    static Query(q) {
        return this.SendAndRecv(q)
    }

    static Command(cmd) {
        if !this.SendRaw("command " cmd) {
            ; Fallback to CLI only if WebSocket IPC is unavailable
            Run('"' this.cliPath '" command ' cmd, , "Hide")
        }
    }
}

; Pre-warm WebSocket connection on startup
GlazeIpc.Connect()

Glaze(cmd) {
    GlazeIpc.Command(cmd)
}

; ============================================================================
; State Tracking for Omarchy Fullscreen / Full-Width / Scratchpad / Dwindle
; ============================================================================
global ManualSplitWindowId := ""
global LastAutoSplitKey := ""
global FullWidthWindows := Map()     ; winId -> { prevState: "tiling"|"floating", x, y, w, h, hwnd }
global TrueFullscreenPrev := Map()   ; winId -> { prevState: "tiling"|"floating", x, y, w, h, hwnd }
global PoppedWindows := Map()        ; winId -> hwnd
global LastWsBeforeScratchpad := ""

; ============================================================================
; Omarchy `suppress_event maximize` Equivalent
; Windows apps (Chrome, Electron/T3 Code, VS Code, Explorer) often restore a
; saved SW_MAXIMIZE state after launch or on double-click/Snap, which puts
; them into GlazeWM's `fullscreen { maximized: true }` (clipping behind Zebar
; and breaking tiling). Since Win+F uses `maximized: false` and Win+Alt+F uses
; `floating` sized to workingRect, ANY `fullscreen { maximized: true }` window
; is an unwanted native Windows maximize — immediately return it to tiling.
; ============================================================================
SuppressNativeMaximizedWindows() {
    json := GlazeIpc.Query("query windows")
    if (json = "" || !InStr(json, '"maximized":true'))
        return

    parts := StrSplit(json, '{"type":"window"')
    loop parts.Length - 1 {
        chunk := parts[A_Index + 1]
        if InStr(chunk, '"state":{"type":"fullscreen","maximized":true') {
            if RegExMatch(chunk, '"id":"([^"]+)"', &mId) {
                Glaze("--id " mId[1] " set-tiling")
            }
        }
    }
}

; ============================================================================
; Hyprland / Omarchy Dwindle Auto-Tiling
; Automatically sets GlazeWM's split direction along the longest axis of the
; focused tiling window (width >= height -> horizontal, height > width -> vertical),
; creating Hyprland's classic spiral/dwindle layout. Respects manual Win+J toggle
; until focus moves to a different window.
; ============================================================================
AutoDwindleTick() {
    global ManualSplitWindowId, LastAutoSplitKey
    json := GlazeIpc.Query("query focused")
    if (json = "")
        return

    if !InStr(json, '"type":"window"')
        return

    ; Suppress any accidental Windows native maximize on the focused window immediately
    if InStr(json, '"state":{"type":"fullscreen","maximized":true') {
        if RegExMatch(json, '"id":"([^"]+)"', &mMaxId) {
            Glaze("--id " mMaxId[1] " set-tiling")
            ScheduleAutoDwindle(60)
        }
        return
    }

    ; Only compute split direction for tiling windows
    if !InStr(json, '"state":{"type":"tiling"')
        return

    if !RegExMatch(json, '"id":"([^"]+)"', &mId)
        return
    winId := mId[1]

    ; Respect explicit Win+J manual split toggle for the currently focused window
    if (winId = ManualSplitWindowId)
        return

    ; Reset manual override once focus moves to another window
    ManualSplitWindowId := ""

    if !RegExMatch(json, '"width":(\d+),"height":(\d+)', &mSize)
        return
    w := Integer(mSize[1])
    h := Integer(mSize[2])
    if (w <= 0 || h <= 0)
        return

    desired := (w >= h) ? "horizontal" : "vertical"
    key := winId ":" desired
    if (key = LastAutoSplitKey)
        return

    LastAutoSplitKey := key
    Glaze("set-tiling-direction " desired)
}

ScheduleAutoDwindle(delayMs := 40) {
    SetTimer(AutoDwindleTick, -delayMs)
}

; Hook Win32 foreground & un-minimize events so clicking, opening, or restoring
; ANY window updates dwindle split and suppresses native maximize.
global DwindleEventHook := 0
global MinimizeEndHook := 0
global DwindleEventCallback := CallbackCreate(OnWinEventChanged, "F", 7)

OnWinEventChanged(hWinEventHook, event, hwnd, idObject, idChild, idEventThread, dwmsEventTime) {
    ScheduleAutoDwindle(50)
}

; EVENT_SYSTEM_FOREGROUND = 0x0003, EVENT_SYSTEM_MINIMIZEEND = 0x0017
DwindleEventHook := DllCall("user32\SetWinEventHook", "UInt", 0x0003, "UInt", 0x0003, "Ptr", 0, "Ptr", DwindleEventCallback, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")
MinimizeEndHook := DllCall("user32\SetWinEventHook", "UInt", 0x0017, "UInt", 0x0017, "Ptr", 0, "Ptr", DwindleEventCallback, "UInt", 0, "UInt", 0, "UInt", 0, "Ptr")

ToggleManualSplit() {
    global ManualSplitWindowId, LastAutoSplitKey
    json := GlazeIpc.Query("query focused")
    if RegExMatch(json, '"type":"window","id":"([^"]+)"', &mId) {
        ManualSplitWindowId := mId[1]
        LastAutoSplitKey := ""
    }
    Glaze("toggle-tiling-direction")
}

; ============================================================================
; Focused Window & Monitor Geometry Helpers
; ============================================================================
GetFocusedWindowInfo() {
    json := GlazeIpc.Query("query focused")
    if (json = "" || !InStr(json, '"type":"window"'))
        return ""
    info := { id: "", hwnd: 0, stateType: "", shownOnTop: false, maximized: false, x: 0, y: 0, w: 0, h: 0 }
    if RegExMatch(json, '"id":"([^"]+)"', &mId)
        info.id := mId[1]
    if RegExMatch(json, '"handle":(\d+)', &mHwnd)
        info.hwnd := Integer(mHwnd[1])
    if RegExMatch(json, '"state":\{"type":"([^"]+)"', &mSt)
        info.stateType := mSt[1]
    info.shownOnTop := InStr(json, '"shownOnTop":true') > 0
    info.maximized := InStr(json, '"maximized":true') > 0
    if RegExMatch(json, '"width":(\d+),"height":(\d+),"x":(-?\d+),"y":(-?\d+)', &mRect) {
        info.w := Integer(mRect[1])
        info.h := Integer(mRect[2])
        info.x := Integer(mRect[3])
        info.y := Integer(mRect[4])
    }
    return info
}

GetFocusedWindowId() {
    info := GetFocusedWindowInfo()
    return IsObject(info) ? info.id : ""
}

GetFocusedMonitorWorkingRect() {
    json := GlazeIpc.Query("query monitors")
    if (json = "")
        return ""

    parts := StrSplit(json, '{"type":"monitor"')
    if (parts.Length < 2)
        return ""

    targetChunk := ""
    loop parts.Length - 1 {
        chunk := parts[A_Index + 1]
        if InStr(chunk, '"hasFocus":true') {
            targetChunk := chunk
            break
        }
    }
    if (targetChunk = "")
        targetChunk := parts[2]

    if RegExMatch(targetChunk, '"workingRect":\{"left":(-?\d+),"top":(-?\d+),"right":(-?\d+),"bottom":(-?\d+)\}', &mWr) {
        l := Integer(mWr[1]), t := Integer(mWr[2]), r := Integer(mWr[3]), b := Integer(mWr[4])
        return { x: l, y: t, w: r - l, h: b - t }
    }
    return ""
}

; ============================================================================
; Omarchy Fullscreen (Win+F = fullscreen, 0) & Full Width (Win+Alt+F = fullscreen, 1)
; - Win+F: True borderless fullscreen covering Zebar (100% of monitor).
; - Win+Alt+F: Full width/height BELOW Zebar (exact workingRect, zero clipping!).
; - Pressing either again cleanly restores to exact previous tiling/floating state.
; ============================================================================
MapSafeDelete(m, key) {
    if m.Has(key)
        m.Delete(key)
}

SetWindowTopMost(hwnd, onTop) {
    if !hwnd
        return
    try WinSetAlwaysOnTop(onTop ? 1 : 0, "ahk_id " hwnd)
}

RestoreWindowState(winId, hwnd, prev) {
    SetWindowTopMost(hwnd, false)
    if (prev.prevState = "floating" && prev.w > 0 && prev.h > 0) {
        Glaze("--id " winId " set-floating --shown-on-top=false")
        Glaze("--id " winId " position --x-pos " prev.x " --y-pos " prev.y)
        Glaze("--id " winId " size --width " prev.w "px --height " prev.h "px")
    } else {
        Glaze("--id " winId " set-tiling")
    }
    ScheduleAutoDwindle(60)
}

ToggleTrueFullscreen() {
    global FullWidthWindows, TrueFullscreenPrev, PoppedWindows
    info := GetFocusedWindowInfo()
    if !IsObject(info) || info.id = ""
        return

    winId := info.id
    MapSafeDelete(PoppedWindows, winId)

    ; Already in true fullscreen -> restore cleanly
    if (info.stateType = "fullscreen") {
        prev := TrueFullscreenPrev.Has(winId) ? TrueFullscreenPrev[winId] : { prevState: "tiling", x: 0, y: 0, w: 0, h: 0 }
        MapSafeDelete(TrueFullscreenPrev, winId)
        MapSafeDelete(FullWidthWindows, winId)
        RestoreWindowState(winId, info.hwnd, prev)
        return
    }

    ; Transitioning from Full Width -> preserve original pre-FullWidth state
    if FullWidthWindows.Has(winId) {
        TrueFullscreenPrev[winId] := FullWidthWindows[winId]
        MapSafeDelete(FullWidthWindows, winId)
    } else {
        TrueFullscreenPrev[winId] := { prevState: info.stateType, x: info.x, y: info.y, w: info.w, h: info.h }
    }

    ; Omarchy fullscreen, 0: true borderless fullscreen covering Zebar (Zebar uses zOrder: normal)
    Glaze("--id " winId " set-fullscreen --maximized=false --shown-on-top=false")
    if info.hwnd {
        Sleep(30)
        try WinActivate("ahk_id " info.hwnd)
    }
}

ToggleFullWidth() {
    global FullWidthWindows, TrueFullscreenPrev, PoppedWindows
    info := GetFocusedWindowInfo()
    if !IsObject(info) || info.id = ""
        return

    winId := info.id
    MapSafeDelete(PoppedWindows, winId)

    ; Already in Full Width -> restore cleanly back to tiling/floating
    if FullWidthWindows.Has(winId) {
        prev := FullWidthWindows[winId]
        MapSafeDelete(FullWidthWindows, winId)
        RestoreWindowState(winId, info.hwnd, prev)
        return
    }

    wr := GetFocusedMonitorWorkingRect()
    if !IsObject(wr) || wr.w <= 0 || wr.h <= 0
        return

    ; Transitioning from True Fullscreen -> preserve original state
    if (info.stateType = "fullscreen") {
        prev := TrueFullscreenPrev.Has(winId) ? TrueFullscreenPrev[winId] : { prevState: "tiling", x: 0, y: 0, w: 0, h: 0 }
        MapSafeDelete(TrueFullscreenPrev, winId)
        FullWidthWindows[winId] := prev
    } else {
        FullWidthWindows[winId] := { prevState: info.stateType, x: info.x, y: info.y, w: info.w, h: info.h }
    }

    ; Omarchy fullscreen, 1: full workspace below Zebar (never clips under Zebar!)
    SetWindowTopMost(info.hwnd, false)
    Glaze("--id " winId " set-floating --shown-on-top=false")
    Glaze("--id " winId " position --x-pos " wr.x " --y-pos " wr.y)
    Glaze("--id " winId " size --width " wr.w "px --height " wr.h "px")
}

ToggleFloatingClean() {
    global FullWidthWindows, TrueFullscreenPrev, PoppedWindows
    info := GetFocusedWindowInfo()
    if !IsObject(info) || info.id = ""
        return

    MapSafeDelete(FullWidthWindows, info.id)
    MapSafeDelete(TrueFullscreenPrev, info.id)
    MapSafeDelete(PoppedWindows, info.id)
    SetWindowTopMost(info.hwnd, false)
    if (info.stateType = "floating") {
        Glaze("--id " info.id " set-tiling")
    } else {
        Glaze("--id " info.id " set-floating --centered --shown-on-top=false")
    }
    ScheduleAutoDwindle(60)
}

; Omarchy `omarchy-hyprland-window-pop` (Win+O): float ~1300x900 centered & pinned on top; press again to re-tile
TogglePopWindow() {
    global FullWidthWindows, TrueFullscreenPrev, PoppedWindows
    info := GetFocusedWindowInfo()
    if !IsObject(info) || info.id = ""
        return

    winId := info.id
    MapSafeDelete(FullWidthWindows, winId)
    MapSafeDelete(TrueFullscreenPrev, winId)

    if (PoppedWindows.Has(winId) && info.stateType = "floating") {
        MapSafeDelete(PoppedWindows, winId)
        SetWindowTopMost(info.hwnd, false)
        Glaze("--id " winId " set-tiling")
        ScheduleAutoDwindle(60)
        return
    }

    wr := GetFocusedMonitorWorkingRect()
    popW := IsObject(wr) ? Min(1300, Floor(wr.w * 0.72)) : 1200
    popH := IsObject(wr) ? Min(900, Floor(wr.h * 0.78)) : 800
    PoppedWindows[winId] := info.hwnd
    Glaze("--id " winId " set-floating --centered --shown-on-top")
    Glaze("--id " winId " size --width " popW "px --height " popH "px")
    Glaze("--id " winId " position --centered")
    SetWindowTopMost(info.hwnd, true)
    ScheduleAutoDwindle(60)
}

; ============================================================================
; Omarchy Per-Monitor Workspace Helpers (each monitor owns its own 1..10 block)
; Monitor 0 -> 1..10, Monitor 1 -> 11..20, Monitor 2 -> 21..30
; ============================================================================
GetMonitorBaseFromChunk(chunk, fallbackIdx) {
    ; Prefer deriving base directly from a numeric workspace name on that monitor
    if RegExMatch(chunk, '"type":"workspace"[^}]*"name":"(\d+)"', &mWs) {
        wsNum := Integer(mWs[1])
        return Floor((wsNum - 1) / 10) * 10
    }
    return (fallbackIdx <= 2 ? fallbackIdx : 0) * 10
}

GetFocusedMonitorBase() {
    json := GlazeIpc.Query("query monitors")
    if (json = "")
        return 0

    parts := StrSplit(json, '{"type":"monitor"')
    if (parts.Length <= 2)
        return 0

    ; 1. Primary: monitor that GlazeWM reports as focused
    loop parts.Length - 1 {
        idx := A_Index - 1
        chunk := parts[A_Index + 1]
        if InStr(chunk, '"hasFocus":true')
            return GetMonitorBaseFromChunk(chunk, idx)
    }

    ; 2. Fallback: monitor containing the mouse cursor
    CoordMode("Mouse", "Screen")
    MouseGetPos(&mx, &my)
    loop parts.Length - 1 {
        idx := A_Index - 1
        chunk := parts[A_Index + 1]
        if RegExMatch(chunk, '"hasFocus":(?:true|false),"width":(\d+),"height":(\d+),"x":(-?\d+),"y":(-?\d+)', &mRect) {
            mw := Integer(mRect[1]), mh := Integer(mRect[2]), rx := Integer(mRect[3]), ry := Integer(mRect[4])
            if (mx >= rx && mx < rx + mw && my >= ry && my < ry + mh)
                return GetMonitorBaseFromChunk(chunk, idx)
        }
    }
    return 0
}

GetFocusedWorkspaceName() {
    json := GlazeIpc.Query("query workspaces")
    if (json = "")
        return ""
    parts := StrSplit(json, '{"type":"workspace"')
    loop parts.Length - 1 {
        chunk := parts[A_Index + 1]
        if InStr(chunk, '"hasFocus":true') {
            if RegExMatch(chunk, '"name":"([^"]+)"', &m)
                return m[1]
        }
    }
    return ""
}

ResolveMonitorWorkspace(slot) {
    return GetFocusedMonitorBase() + slot
}

FocusMonitorWs(slot) {
    ws := ResolveMonitorWorkspace(slot)
    Glaze("focus --workspace " ws)
    ScheduleAutoDwindle(60)
}

MoveAndFocusMonitorWs(slot) {
    winId := GetFocusedWindowId()
    ws := ResolveMonitorWorkspace(slot)
    Glaze("move --workspace " ws)
    Glaze("focus --workspace " ws)
    if (winId != "")
        Glaze("focus --container-id " winId)
    ScheduleAutoDwindle(80)
}

MoveSilentMonitorWs(slot) {
    ws := ResolveMonitorWorkspace(slot)
    Glaze("move --workspace " ws)
    ScheduleAutoDwindle(80)
}

; Omarchy Scratchpad (Win+S toggle, Win+Alt+S move silently)
ToggleScratchpad() {
    global LastWsBeforeScratchpad
    curWs := GetFocusedWorkspaceName()
    if (curWs = "scratchpad") {
        if (LastWsBeforeScratchpad != "" && LastWsBeforeScratchpad != "scratchpad")
            Glaze("focus --workspace " LastWsBeforeScratchpad)
        else
            Glaze("focus --recent-workspace")
    } else {
        if (curWs != "")
            LastWsBeforeScratchpad := curWs
        Glaze("focus --workspace scratchpad")
    }
    ScheduleAutoDwindle(60)
}

MoveToScratchpadSilent() {
    Glaze("move --workspace scratchpad")
    ScheduleAutoDwindle(80)
}

StepMonitorWs(delta) {
    curWs := GetFocusedWorkspaceName()
    if (curWs != "" && RegExMatch(curWs, '^\d+$')) {
        wsNum := Integer(curWs)
        base := Floor((wsNum - 1) / 10) * 10
        slot := wsNum - base
        nextSlot := slot + delta
        if (nextSlot < 1 || nextSlot > 10)
            return
        Glaze("focus --workspace " (base + nextSlot))
        ScheduleAutoDwindle(60)
        return
    }
    Glaze(delta > 0 ? "focus --next-active-workspace-on-monitor" : "focus --prev-active-workspace-on-monitor")
    ScheduleAutoDwindle(60)
}

MoveWindowToMonitor(dir) {
    winId := GetFocusedWindowId()
    Glaze("move --workspace-in-direction " dir)
    if (winId != "")
        Glaze("focus --container-id " winId)
    else
        Glaze("focus --workspace-in-direction " dir)
    ScheduleAutoDwindle(80)
}

CycleMonitor(delta) {
    json := GlazeIpc.Query("query monitors")
    if (json = "")
        return
    parts := StrSplit(json, '{"type":"monitor"')
    monCount := parts.Length - 1
    if (monCount < 2)
        return
    focusedIdx := 0
    loop monCount {
        if InStr(parts[A_Index + 1], '"hasFocus":true') {
            focusedIdx := A_Index - 1
            break
        }
    }
    nextIdx := Mod(focusedIdx + delta + monCount, monCount)
    Glaze("focus --monitor " nextIdx)
    ScheduleAutoDwindle(50)
}

; ============================================================================
; Hyprland-style Super + Mouse Drag (Move / Resize floating windows anywhere)
; If dragging a tiled window, automatically floats it first so it never fights
; GlazeWM's tiling tree.
; ============================================================================
EnsureFloatingForMouseDrag(hwnd) {
    WinActivate("ahk_id " hwnd)
    Sleep(15)
    info := GetFocusedWindowInfo()
    if IsObject(info) && info.stateType = "tiling" {
        Glaze("--id " info.id " set-floating --shown-on-top=false")
        Sleep(20)
    }
}

#LButton::{
    CoordMode("Mouse", "Screen")
    MouseGetPos(&startX, &startY, &hwnd)
    if !hwnd
        return
    cls := WinGetClass("ahk_id " hwnd)
    if (cls = "Progman" || cls = "WorkerW" || cls = "Shell_TrayWnd" || cls = "Shell_SecondaryTrayWnd")
        return
    EnsureFloatingForMouseDrag(hwnd)
    WinGetPos(&winX, &winY, &winW, &winH, "ahk_id " hwnd)
    while GetKeyState("LButton", "P") {
        MouseGetPos(&curX, &curY)
        dx := curX - startX
        dy := curY - startY
        if (dx != 0 || dy != 0)
            WinMove(winX + dx, winY + dy, , , "ahk_id " hwnd)
        Sleep(10)
    }
}

#RButton::{
    CoordMode("Mouse", "Screen")
    MouseGetPos(&startX, &startY, &hwnd)
    if !hwnd
        return
    cls := WinGetClass("ahk_id " hwnd)
    if (cls = "Progman" || cls = "WorkerW" || cls = "Shell_TrayWnd" || cls = "Shell_SecondaryTrayWnd")
        return
    EnsureFloatingForMouseDrag(hwnd)
    WinGetPos(&winX, &winY, &winW, &winH, "ahk_id " hwnd)
    while GetKeyState("RButton", "P") {
        MouseGetPos(&curX, &curY)
        newW := Max(240, winW + (curX - startX))
        newH := Max(160, winH + (curY - startY))
        WinMove(winX, winY, newW, newH, "ahk_id " hwnd)
        Sleep(10)
    }
}

; ============================================================================
; Windows Taskbar & Zebar Top Bar Visibility
; ============================================================================
global TaskbarHidden := true

SetTaskbarVisible(visible) {
    global TaskbarHidden
    TaskbarHidden := !visible
    for cls in ["ahk_class Shell_TrayWnd", "ahk_class Shell_SecondaryTrayWnd"] {
        hwnd := WinExist(cls)
        if hwnd {
            if visible
                WinShow("ahk_id " hwnd)
            else
                WinHide("ahk_id " hwnd)
        }
    }
}

EnforceHiddenTaskbar() {
    global TaskbarHidden
    if !TaskbarHidden
        return
    for cls in ["ahk_class Shell_TrayWnd", "ahk_class Shell_SecondaryTrayWnd"] {
        hwnd := WinExist(cls)
        if hwnd && DllCall("IsWindowVisible", "Ptr", hwnd)
            WinHide("ahk_id " hwnd)
    }
}

ToggleZebarTopBar() {
    if ProcessExist("zebar.exe") {
        Run("taskkill /IM zebar.exe /F", , "Hide")
    } else {
        Run('"C:\Program Files\glzr.io\Zebar\zebar.exe" startup', , "Hide")
    }
}

CleanupOnExit(*) {
    global DwindleEventHook, MinimizeEndHook
    if DwindleEventHook
        DllCall("user32\UnhookWinEvent", "Ptr", DwindleEventHook)
    if MinimizeEndHook
        DllCall("user32\UnhookWinEvent", "Ptr", MinimizeEndHook)
    GlazeIpc.Disconnect()
    SetTaskbarVisible(true)
}

SetTaskbarVisible(false)
SetTimer(EnforceHiddenTaskbar, 1000)
SetTimer(SuppressNativeMaximizedWindows, 1000)
SetTimer(SuppressNativeMaximizedWindows, -250)
OnExit(CleanupOnExit)

; ============================================================================
; Omarchy / Hyprland Keybindings (Super = Win) — Parity with tiling-v2.conf
; ============================================================================

; --- Focus windows / monitors (Super + Arrows) ---
#Left::{
    Glaze("focus --direction left")
    ScheduleAutoDwindle(40)
}
#Right::{
    Glaze("focus --direction right")
    ScheduleAutoDwindle(40)
}
#Up::{
    Glaze("focus --direction up")
    ScheduleAutoDwindle(40)
}
#Down::{
    Glaze("focus --direction down")
    ScheduleAutoDwindle(40)
}

; --- Focus monitor directly (Super + Ctrl + Arrows & Ctrl + Alt + Tab) ---
#^Left::{
    Glaze("focus --workspace-in-direction left")
    ScheduleAutoDwindle(50)
}
#^Right::{
    Glaze("focus --workspace-in-direction right")
    ScheduleAutoDwindle(50)
}
#^Up::{
    Glaze("focus --workspace-in-direction up")
    ScheduleAutoDwindle(50)
}
#^Down::{
    Glaze("focus --workspace-in-direction down")
    ScheduleAutoDwindle(50)
}
^!Tab::CycleMonitor(1)
^!+Tab::CycleMonitor(-1)

; --- Swap / move focused window (Super + Shift + Arrows) ---
#+Left::{
    Glaze("move --direction left")
    ScheduleAutoDwindle(50)
}
#+Right::{
    Glaze("move --direction right")
    ScheduleAutoDwindle(50)
}
#+Up::{
    Glaze("move --direction up")
    ScheduleAutoDwindle(50)
}
#+Down::{
    Glaze("move --direction down")
    ScheduleAutoDwindle(50)
}

; --- Move focused window to another monitor & follow (Super + Shift + Ctrl + Arrows) ---
#+^Left::MoveWindowToMonitor("left")
#+^Right::MoveWindowToMonitor("right")
#+^Up::MoveWindowToMonitor("up")
#+^Down::MoveWindowToMonitor("down")

; --- Move workspace to another monitor (Super + Shift + Alt + Arrows, Omarchy parity) ---
#+!Left::{
    Glaze("move-workspace --direction left")
    ScheduleAutoDwindle(60)
}
#+!Right::{
    Glaze("move-workspace --direction right")
    ScheduleAutoDwindle(60)
}
#+!Up::{
    Glaze("move-workspace --direction up")
    ScheduleAutoDwindle(60)
}
#+!Down::{
    Glaze("move-workspace --direction down")
    ScheduleAutoDwindle(60)
}

; --- Resize windows (Super + - / =, Shift for height; Super + R for resize mode) ---
#-::{
    Glaze("resize --width -5%")
    ScheduleAutoDwindle(60)
}
#=::{
    Glaze("resize --width +5%")
    ScheduleAutoDwindle(60)
}
#+-::{
    Glaze("resize --height -5%")
    ScheduleAutoDwindle(60)
}
#+=::{
    Glaze("resize --height +5%")
    ScheduleAutoDwindle(60)
}
#r::Glaze("wm-enable-binding-mode --name resize")

LaunchTerminal() {
    ; Ensure split direction is up-to-date for the current window before spawning
    AutoDwindleTick()
    wez := "C:\Program Files\WezTerm\wezterm-gui.exe"
    if FileExist(wez)
        Run('"' wez '"')
    else
        Run("powershell.exe")
}

LaunchFlowLauncher() {
    ; Mask Win cleanly before releasing it so Start Menu / input switcher never opens
    SendInput("{Blind}{vkE8}{LWin up}{RWin up}")
    Sleep(20)
    SendInput("!{Space}")
}

CloseFocusedWindow() {
    global FullWidthWindows, TrueFullscreenPrev, PoppedWindows
    winId := GetFocusedWindowId()
    if (winId != "") {
        MapSafeDelete(FullWidthWindows, winId)
        MapSafeDelete(TrueFullscreenPrev, winId)
        MapSafeDelete(PoppedWindows, winId)
    }
    Glaze("close")
    ScheduleAutoDwindle(80)
    SetTimer(AutoDwindleTick, -200)
}

; --- Window actions (Omarchy tiling-v2.conf exact parity) ---
#w::CloseFocusedWindow()
#q::CloseFocusedWindow()
#f::ToggleTrueFullscreen()        ; Omarchy fullscreen, 0 (true fullscreen covering Zebar)
#!f::ToggleFullWidth()            ; Omarchy fullscreen, 1 (full width below Zebar, zero clipping)
#t::ToggleFloatingClean()         ; Omarchy togglefloating (centered)
#o::TogglePopWindow()             ; Omarchy omarchy-hyprland-window-pop (float & pin on top)
#j::ToggleManualSplit()           ; Omarchy layoutmsg, togglesplit
#s::ToggleScratchpad()            ; Omarchy togglespecialworkspace, scratchpad
#!s::MoveToScratchpadSilent()     ; Omarchy movetoworkspacesilent, special:scratchpad
#Enter::LaunchTerminal()          ; Omarchy terminal
#Space::LaunchFlowLauncher()      ; Omarchy launcher (Flow Launcher)
#+Space::ToggleZebarTopBar()      ; Omarchy toggle top bar (Waybar -> Zebar)
#`::Glaze("wm-cycle-focus")       ; Cycle focus between tiling/floating layers

; --- Omarchy utility shortcuts (utilities.conf parity) ---
#^l::DllCall("user32.dll\LockWorkStation")
#^t::Run("taskmgr.exe")
#^a::Run("ms-settings:sound")
#^w::Run("ms-settings:network-wifi")
#^b::Run("ms-settings:bluetooth")
#^q::Run("calc.exe")

; --- Cycle workspaces on focused monitor (Super + Tab / Shift+Tab / Ctrl+Tab, Super + Alt + Left/Right, Super + Scroll) ---
#Tab::{
    Glaze("focus --next-active-workspace-on-monitor")
    ScheduleAutoDwindle(60)
}
#+Tab::{
    Glaze("focus --prev-active-workspace-on-monitor")
    ScheduleAutoDwindle(60)
}
#^Tab::{
    Glaze("focus --recent-workspace")
    ScheduleAutoDwindle(60)
}
#!Left::StepMonitorWs(-1)
#!Right::StepMonitorWs(1)
#WheelUp::StepMonitorWs(-1)
#WheelDown::StepMonitorWs(1)

; --- Switch workspace on focused monitor (Super + 1..9, 0 = 10) ---
#1::FocusMonitorWs(1)
#2::FocusMonitorWs(2)
#3::FocusMonitorWs(3)
#4::FocusMonitorWs(4)
#5::FocusMonitorWs(5)
#6::FocusMonitorWs(6)
#7::FocusMonitorWs(7)
#8::FocusMonitorWs(8)
#9::FocusMonitorWs(9)
#0::FocusMonitorWs(10)

; --- Move window to workspace & follow on focused monitor (Super + Shift + 1..9, 0 = 10) ---
#+1::MoveAndFocusMonitorWs(1)
#+2::MoveAndFocusMonitorWs(2)
#+3::MoveAndFocusMonitorWs(3)
#+4::MoveAndFocusMonitorWs(4)
#+5::MoveAndFocusMonitorWs(5)
#+6::MoveAndFocusMonitorWs(6)
#+7::MoveAndFocusMonitorWs(7)
#+8::MoveAndFocusMonitorWs(8)
#+9::MoveAndFocusMonitorWs(9)
#+0::MoveAndFocusMonitorWs(10)

; --- Move window to workspace WITHOUT following on focused monitor (Super + Shift + Alt + 1..9, 0 = 10) ---
#+!1::MoveSilentMonitorWs(1)
#+!2::MoveSilentMonitorWs(2)
#+!3::MoveSilentMonitorWs(3)
#+!4::MoveSilentMonitorWs(4)
#+!5::MoveSilentMonitorWs(5)
#+!6::MoveSilentMonitorWs(6)
#+!7::MoveSilentMonitorWs(7)
#+!8::MoveSilentMonitorWs(8)
#+!9::MoveSilentMonitorWs(9)
#+!0::MoveSilentMonitorWs(10)

; --- WM controls ---
#+b::SetTaskbarVisible(TaskbarHidden)
#+p::Glaze("wm-toggle-pause")
#+w::Glaze("wm-redraw")
#+r::{
    Glaze("wm-reload-config")
    Reload()
}
#+e::{
    SetTaskbarVisible(true)
    Glaze("wm-exit")
    ExitApp()
}
