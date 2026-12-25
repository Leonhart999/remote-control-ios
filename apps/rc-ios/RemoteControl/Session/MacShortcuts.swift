import Foundation

/// The key bar for a Mac host (`AppModel.hostMac`): mirrors Android's complete `MAC_KEY_DEFS`
/// catalogue (`MacHostKeys.kt`) with Mac keys, shortcuts, repeat flags, and subtle danger styling
/// on destructive actions (⌘Q, ⌥⌘Esc). Each key sends the PC scan the Mac host maps to it.
extension KeyBar {
    /// Left to right clusters for a Mac host. Each cluster is its own literal so the Swift type
    /// checker never sees one long expression.
    static let macClusters: [[Key]] = [
        macCommonEditKeys,
        macEscapeKeys,
        macModifierKeys,
        macDeleteAndSpaceKeys,
        macArrowKeys,
        macNavigationKeys,
        macSystemKeys,
        macBrowserKeys,
        macFunctionKeys,
    ]

    private static let cmd = [MacKeys.command]
    private static let ctl = [MacKeys.control]
    private static let opt = [MacKeys.option]
    private static let shiftCmd = [MacKeys.shift, MacKeys.command]
    private static let ctlCmd = [MacKeys.control, MacKeys.command]
    private static let optCmd = [MacKeys.option, MacKeys.command]

    private static let macCommonEditKeys: [Key] = [
        Key(id: "mac_copy", label: "⌘C", scan: 0x2E, mods: cmd, spoken: "拷贝"),
        Key(id: "mac_paste", label: "⌘V", scan: 0x2F, mods: cmd, spoken: "粘贴"),
        Key(id: "mac_undo", label: "⌘Z", scan: 0x2C, mods: cmd, spoken: "撤销"),
        Key(id: "mac_all", label: "⌘A", scan: 0x1E, mods: cmd, spoken: "全选"),
        Key(id: "mac_cut", label: "⌘X", scan: 0x2D, mods: cmd, spoken: "剪切"),
        Key(id: "mac_redo", label: "⇧⌘Z", scan: 0x2C, mods: shiftCmd, spoken: "重做"),
        Key(id: "mac_save", label: "⌘S", scan: 0x1F, mods: cmd, spoken: "保存"),
        Key(id: "mac_find", label: "⌘F", scan: 0x21, mods: cmd, spoken: "查找"),
        Key(id: "mac_del_line", label: "⌘⌫", scan: Scan.backspace, mods: cmd, spoken: "删除整行前"),
        Key(id: "mac_del_word", label: "⌥⌫", scan: Scan.backspace, mods: opt, spoken: "删除单词"),
    ]

    private static let macEscapeKeys: [Key] = [
        Key(id: "mac_esc", label: "esc", scan: Scan.esc, spoken: "Esc 键"),
        Key(id: "mac_app_switch", label: "⌘Tab", scan: Scan.tab, mods: cmd, spoken: "切换应用"),
        Key(id: "mac_tab", label: "⇥", scan: Scan.tab, symbol: "arrow.right.to.line", spoken: "Tab 键"),
    ]

    private static let macModifierKeys: [Key] = [
        Key(id: "mac_cmd", label: "⌘", scan: MacKeys.command, mod: true, symbol: "command", spoken: "Command 键"),
        Key(id: "mac_opt", label: "⌥", scan: MacKeys.option, mod: true, symbol: "option", spoken: "Option 键"),
        Key(id: "mac_ctrl", label: "⌃", scan: MacKeys.control, mod: true, symbol: "control", spoken: "Control 键"),
        Key(id: "mac_shift", label: "⇧", scan: MacKeys.shift, mod: true, symbol: "shift", spoken: "Shift 键"),
    ]

    private static let macDeleteAndSpaceKeys: [Key] = [
        Key(id: "mac_delete", label: "⌫", scan: Scan.backspace, repeats: true, symbol: "delete.left", spoken: "删除"),
        Key(id: "mac_fwd_delete", label: "⌦", scan: Scan.delete, repeats: true, symbol: "delete.right", spoken: "向前删除"),
        Key(id: "mac_return", label: "↩", scan: Scan.enter, symbol: "return", spoken: "换行"),
        Key(id: "mac_space", label: "space", scan: Scan.space, repeats: true, spoken: "空格"),
    ]

    private static let macArrowKeys: [Key] = [
        Key(id: "mac_left", label: "←", scan: Scan.left, repeats: true, symbol: "arrow.left", spoken: "左方向键"),
        Key(id: "mac_up", label: "↑", scan: Scan.up, repeats: true, symbol: "arrow.up", spoken: "上方向键"),
        Key(id: "mac_down", label: "↓", scan: Scan.down, repeats: true, symbol: "arrow.down", spoken: "下方向键"),
        Key(id: "mac_right", label: "→", scan: Scan.right, repeats: true, symbol: "arrow.right", spoken: "右方向键"),
    ]

