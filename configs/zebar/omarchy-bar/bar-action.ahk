#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off

if A_Args.Length < 1
    ExitApp()

action := A_Args[1]
arg2 := A_Args.Length >= 2 ? A_Args[2] : ""

switch action {
    case "launcher":
        SendInput("!{Space}")
    case "start":
        SendInput("{LWin}")
    case "quicksettings":
        SendInput("#a")
    case "notifications":
        SendInput("#n")
    case "taskmgr":
        Run("taskmgr.exe")
    case "sound":
        Run("ms-settings:apps-volume")
    case "sound-output":
        Run("ms-settings:sound")
    case "wifi":
        Run("ms-settings:network-wifi")
    case "bluetooth":
        Run("ms-settings:bluetooth")
    case "battery":
        Run("ms-settings:powersleep")
    case "explorer":
        Run("explorer.exe")
    case "terminal":
        wez := "C:\Program Files\WezTerm\wezterm-gui.exe"
        Run(FileExist(wez) ? '"' wez '"' : "powershell.exe")
    case "lock":
        DllCall("user32.dll\LockWorkStation")
    case "sleep":
        DllCall("PowrProf\SetSuspendState", "Int", 0, "Int", 0, "Int", 0)
    case "signout":
        Run("shutdown.exe /l", , "Hide")
    case "restart":
        Run("shutdown.exe /r /t 0", , "Hide")
    case "shutdown":
        Run("shutdown.exe /s /t 0", , "Hide")
    case "brightness":
        if arg2 != "" {
            val := Max(5, Min(100, Integer(arg2)))
            ok := false
            try {
                wmi := ComObjGet("winmgmts:\\.\root\WMI")
                for item in wmi.ExecQuery("SELECT * FROM WmiMonitorBrightnessMethods") {
                    item.WmiSetBrightness(1, val)
                    ok := true
                }
            }
            if !ok {
                Run('powershell.exe -NoProfile -WindowStyle Hidden -Command "(Get-CimInstance -Namespace root/WMI -ClassName WmiMonitorBrightnessMethods).WmiSetBrightness(1,' val ')"', , "Hide")
            }
        }
    case "powermode":
        guid := ""
        if arg2 = "saver"
            guid := "{961cc777-2547-4f9d-8174-7d86181b8a7a}"
        else if arg2 = "balanced"
            guid := "{00000000-0000-0000-0000-000000000000}"
        else if arg2 = "performance"
            guid := "{ded574b5-45a0-4f42-8737-46345c09c238}"
        if guid != "" {
            try {
                guidBuf := Buffer(16, 0)
                if (DllCall("ole32.dll\CLSIDFromString", "WStr", guid, "Ptr", guidBuf, "Int") = 0) {
                    DllCall("powrprof.dll\PowerSetActiveOverlayScheme", "Ptr", guidBuf, "UInt")
                }
            }
        }
    case "get-control-state":
        b := -1
        try {
            wmi := ComObjGet("winmgmts:\\.\root\WMI")
            for item in wmi.ExecQuery("SELECT CurrentBrightness FROM WmiMonitorBrightness") {
                b := Integer(item.CurrentBrightness)
                break
            }
        }
        mode := "balanced"
        try {
            guidBuf := Buffer(16, 0)
            if (DllCall("powrprof.dll\PowerGetEffectiveOverlayScheme", "Ptr", guidBuf, "UInt") = 0) {
                strBuf := Buffer(80, 0)
                DllCall("ole32.dll\StringFromGUID2", "Ptr", guidBuf, "Ptr", strBuf, "Int", 40)
                g := StrLower(StrGet(strBuf, "UTF-16"))
                if InStr(g, "961cc777-2547-4f9d-8174-7d86181b8a7a")
                    mode := "saver"
                else if InStr(g, "ded574b5-45a0-4f42-8737-46345c09c238")
                    mode := "performance"
                else
                    mode := "balanced"
            }
        }
        FileAppend('{"brightness":' b ',"powerMode":"' mode '"}', "*")
}
ExitApp()
