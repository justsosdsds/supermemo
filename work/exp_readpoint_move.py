"""实验：阅读位置在什么操作下被写入。

全自动：启动原版 → 激活窗口 → 在文章里滚动 → 关闭 → 对比 compon.dat 的 read point。

关键点
- 用 ctypes 直接发 WM_KEYDOWN 给 SupMemo 的子窗口，避免 SendKeys 被前台干扰
- 原版三处需要注意：启动弹窗（Question / TProgressBox）要先关
"""
import ctypes
import os
import shutil
import subprocess
import sys
import time
from ctypes import wintypes

sys.path.insert(0, r'F:\Projects\逆向\tools')
import smwrite as W
import sm_readpoint as RP

SRC = r'C:\supermemo\systems\EXTEST_base'
DST = r'C:\supermemo\systems\EX_READPOS'
SM = r'C:\supermemo\sm19.exe'

user32 = ctypes.WinDLL('user32', use_last_error=True)
user32.EnumWindows.argtypes = [ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM), wintypes.LPARAM]
user32.GetWindowTextW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
user32.GetClassNameW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
user32.SetForegroundWindow.argtypes = [wintypes.HWND]
user32.PostMessageW.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]
user32.GetWindowRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]

WM_KEYDOWN = 0x0100
WM_KEYUP = 0x0101
WM_CLOSE = 0x0010
VK_NEXT = 0x22   # PageDown
VK_DOWN = 0x28


def windows_of(pid):
    out = []

    @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    def cb(hwnd, lparam):
        p = wintypes.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(p))
        if p.value == pid:
            buf = ctypes.create_unicode_buffer(256)
            user32.GetWindowTextW(hwnd, buf, 256)
            cls = ctypes.create_unicode_buffer(256)
            user32.GetClassNameW(hwnd, cls, 256)
            if user32.IsWindowVisible(hwnd):
                out.append((hwnd, buf.value, cls.value))
        return True

    user32.EnumWindows(cb, 0)
    return out


def dump_windows(pid, tag):
    print('  [%s] 可见窗口:' % tag)
    for h, title, cls in windows_of(pid):
        r = wintypes.RECT()
        user32.GetWindowRect(h, ctypes.byref(r))
        print('    hwnd=0x%x class=%-28s rect=(%d,%d,%d,%d) title=%r'
              % (h, cls, r.left, r.top, r.right, r.bottom, title[:50]))
    return windows_of(pid)


def press(hwnd, vk, times=1):
    for _ in range(times):
        user32.PostMessageW(hwnd, WM_KEYDOWN, vk, 0)
        time.sleep(0.05)
        user32.PostMessageW(hwnd, WM_KEYUP, vk, 0)
        time.sleep(0.15)


def snapshot(coll, tag):
    P = W.paths(coll)
    comp = open(P['comp'], 'rb').read()
    info = W.parse_elements(open(P['info'], 'rb').read())
    print('  [%s]' % tag)
    for e in info:
        if e['compon_pos'] < 0:
            continue
        rp = RP.read_point(comp, e['compon_pos'])
        print('    slot%-2d Start=%-4d Len=%-2d Comp=%d Scroll=%-4d Scaled=%d'
              % (e['slot'], rp['start'], rp['length'],
                 rp['component'], rp['scroll_top'], rp['scaled']))


def main():
    if os.path.exists(DST):
        shutil.rmtree(DST)
    shutil.copytree(SRC, DST)
    print('副本: %s' % DST)
    snapshot(DST, '初始')

    print()
    print('启动原版...')
    proc = subprocess.Popen([SM, DST])
    time.sleep(9)
    if proc.poll() is not None:
        print('原版启动后立即退出')
        return

    wins = dump_windows(proc.pid, '加载后')

    # 关掉可能的弹窗：找标题含 Question / Collecting 的
    for h, title, cls in wins:
        if 'Collecting' in title or 'Question' in title:
            print('  发送 Enter 给弹窗 %r' % title)
            press(h, 0x0D)
            time.sleep(1)

    wins = dump_windows(proc.pid, '处理后')

    # 找元素窗口（TElWind 才是显示正文、接收滚动的那个）
    el_hwnd = None
    app_hwnd = None
    for h, title, cls in wins:
        if cls == 'TElWind':
            el_hwnd = h
        elif 'SuperMemo' in title:
            app_hwnd = h
    main_hwnd = el_hwnd or app_hwnd
    if not main_hwnd:
        print('未找到主窗口')
        proc.terminate()
        return
    print()
    print('元素窗口 hwnd=0x%x (TElWind=%s)' % (main_hwnd, bool(el_hwnd)))
    user32.SetForegroundWindow(main_hwnd)
    time.sleep(0.5)
    press(main_hwnd, VK_NEXT, 8)
    time.sleep(1)
    print('再发送 Down x5')
    press(main_hwnd, VK_DOWN, 5)
    time.sleep(1)

    # 切换到别的元素再切回来，触发保存
    print('发送 Tab（切换焦点）')
    press(main_hwnd, 0x09)
    time.sleep(1)

    print()
    print('关闭原版...')
    user32.PostMessageW(main_hwnd, WM_CLOSE, 0, 0)
    try:
        proc.wait(timeout=15)
    except subprocess.TimeoutExpired:
        proc.terminate()
        proc.wait(timeout=10)
    time.sleep(3)

    print()
    snapshot(DST, '关闭后')


if __name__ == '__main__':
    main()
