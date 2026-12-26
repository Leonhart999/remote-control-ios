use std::{
    collections::HashMap,
    path::PathBuf,
    sync::{Arc, Mutex},
    time::Duration,
};

use anyhow::{Context, Result};
use iroh::{EndpointId, endpoint::Connection};
use rc_files::{RecvOutcome, TransferJobSnapshot};
use tokio_util::sync::CancellationToken;

use super::{TransferHub, new_job_id, platform};

#[derive(Default)]
pub(crate) struct Host {
    #[cfg(feature = "desktop")]
    pub(crate) desktops: Mutex<HashMap<usize, (EndpointId, bool)>>,
    pub(crate) connections: Mutex<HashMap<usize, (EndpointId, Connection)>>,
    pub(crate) hub: Arc<TransferHub>,
    #[cfg(feature = "desktop")]
    pub(crate) inbox: Mutex<std::collections::VecDeque<(String, String)>>,
    #[cfg(feature = "desktop")]
    pub(crate) received_notices: Mutex<std::collections::VecDeque<(String, String, String, PathBuf, u32)>>,
    #[cfg(win_mac_desktop)]
    receiving: Arc<()>,
}

struct Scope {
    dest: PathBuf,
    has_user_home: bool,
}

impl Scope {
    fn load(service: bool, configured: Option<&str>, allow_public: bool) -> Result<Self> {
        let result = crate::term_proc::as_file_user(service, |home| {
            let dest = platform::default_dir(home, configured, true)?;
            Ok(Self { dest, has_user_home: true })
        });
        #[cfg(windows)]
        if service && allow_public && result.as_ref().is_err_and(|e| e.is::<crate::term_proc::NoFileUser>()) {
            let dest = platform::public_download_dir()?;
            return Ok(Self { dest, has_user_home: false });
        }
        #[cfg(not(windows))]
        let _ = allow_public;
        result
    }
}

impl Host {
    #[cfg(win_mac_desktop)]
    pub(crate) fn receiving(&self) -> bool {
        Arc::strong_count(&self.receiving) > 1
    }

    pub(crate) fn disconnect(&self, peer: Option<EndpointId>) {
        let connections = self.connections.lock().unwrap();
        for (device, conn) in connections.values() {
            if peer.is_none_or(|id| id == *device) {
                conn.close(crate::net::CLOSE_STOPPED.into(), b"file transfer stopped");
            }
        }
        drop(connections);
        match peer {
            Some(id) => self.hub.cancel_peer(id),
            None => self.hub.cancel_all(),
        }
    }

    pub(crate) async fn serve<F>(
        &self,
        conn: &Connection,
        id: EndpointId,
        service: bool,
        configured: Option<String>,
        access: impl Fn() -> F + Send + Sync + 'static,
        on_complete: impl Fn(TransferJobSnapshot) + Send + Sync + 'static,
    ) -> Result<()>
    where
        F: std::future::Future<Output = Option<bool>> + Send + 'static,
    {
        let allow_public = access().await.context("file permission changed")?;
        let scope = tokio::task::spawn_blocking(move || {
            Scope::load(service, configured.as_deref(), allow_public)
        })
        .await??;
        if conn.close_reason().is_some() {
            return Ok(());
        }

        let job_id = new_job_id()?;
        let cancel = CancellationToken::new();
        self.hub.register_cancel(job_id.clone(), Some(id), cancel.clone());
        #[cfg(win_mac_desktop)]
        let _receiving = Arc::clone(&self.receiving);

        let guard_cancel = cancel.clone();
        let guard_conn = conn.clone();
        let has_home = scope.has_user_home;
        let monitor = tokio::spawn(async move {
            let mut tick = tokio::time::interval(Duration::from_millis(300));
            loop {
                tokio::select! {
                    _ = guard_cancel.cancelled() => break,
                    _ = guard_conn.closed() => break,
                    _ = tick.tick() => {
                        let ok = access().await.is_some_and(|public| public || has_home);
                        if !ok {
                            guard_conn.close(crate::net::CLOSE_DENIED.into(), b"file access revoked");
                            guard_cancel.cancel();
                            break;
                        }
                    }
                }
            }
        });

        let hub = self.hub.clone();
        let outcome = rc_files::recv_batch(
            conn,
            id.to_string(),
            job_id.clone(),
            &scope.dest,
            self.hub.tracker(),
            cancel.clone(),
            move |snap| hub.upsert(snap),
            |_| anyhow::bail!("text is not accepted on file upload connection"),
        )
        .await;

        cancel.cancel();
        monitor.abort();
        self.hub.finish_cancel(&job_id);

        if let Ok(RecvOutcome::Files(snap)) = outcome {
            if snap.phase == rc_files::Phase::Completed {
                on_complete(snap);
            }
            return Ok(());
        }
        outcome.map(|_| ())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use rc_proto::files::FILES_ALPN;
    use tokio::time::timeout;

    #[tokio::test]
    async fn stop_files_closes_with_terminal_code() -> Result<()> {
        use iroh::{
            Endpoint, RelayMode,
            endpoint::{ConnectionError, presets::Minimal},
        };
        let bind = || {
            Endpoint::builder(Minimal)
                .alpns(vec![FILES_ALPN.to_vec()])
                .relay_mode(RelayMode::Disabled)
                .bind_addr("127.0.0.1:0")
                .unwrap()
                .bind()
        };
        let (a, b) = tokio::try_join!(bind(), bind())?;
        let addr = b.bound_sockets().into_iter().find(|a| a.is_ipv4() && a.ip().is_loopback()).unwrap();
        let (client, server) = tokio::join!(
            a.connect(crate::net::dial_addr(b.id(), &[addr], &[]), FILES_ALPN),
            async { b.accept().await.unwrap().await.unwrap() },
        );
        let host = Host::default();
        host.connections.lock().unwrap().insert(server.stable_id(), (a.id(), server.clone()));
        host.disconnect(None);
        assert!(matches!(
            timeout(Duration::from_secs(5), client?.closed()).await?,
            ConnectionError::ApplicationClosed(c)
                if c.error_code.into_inner() == u64::from(crate::net::CLOSE_STOPPED)
        ));
        a.close().await;
        b.close().await;
        Ok(())
    }
}
