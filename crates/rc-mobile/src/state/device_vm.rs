use rc_proto::proto::{PLATFORM_WINDOWS, form_word, is_mobile, normalize_form};

/// Per-peer discovery facts; neither the OS nor pairing is inferred from a name or a route.
#[derive(Debug, Clone, Copy)]
pub struct DeviceVm<'a> {
    pub id: &'a str,
    pub name: &'a str,
    pub platform: u8,
    pub form: u8,
    pub remembered: bool,
}

impl<'a> DeviceVm<'a> {
    pub fn display_name(&self) -> &'a str {
        if self.name.is_empty() {
            self.id
        } else {
            self.name
        }
    }

    pub fn form_name(&self) -> &'static str {
        form_word(normalize_form(self.platform, self.form))
    }

    /// An offline paired Windows host can still have local vault settings.
    /// This is NOT the live session's can_unlock report.
    pub fn shows_windows_unlock_settings(&self) -> bool {
        self.remembered && self.platform == PLATFORM_WINDOWS && !is_mobile(self.platform, self.form)
    }
}

pub fn unlock_devices<'a>(devices: &'a [DeviceVm<'a>]) -> impl Iterator<Item = &'a DeviceVm<'a>> {
    devices.iter().filter(|d| d.shows_windows_unlock_settings())
}

#[cfg(test)]
mod tests {
    use super::*;
    use rc_proto::proto::*;

    #[test]
    fn paired_windows_only_not_similarly_named_devices_or_generic_pcs() {
        let host = DeviceVm {
            id: "win",
            name: "Office",
            platform: PLATFORM_WINDOWS,
            form: FORM_LAPTOP,
            remembered: true,
        };
        let group = [
            DeviceVm {
                id: "mac",
                platform: PLATFORM_MACOS,
                ..host
            },
            DeviceVm {
                id: "linux",
                platform: PLATFORM_LINUX,
                ..host
            },
            DeviceVm {
                id: "pc",
                platform: PLATFORM_PC,
                ..host
            },
            DeviceVm {
                id: "phone",
                platform: PLATFORM_ANDROID,
                form: FORM_PHONE,
                ..host
            },
            DeviceVm {
                id: "tablet",
                form: FORM_TABLET,
                ..host
            },
            DeviceVm {
                id: "guest",
                remembered: false,
                ..host
            },
            host,
        ];
        assert_eq!(
            unlock_devices(&group).map(|d| d.id).collect::<Vec<_>>(),
            ["win"]
        );
        assert_eq!(unlock_devices(&[]).count(), 0);
        assert_eq!(host.form_name(), "laptop");
        let unknown = DeviceVm {
            id: "stable-id",
            name: "",
            platform: PLATFORM_PC,
            form: FORM_UNKNOWN,
            remembered: false,
        };
        assert_eq!(unknown.form_name(), "");
        assert_eq!(unknown.display_name(), "stable-id");
    }
}
