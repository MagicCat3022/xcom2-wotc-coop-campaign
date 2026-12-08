//! The build pin. The PE header of XCom2.exe (TimeDateStamp, SizeOfImage, CheckSum) selects a row of BUILDS; every
//! patch site of that row is checked against the bytes the row was written for before anything is patched. An
//! exe whose header no row names, or whose bytes differ at a site, is unknown: the DLL patches nothing but the bridge,
//! and the bridge only where its own site still holds the expected bytes (so script can read `exe=unknown`).
//! tools/native_pins.json lists the same exe for the installer, by its SHA-256.

/// The three header fields that pick a row.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Header {
    pub timestamp: u32,
    pub size_of_image: u32,
    pub checksum: u32,
}

impl std::fmt::Display for Header {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "timestamp {:#x} size {:#x} checksum {:#x}", self.timestamp, self.size_of_image, self.checksum)
    }
}

/// The header of a PE32+ image (the start of the mapped module or of the file: the headers are the same). None when
/// the bytes are not a PE32+ header.
pub fn read_header(image: &[u8]) -> Option<Header> {
    let u16_at = |at: usize| Some(u16::from_le_bytes(image.get(at..at + 2)?.try_into().ok()?));
    let u32_at = |at: usize| Some(u32::from_le_bytes(image.get(at..at + 4)?.try_into().ok()?));
    if u16_at(0)? != 0x5a4d {
        return None;
    }
    let nt = u32_at(0x3c)? as usize;
    if u32_at(nt)? != 0x4550 {
        return None;
    }
    let optional = nt + 24;
    if u16_at(optional)? != 0x20b {
        return None;
    }
    Some(Header { timestamp: u32_at(nt + 8)?, size_of_image: u32_at(optional + 0x38)?, checksum: u32_at(optional + 0x40)? })
}

/// A vtable slot this DLL swaps: the slot's RVA, the RVA of the game's function it must hold, and that function's
/// first bytes.
#[derive(Debug)]
pub struct Slot {
    pub name: &'static str,
    pub rva: usize,
    pub target: usize,
    pub head: &'static [u8],
}

/// One exe this DLL knows, and its patch sites.
#[derive(Debug)]
pub struct Build {
    pub name: &'static str,
    pub header: Header,
    /// UXComEngine's FExec vtable (its FExec part at +0x60, set in the constructor at +0xc1fa93): slot 0 is
    /// UXComEngine::Exec(this, Cmd, Ar). Every engine Exec goes through it (AActor::ConsoleCommand +0x5c9ee0 calls
    /// [[GEngine+0x60]] at +0x5ca064); nothing calls the function directly.
    pub exec: Slot,
}

/// Steam build 8270065 (2022-02-22): SHA-256 d830aad0bdc5aea35e3a62f51cbd7f0c22b4d297ac3c02cdea37a746fde110ae,
/// 32,006,600 bytes.
pub const STEAM_8270065: Build = Build {
    name: "steam-8270065",
    header: Header { timestamp: 0x6215_62fa, size_of_image: 0x020c_7000, checksum: 0x01e8_d519 },
    exec: Slot {
        name: "UXComEngine::Exec",
        rva: 0x17d_fb88,
        target: 0xb9_2120,
        // mov rax, rsp; mov [rax+18h], r8; mov [rax+10h], rdx; mov [rax+8], rcx; push rbp
        head: &[0x48, 0x8b, 0xc4, 0x4c, 0x89, 0x40, 0x18, 0x48, 0x89, 0x50, 0x10, 0x48, 0x89, 0x48, 0x08, 0x55],
    },
};

pub const BUILDS: &[Build] = &[STEAM_8270065];

/// The row whose header this is.
pub fn select(header: &Header) -> Option<&'static Build> {
    BUILDS.iter().find(|b| b.header == *header)
}

/// The loaded image, read by RVA.
pub trait Image {
    fn base(&self) -> usize;
    /// Copies out.len() bytes from base + rva; false when they are not all inside the image.
    fn read(&self, rva: usize, out: &mut [u8]) -> bool;
}

