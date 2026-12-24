//! Linux power management: display wake and active-session idle inhibition.

use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use tokio::sync::oneshot;
use tokio::time::timeout;

pub static STAY_AWAKE: AtomicBool = AtomicBool::new(true);
static WAKE_ON_CONNECT: AtomicBool = AtomicBool::new(true);

pub fn set_wake_on_connect(on: bool) {
    WAKE_ON_CONNECT.store(on, Ordering::SeqCst);
}

pub fn wake_on_connect() -> bool {
    WAKE_ON_CONNECT.load(Ordering::SeqCst)
}

/// Best-effort display wake for GNOME, KDE, and X11.
pub async fn wake_display_async() {
    let _ = timeout(Duration::from_millis(1500), async {
        if crate::wayland::desktop_is("GNOME") {
            if let Ok(bus) = zbus::Connection::session().await {
                if let Ok(dc) = zbus::Proxy::new(
                    &bus,
                    "org.gnome.Mutter.DisplayConfig",
                    "/org/gnome/Mutter/DisplayConfig",
                    "org.gnome.Mutter.DisplayConfig",
                )
                .await
                {
                    let _ = dc.set_property("PowerSaveMode", 0i32).await;
                }
                if let Ok(saver) = zbus::Proxy::new(
                    &bus,
                    "org.gnome.ScreenSaver",
                    "/org/gnome/ScreenSaver",
                    "org.gnome.ScreenSaver",
                )
                .await
                {
                    let _ = saver.call::<_, _, ()>("SetActive", &(false,)).await;
                }
            }
        } else if crate::wayland::desktop_is("KDE") {
            if let Ok(bus) = zbus::Connection::session().await {
                if let Ok(saver) = zbus::Proxy::new(
                    &bus,
                    "org.freedesktop.ScreenSaver",
                    "/org/freedesktop/ScreenSaver",
                    "org.freedesktop.ScreenSaver",
                )
                .await
                {
                    let _ = saver.call::<_, _, ()>("SimulateUserActivity", &()).await;
                }
            }
        }
    })
    .await;

    if std::env::var_os("WAYLAND_DISPLAY").is_none() && std::env::var_os("DISPLAY").is_some() {
        let _ = tokio::task::spawn_blocking(crate::x11::wake_display).await;
    }
}

pub fn stay_awake_on_mains() {}

/// RAII guard that inhibits desktop idle blanking while a remote session is active.
pub struct Awake {
    _release: Option<oneshot::Sender<()>>,
}

impl Awake {
    pub fn enter() -> Self {
        let Ok(handle) = tokio::runtime::Handle::try_current() else {
            return Self { _release: None };
        };
        let (tx, rx) = oneshot::channel();
        handle.spawn(inhibit_idle(rx));
        Self { _release: Some(tx) }
    }
}

async fn inhibit_idle(rx: oneshot::Receiver<()>) {
    let Ok(Ok(bus)) = timeout(Duration::from_secs(2), zbus::Connection::session()).await else {
        return;
    };

    // GNOME SessionManager idle inhibit (flags = 8: inhibit session idle).
    if let Ok(Ok(sm)) = timeout(
        Duration::from_secs(1),
        zbus::Proxy::new(
            &bus,
            "org.gnome.SessionManager",
            "/org/gnome/SessionManager",
            "org.gnome.SessionManager",
        ),
    )
    .await
    {
        if let Ok(Ok(cookie)) = timeout(
            Duration::from_secs(1),
            sm.call::<_, _, u32>("Inhibit", &("remote-control", 0u32, "Remote desktop session active", 8u32)),
        )
        .await
        {
            let _ = rx.await;
            let _ = timeout(Duration::from_secs(1), sm.call::<_, _, ()>("Uninhibit", &(cookie,))).await;
            return;
        }
    }

    // Fallback: freedesktop ScreenSaver idle inhibit (KDE / XFCE / others).
    if let Ok(Ok(saver)) = timeout(
        Duration::from_secs(1),
        zbus::Proxy::new(
            &bus,
            "org.freedesktop.ScreenSaver",
            "/org/freedesktop/ScreenSaver",
            "org.freedesktop.ScreenSaver",
        ),
    )
    .await
    {
        if let Ok(Ok(cookie)) = timeout(
            Duration::from_secs(1),
            saver.call::<_, _, u32>("Inhibit", &("remote-control", "Remote desktop session active")),
        )
        .await
        {
            let _ = rx.await;
            let _ = timeout(Duration::from_secs(1), saver.call::<_, _, ()>("UnInhibit", &(cookie,))).await;
        }
    }
}
