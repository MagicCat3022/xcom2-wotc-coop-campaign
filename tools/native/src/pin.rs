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

/// A function of the game this DLL calls itself: its RVA and first bytes.
#[derive(Debug)]
pub struct Func {
    pub name: &'static str,
    pub rva: usize,
    pub head: &'static [u8],
}

/// A call (E8 rel32) of a game function that this DLL points at its own wrapper, through 12 bytes of padding (int3)
/// near it that it fills with `mov rax, imm64; jmp rax`.
#[derive(Debug)]
pub struct Call {
    pub rva: usize,
    pub target: Func,
    pub cave: usize,
}

/// A conditional jump (0F 8x rel32) this DLL points elsewhere: its six bytes in the row's exe, the RVA it goes to
/// instead, and the first bytes there.
#[derive(Debug)]
pub struct Jump {
    pub rva: usize,
    pub bytes: [u8; 6],
    pub to: usize,
    pub to_head: &'static [u8],
}

/// The sites of the link part (link/mod.rs), in the engine's reliable channel. UFxsChannel is the XCom channel, which
/// carries every remote command and history piece; its vtable is at 0x166ac78.
#[derive(Debug)]
pub struct LinkSites {
    /// UFxsChannel's ReceivedNak(this, NakPacketId) slot (vtable +0x2b8; UNetConnection::ReceivedNak +0x942c10 calls it
    /// for every packet id in a gap of the acks): the game's UChannel::ReceivedNak sends every unacked bunch of that
    /// packet again under a new packet id.
    pub received_nak: Slot,
    /// UFxsChannel::Tick(this) (vtable +0x2c0): before the channel's open is acked it sends bunches older than 1 s
    /// again; after that it only drains the channel's queue.
    pub tick: Slot,
    /// UNetConnection::SendRawBunch(this, Bunch, AllowMerge), which the resend timer calls as UFxsChannel::Tick does:
    /// it gives the bunch the next packet id and the time and returns that id.
    pub send_raw_bunch: Func,
    /// UNetConnection::ReceivedPacket(this, Reader), called once per packet from ReceivedRawPacket.
    pub received_packet: Call,
    /// The jumps of ReceivedPacket from a failed read to its ack of the packet: an error after the ack flag or the
    /// acked packet id (to the ack at +0x94349f), and in a bunch after its size or its data, or a channel type above 7
    /// or without a class (to the ack at +0x943474). Each goes to the code after its ack instead.
    pub bad_read: [Jump; 6],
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
    pub link: LinkSites,
}