/// Ok when the slot holds the game's function and the function starts with the expected bytes.
pub fn check_slot(image: &dyn Image, slot: &Slot) -> Result<(), String> {
    let mut held = [0u8; 8];
    if !image.read(slot.rva, &mut held) {
        return Err(format!("{}: slot +{:#x} is outside the image", slot.name, slot.rva));
    }
    let held = u64::from_le_bytes(held) as usize;
    let want = image.base().wrapping_add(slot.target);
    if held != want {
        return Err(format!("{}: slot +{:#x} holds +{:#x}, not +{:#x}", slot.name, slot.rva,
            held.wrapping_sub(image.base()), slot.target));
    }
    let mut head = vec![0u8; slot.head.len()];
    if !image.read(slot.target, &mut head) || head != slot.head {
        return Err(format!("{}: +{:#x} starts {}, not {}", slot.name, slot.target, hex(&head), hex(slot.head)));
    }
    Ok(())
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// What the pin allows: the exe's row (None: unknown), the bridge slot to swap (None: no bridge), and one line per
/// reason the exe counts as unknown.
#[derive(Debug)]
pub struct Pin {
    pub build: Option<&'static Build>,
    pub bridge: Option<&'static Slot>,
    pub notes: Vec<String>,
}

pub fn decide(header: Option<Header>, image: &dyn Image) -> Pin {
    let mut notes = Vec::new();
    let row = match header {
        Some(h) => {
            let row = select(&h);
            if row.is_none() {
                notes.push(format!("unknown exe: no row for {h}"));
            }
            row
        }
        None => {
            notes.push("unknown exe: no PE32+ header".to_string());
            None
        }
    };
    if let Some(build) = row {
        return match check_slot(image, &build.exec) {
            Ok(()) => Pin { build: Some(build), bridge: Some(&build.exec), notes },
            Err(why) => {
                notes.push(format!("unknown exe: the header is {}'s, but {why}", build.name));
                Pin { build: None, bridge: None, notes }
            }
        };
    }
    // an exe no row names: the bridge only, where a row's bridge site still holds its bytes
    let bridge = BUILDS.iter().map(|b| &b.exec).find(|slot| check_slot(image, slot).is_ok());
    Pin { build: None, bridge, notes }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// An image in a buffer, loaded at a made-up base.
    struct Fake {
        base: usize,
        bytes: Vec<u8>,
    }

    impl Image for Fake {
        fn base(&self) -> usize {
            self.base
        }
        fn read(&self, rva: usize, out: &mut [u8]) -> bool {
            match self.bytes.get(rva..rva + out.len()) {
                Some(src) => {
                    out.copy_from_slice(src);
                    true
                }
                None => false,
            }
        }
    }

    const BASE: usize = 0x7ff6_1000_0000;

    /// A PE32+ header with these fields, and the Steam build's Exec slot and function bytes in place.
    fn steam_image(header: Header) -> Fake {
        let slot = &STEAM_8270065.exec;
        let mut bytes = vec![0u8; slot.rva + 8];
        bytes[0..2].copy_from_slice(b"MZ");
        bytes[0x3c..0x40].copy_from_slice(&0x100u32.to_le_bytes());
        bytes[0x100..0x104].copy_from_slice(b"PE\0\0");
        bytes[0x108..0x10c].copy_from_slice(&header.timestamp.to_le_bytes());
        bytes[0x118..0x11a].copy_from_slice(&0x20bu16.to_le_bytes());
        bytes[0x118 + 0x38..0x118 + 0x3c].copy_from_slice(&header.size_of_image.to_le_bytes());
        bytes[0x118 + 0x40..0x118 + 0x44].copy_from_slice(&header.checksum.to_le_bytes());
        bytes[slot.rva..slot.rva + 8].copy_from_slice(&((BASE + slot.target) as u64).to_le_bytes());
        bytes[slot.target..slot.target + slot.head.len()].copy_from_slice(slot.head);
        Fake { base: BASE, bytes }
    }

    fn other_header() -> Header {
        Header { timestamp: 0x6215_62fb, ..STEAM_8270065.header }
    }

    #[test]
    fn steam_header_selects_its_row_and_the_bridge() {
        // break: compare one header field less, or read SizeOfImage from the wrong offset
        let image = steam_image(STEAM_8270065.header);
        let pin = decide(read_header(&image.bytes), &image);
        assert_eq!(pin.build.map(|b| b.name), Some("steam-8270065"));
        assert!(pin.bridge.is_some());
        assert!(pin.notes.is_empty(), "{:?}", pin.notes);
    }

    #[test]
    fn a_changed_byte_at_the_exec_function_makes_the_exe_unknown_and_patches_nothing() {
        // break: check only the slot's pointer, not the function's first bytes
        let mut image = steam_image(STEAM_8270065.header);
        image.bytes[STEAM_8270065.exec.target + 3] ^= 0xff;
        let pin = decide(read_header(&image.bytes), &image);
        assert!(pin.build.is_none());
        assert!(pin.bridge.is_none());
        assert!(pin.notes[0].contains("+0xb92120 starts"), "{:?}", pin.notes);
    }

    #[test]
    fn a_slot_that_points_elsewhere_makes_the_exe_unknown() {
        // break: accept any pointer in the slot
        let mut image = steam_image(STEAM_8270065.header);
        let rva = STEAM_8270065.exec.rva;
        image.bytes[rva..rva + 8].copy_from_slice(&((BASE + 0x1234) as u64).to_le_bytes());
        let pin = decide(read_header(&image.bytes), &image);
        assert!(pin.build.is_none() && pin.bridge.is_none());
        assert!(pin.notes[0].contains("holds +0x1234"), "{:?}", pin.notes);
    }

    #[test]
    fn unknown_header_keeps_only_a_bridge_whose_bytes_match() {
        // break: install the bridge on an unknown header without its byte check, or report the exe as known
        let image = steam_image(other_header());
        let pin = decide(read_header(&image.bytes), &image);
        assert!(pin.build.is_none());
        assert_eq!(pin.bridge.map(|s| s.rva), Some(STEAM_8270065.exec.rva));
        assert!(pin.notes[0].starts_with("unknown exe: no row for timestamp 0x621562fb"), "{:?}", pin.notes);

        let mut changed = steam_image(other_header());
        changed.bytes[STEAM_8270065.exec.target] = 0xcc;
        assert!(decide(read_header(&changed.bytes), &changed).bridge.is_none());
    }

    #[test]
    fn a_slot_outside_the_image_is_no_match() {
        // break: read past the image's end
        let mut image = steam_image(other_header());
        image.bytes.truncate(STEAM_8270065.exec.rva + 4);
        assert!(check_slot(&image, &STEAM_8270065.exec).unwrap_err().contains("outside the image"));
    }

    #[test]
    fn header_of_something_else_is_none() {
        // break: skip the MZ, PE or PE32+ magic check
        let mut image = steam_image(STEAM_8270065.header);
        image.bytes[0x118] = 0x0b;
        image.bytes[0x119] = 0x01;    // PE32 (0x10b)
        assert_eq!(read_header(&image.bytes), None);
        assert_eq!(read_header(b"MZ"), None);
    }
}