    private static let macNavigationKeys: [Key] = [
        Key(id: "mac_line_start", label: "⌘←", scan: Scan.left, mods: cmd, spoken: "行首"),
        Key(id: "mac_line_end", label: "⌘→", scan: Scan.right, mods: cmd, spoken: "行尾"),
        Key(id: "mac_doc_top", label: "⌘↑", scan: Scan.up, mods: cmd, spoken: "文首"),
        Key(id: "mac_doc_end", label: "⌘↓", scan: Scan.down, mods: cmd, spoken: "文尾"),
        Key(id: "mac_word_left", label: "⌥←", scan: Scan.left, mods: opt, spoken: "上一词"),
        Key(id: "mac_word_right", label: "⌥→", scan: Scan.right, mods: opt, spoken: "下一词"),
        Key(id: "mac_pgup", label: "PgUp", scan: Scan.pgUp, spoken: "上翻页"),
        Key(id: "mac_pgdn", label: "PgDn", scan: Scan.pgDn, spoken: "下翻页"),
    ]

    private static let macSystemKeys: [Key] = [
        Key(id: "mac_spotlight", label: "⌘Space", scan: Scan.space, mods: cmd, spoken: "聚焦搜索"),
        Key(id: "mac_input_src", label: "⌃Space", scan: Scan.space, mods: ctl, spoken: "切换输入法"),
        Key(id: "mac_mission", label: "⌃↑", scan: Scan.up, mods: ctl, spoken: "调度中心"),
        Key(id: "mac_app_windows", label: "⌃↓", scan: Scan.down, mods: ctl, spoken: "应用窗口"),
        Key(id: "mac_space_left", label: "⌃←", scan: Scan.left, mods: ctl, spoken: "左边的桌面"),
        Key(id: "mac_space_right", label: "⌃→", scan: Scan.right, mods: ctl, spoken: "右边的桌面"),
        Key(id: "mac_show_desktop", label: "F11", scan: Scan.f(11), spoken: "显示桌面"),
        Key(id: "mac_window_cycle", label: "⌘`", scan: 0x29, mods: cmd, spoken: "同应用切窗"),
        Key(id: "mac_hide", label: "⌘H", scan: 0x23, mods: cmd, spoken: "隐藏"),
        Key(id: "mac_minimize", label: "⌘M", scan: 0x32, mods: cmd, spoken: "最小化"),
        Key(id: "mac_fullscreen", label: "⌃⌘F", scan: 0x21, mods: ctlCmd, spoken: "全屏"),
        Key(id: "mac_close_win", label: "⌘W", scan: 0x11, mods: cmd, spoken: "关闭窗口"),
        Key(id: "mac_quit", label: "⌘Q", scan: 0x10, mods: cmd, danger: true, spoken: "退出应用"),
        Key(id: "mac_force_quit", label: "⌥⌘Esc", scan: Scan.esc, mods: optCmd, danger: true, spoken: "强制退出"),
        Key(id: "mac_lock", label: "⌃⌘Q", scan: 0x10, mods: ctlCmd, spoken: "锁定屏幕"),
        Key(id: "mac_shot_full", label: "⇧⌘3", scan: 0x04, mods: shiftCmd, spoken: "截屏"),
        Key(id: "mac_shot_area", label: "⇧⌘4", scan: 0x05, mods: shiftCmd, spoken: "截取区域"),
        Key(id: "mac_shot_tool", label: "⇧⌘5", scan: 0x06, mods: shiftCmd, spoken: "截屏与录屏"),
        Key(id: "mac_emoji", label: "⌃⌘Space", scan: Scan.space, mods: ctlCmd, spoken: "表情与符号"),
        Key(id: "mac_settings", label: "⌘,", scan: 0x33, mods: cmd, spoken: "设置"),
    ]

    private static let macBrowserKeys: [Key] = [
        Key(id: "mac_new_tab", label: "⌘T", scan: 0x14, mods: cmd, spoken: "新标签"),
        Key(id: "mac_reopen_tab", label: "⇧⌘T", scan: 0x14, mods: shiftCmd, spoken: "重开标签"),
        Key(id: "mac_reload", label: "⌘R", scan: 0x13, mods: cmd, spoken: "刷新"),
        Key(id: "mac_new", label: "⌘N", scan: 0x31, mods: cmd, spoken: "新建"),
    ]

    private static let macFunctionKeys: [Key] = (1...12).map { n in
        Key(id: "mac_f\(n)", label: "F\(n)", scan: Scan.f(n))
    }
}