// ReceivedPacket's code after its ack in a bunch (mov [rbp-48h], r12; mov rcx, [rbp-50h]: the bunch's destructor)
const AFTER_BUNCH_ACK: &[u8] = &[0x4c, 0x89, 0x65, 0xb8, 0x48, 0x8b, 0x4d, 0xb0];
// ReceivedPacket's code after its ack outside a bunch (lea r11, [rsp+1F0h]: the return)
const AFTER_ACK: &[u8] = &[0x4c, 0x8d, 0x9c, 0x24, 0xf0, 0x01, 0x00, 0x00];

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
    link: LinkSites {
        received_nak: Slot {
            name: "UChannel::ReceivedNak",
            rva: 0x166_af30,
            target: 0x94_2990,
            // mov rax, rsp; push rdi; push r14; push r15; sub rsp, 0E0h
            head: &[0x48, 0x8b, 0xc4, 0x57, 0x41, 0x56, 0x41, 0x57, 0x48, 0x81, 0xec, 0xe0, 0x00, 0x00, 0x00, 0x48],
        },
        tick: Slot {
            name: "UFxsChannel::Tick",
            rva: 0x166_af38,
            target: 0x9b_7870,
            // mov rax, rsp; push rdi; sub rsp, 120h; mov qword [rsp+20h], -2
            head: &[0x48, 0x8b, 0xc4, 0x57, 0x48, 0x81, 0xec, 0x20, 0x01, 0x00, 0x00, 0x48, 0xc7, 0x44, 0x24, 0x20],
        },
        send_raw_bunch: Func {
            name: "UNetConnection::SendRawBunch",
            rva: 0x94_8d60,
            // mov rax, rsp; push rdi; sub rsp, 0E0h; mov qword [rsp+20h], -2
            head: &[0x48, 0x8b, 0xc4, 0x57, 0x48, 0x81, 0xec, 0xe0, 0x00, 0x00, 0x00, 0x48, 0xc7, 0x44, 0x24, 0x20],
        },
        received_packet: Call {
            rva: 0x94_370a,
            target: Func {
                name: "UNetConnection::ReceivedPacket",
                rva: 0x94_2d20,
                // mov rax, rsp; push rbp; push r12; push r13; push r14; push r15; lea rbp, [rax-118h]
                head: &[0x48, 0x8b, 0xc4, 0x55, 0x41, 0x54, 0x41, 0x55, 0x41, 0x56, 0x41, 0x57, 0x48, 0x8d, 0xa8, 0xe8],
            },
            cave: 0x94_3684,
        },
        bad_read: [
            Jump { rva: 0x94_2edb, bytes: [0x0f, 0x85, 0xaf, 0x05, 0x00, 0x00], to: 0x94_34a5, to_head: AFTER_ACK },
            Jump { rva: 0x94_2f2a, bytes: [0x0f, 0x85, 0x60, 0x05, 0x00, 0x00], to: 0x94_34a5, to_head: AFTER_ACK },
            Jump { rva: 0x94_3123, bytes: [0x0f, 0x85, 0x3c, 0x03, 0x00, 0x00], to: 0x94_347b, to_head: AFTER_BUNCH_ACK },
            Jump { rva: 0x94_313e, bytes: [0x0f, 0x85, 0x21, 0x03, 0x00, 0x00], to: 0x94_347b, to_head: AFTER_BUNCH_ACK },
            Jump { rva: 0x94_3236, bytes: [0x0f, 0x87, 0x29, 0x02, 0x00, 0x00], to: 0x94_347b, to_head: AFTER_BUNCH_ACK },
            Jump { rva: 0x94_3247, bytes: [0x0f, 0x84, 0x18, 0x02, 0x00, 0x00], to: 0x94_347b, to_head: AFTER_BUNCH_ACK },
        ],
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

/// Ok when the function starts with the expected bytes.
pub fn check_func(image: &dyn Image, func: &Func) -> Result<(), String> {
    starts(image, func.rva, func.head).map_err(|held| format!("{}: +{:#x} starts {held}, not {}", func.name, func.rva,
        hex(func.head)))
}

/// Ok when the bytes at rva are want; else the bytes held there.
fn starts(image: &dyn Image, rva: usize, want: &[u8]) -> Result<(), String> {
    let mut held = vec![0u8; want.len()];
    if !image.read(rva, &mut held) {
        return Err("outside the image".to_string());
    }
    if held != want {
        return Err(hex(&held));
    }
    Ok(())
}

/// Ok when the call leads to its function, the function starts as expected, and the cave is 12 bytes of padding.
pub fn check_call(image: &dyn Image, call: &Call) -> Result<(), String> {
    let mut code = [0u8; 5];
    if !image.read(call.rva, &mut code) {
        return Err(format!("the call at +{:#x} is outside the image", call.rva));
    }
    let to = (call.rva as i64 + 5 + i32::from_le_bytes([code[1], code[2], code[3], code[4]]) as i64) as usize;
    if code[0] != 0xe8 || to != call.target.rva {
        return Err(format!("+{:#x} holds {}, not a call of +{:#x}", call.rva, hex(&code), call.target.rva));
    }
    check_func(image, &call.target)?;
    starts(image, call.cave, &[0xcc; 12])
        .map_err(|held| format!("+{:#x} holds {held}, not 12 bytes of padding", call.cave))
}

/// Ok when the jump holds its bytes and its new target starts as expected.
pub fn check_jump(image: &dyn Image, jump: &Jump) -> Result<(), String> {
    starts(image, jump.rva, &jump.bytes)
        .map_err(|held| format!("the jump at +{:#x} holds {held}, not {}", jump.rva, hex(&jump.bytes)))?;
    starts(image, jump.to, jump.to_head)
        .map_err(|held| format!("+{:#x} starts {held}, not {}", jump.to, hex(jump.to_head)))
}

/// Ok when every site of the link part holds the bytes the row was written for.
pub fn check_link(image: &dyn Image, link: &LinkSites) -> Result<(), String> {
    check_slot(image, &link.received_nak)?;
    check_slot(image, &link.tick)?;
    check_func(image, &link.send_raw_bunch)?;
    check_call(image, &link.received_packet)?;
    link.bad_read.iter().try_for_each(|jump| check_jump(image, jump))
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
        return match check_slot(image, &build.exec).map(|()| check_link(image, &build.link)) {
            Ok(Ok(())) => Pin { build: Some(build), bridge: Some(&build.exec), notes },
            // the bridge stays, so script reads exe=unknown and tells the player
            Ok(Err(why)) => {
                notes.push(format!("unknown exe: the header is {}'s, but {why}", build.name));
                Pin { build: None, bridge: Some(&build.exec), notes }
            }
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

    /// A PE32+ header with these fields, and the Steam build's sites with the bytes its row names in place.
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
        let mut put = |rva: usize, data: &[u8]| bytes[rva..rva + data.len()].copy_from_slice(data);
        let link = &STEAM_8270065.link;
        for slot in [slot, &link.received_nak, &link.tick] {
            put(slot.rva, &((BASE + slot.target) as u64).to_le_bytes());
            put(slot.target, slot.head);
        }
        put(link.send_raw_bunch.rva, link.send_raw_bunch.head);
        let call = &link.received_packet;
        put(call.rva, &[0xe8]);
        put(call.rva + 1, &((call.target.rva as i64 - call.rva as i64 - 5) as i32).to_le_bytes());
        put(call.target.rva, call.target.head);
        put(call.cave, &[0xcc; 12]);
        for jump in &link.bad_read {
            put(jump.rva, &jump.bytes);
            put(jump.to, jump.to_head);
        }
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
    fn a_changed_byte_at_any_link_site_makes_the_exe_unknown_and_keeps_the_bridge() {
        // break: leave one site out of check_link (the jumps, the call's padding, SendRawBunch's first bytes), or keep
        // the row (and so patch the link) when a link site differs
        let link = &STEAM_8270065.link;
        let mut sites = vec![link.received_nak.target, link.tick.target, link.send_raw_bunch.rva,
            link.received_packet.rva, link.received_packet.rva + 2, link.received_packet.target.rva,
            link.received_packet.cave + 11];
        for jump in &link.bad_read {
            sites.extend([jump.rva + 1, jump.rva + 5, jump.to + 2]);
        }
        for rva in sites {
            let mut image = steam_image(STEAM_8270065.header);
            image.bytes[rva] ^= 0x5a;
            let pin = decide(read_header(&image.bytes), &image);
            assert!(pin.build.is_none(), "+{rva:#x}: the row stays");
            assert_eq!(pin.bridge.map(|s| s.rva), Some(STEAM_8270065.exec.rva), "+{rva:#x}");
            assert!(pin.notes[0].starts_with("unknown exe: the header is steam-8270065's, but"), "{:?}", pin.notes);
        }
        let mut image = steam_image(STEAM_8270065.header);
        let nak = link.received_nak.rva;
        image.bytes[nak..nak + 8].copy_from_slice(&((BASE + 0x1234) as u64).to_le_bytes());
        let notes = decide(read_header(&image.bytes), &image).notes;
        assert!(notes[0].contains("UChannel::ReceivedNak: slot +0x166af30 holds +0x1234"), "{notes:?}");
    }

    /// XCom2.exe from its file: the sections mapped at their RVAs, loaded at its preferred base (the slots hold
    /// ImageBase + RVA there).
    struct ExeFile {
        base: usize,
        bytes: Vec<u8>,
        // virtual address, virtual size, file offset, size in the file
        sections: Vec<(usize, usize, usize, usize)>,
    }

    impl ExeFile {
        fn open(path: &std::path::Path) -> Option<ExeFile> {
            let bytes = std::fs::read(path).ok()?;
            let u16_at = |at: usize| u16::from_le_bytes([bytes[at], bytes[at + 1]]) as usize;
            let u32_at = |at: usize| u32::from_le_bytes(bytes[at..at + 4].try_into().unwrap()) as usize;
            let nt = u32_at(0x3c);
            let optional = nt + 24;
            let base = u64::from_le_bytes(bytes[optional + 24..optional + 32].try_into().unwrap()) as usize;
            let table = optional + u16_at(nt + 20);
            let sections = (0..u16_at(nt + 6)).map(|i| table + 40 * i)
                .map(|s| (u32_at(s + 12), u32_at(s + 8), u32_at(s + 20), u32_at(s + 16))).collect();
            Some(ExeFile { base, bytes, sections })
        }
    }

    impl Image for ExeFile {
        fn base(&self) -> usize {
            self.base
        }
        fn read(&self, rva: usize, out: &mut [u8]) -> bool {
            let end = rva + out.len();
            let offset = match self.sections.iter().find(|&&(va, size, _, _)| va <= rva && end <= va + size) {
                Some(&(va, _, raw, raw_size)) if rva - va + out.len() <= raw_size => raw + rva - va,
                Some(_) => return false,
                None if end <= self.sections.iter().map(|s| s.0).min().unwrap_or(0) => rva,
                None => return false,
            };
            match self.bytes.get(offset..offset + out.len()) {
                Some(src) => {
                    out.copy_from_slice(src);
                    true
                }
                None => false,
            }
        }
    }

    #[test]
    fn the_steam_exe_holds_every_site_of_its_row() {
        // the row's addresses and bytes against the game's own file (XCOM2_EXE, or the lab's clean copy of the Steam
        // build); without the file the test has nothing to read and says so.
        // break: a typo in any RVA or byte of STEAM_8270065
        let path = std::env::var_os("XCOM2_EXE").map(std::path::PathBuf::from).unwrap_or_else(|| {
            r"C:\xcom-coop\lab\clean-reference\XCom2-WarOfTheChosen\Binaries\Win64\XCom2.exe".into()
        });
        let Some(exe) = ExeFile::open(&path) else {
            eprintln!("the_steam_exe_holds_every_site_of_its_row: no {}, nothing checked", path.display());
            return;
        };
        let pin = decide(read_header(&exe.bytes), &exe);
        assert_eq!(pin.build.map(|b| b.name), Some("steam-8270065"), "{:?}", pin.notes);
        assert!(pin.notes.is_empty(), "{:?}", pin.notes);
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
