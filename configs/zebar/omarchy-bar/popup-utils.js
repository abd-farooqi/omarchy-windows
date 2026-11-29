// Shared popup lifecycle helper for Omarchy Zebar popups (Zebar v3.1.1 / zebar@3.0 / Tauri v2)
window.OmarchyPopup = {
  init(zebar, widgetName) {
    let closing = false;
    const openedAt = Date.now();
    let blurTimer = null;
    let unlistenFocus = null;

    function getTauriWindow() {
      try {
        const w = zebar.currentWidget();
        return w?.window?.tauri ?? w?.tauriWindow ?? null;
      } catch {
        return null;
      }
    }

    function cancelPendingBlur() {
      if (blurTimer) {
        clearTimeout(blurTimer);
        blurTimer = null;
      }
    }

    async function closeSelf(reason = 'manual') {
      if (closing) return;
      closing = true;
      cancelPendingBlur();

      try {
        if (reason === 'blur') {
          localStorage.setItem(
            'omarchy_popup_last_blur',
            JSON.stringify({ name: widgetName, ts: Date.now() })
          );
        }
      } catch {}

      try {
        if (typeof unlistenFocus === 'function') {
          unlistenFocus();
          unlistenFocus = null;
        }
      } catch {}

      try {
        const w = zebar.currentWidget();
        if (typeof w?.close === 'function') {
          await w.close();
          return;
        }
        const tauriWin = w?.window?.tauri ?? w?.tauriWindow;
        if (tauriWin && typeof tauriWin.close === 'function') {
          await tauriWin.close();
          return;
        }
      } catch (err) {
        console.error('[popup] window.close failed:', err);
      }

      // Fallback: stop via Zebar backend command
      try {
        const w = zebar.currentWidget();
        const invoke = window.__TAURI_INTERNALS__?.invoke;
        if (invoke && w?.packId && w?.name) {
          await Promise.allSettled([
            invoke('stop_widget_preset', {
              packId: w.packId,
              widgetName: w.name,
              presetName: 'default',
            }),
            invoke('stop_widget_preset', {
              packId: w.packId,
              widgetName: w.name,
              presetName: 'secondary',
            }),
          ]);
        }
      } catch (err) {
        console.error('[popup] fallback stop_widget_preset failed:', err);
      }
    }

    function scheduleBlurClose() {
      if (closing) return;
      // Always enforce a 300ms mount grace period so transient Win32 focus settles
      // (especially when switching from another popup) never kill a freshly opened popup.
      const elapsed = Date.now() - openedAt;
      if (elapsed < 300) return;

      cancelPendingBlur();
      // Delay slightly (85ms) so clicking another button on the top bar delivers its
      // mousedown cleanly before Win32 tears down this popup window.
      blurTimer = setTimeout(async () => {
        blurTimer = null;
        if (closing) return;
        const tw = getTauriWindow();
        if (tw && typeof tw.isFocused === 'function') {
          try {
            if (await tw.isFocused()) return;
          } catch {}
        }
        closeSelf('blur');
      }, 85);
    }

    // Close immediately on Escape (capture phase so focused inputs/sliders don't swallow it)
    window.addEventListener(
      'keydown',
      (e) => {
        if (e.key === 'Escape') {
          e.preventDefault();
          closeSelf('escape');
        }
      },
      true
    );

    // Native Tauri window focus-changed listener
    const tauriWin = getTauriWindow();
    if (tauriWin && typeof tauriWin.onFocusChanged === 'function') {
      tauriWin
        .onFocusChanged(({ payload: focused }) => {
          if (focused) {
            cancelPendingBlur();
          } else {
            scheduleBlurClose();
          }
        })
        .then((unlisten) => {
          unlistenFocus = unlisten;
        })
        .catch(() => {});
    }

    // Secondary DOM blur/focus guard
    window.addEventListener('focus', cancelPendingBlur);
    window.addEventListener('blur', scheduleBlurClose);

    // Ensure keyboard focus enters the webview so Escape works right away
    requestAnimationFrame(() => {
      try {
        window.focus();
      } catch {}
    });

    return { closeSelf };
  },
};
