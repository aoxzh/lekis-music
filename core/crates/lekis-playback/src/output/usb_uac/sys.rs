//! Linux `usbdevfs` ABI（`<linux/usbdevice_fs.h>`）与 ARM MTE 安全的槽位索引换算。
//!
//! 改编自 `unom-io/usbfs-iso`（Apache-2.0 / MIT）。全模块仅使用 `core::ffi` 标量与
//! `#[repr(C)]` 数据定义，不含 `unsafe`，可在 Windows / macOS / Linux 上直接编译和做 ABI 单测。
//! 由于 ioctl 编号基于本目标 `size_of::<T>()` 算出，32 位 `armv7-linux-androideabi` 会自动生成
//! `*32` 兼容号，64 位 `aarch64-linux-android` / `x86_64-linux-android` 自动生成 LP64 编号。

use core::ffi::{c_char, c_int, c_uchar, c_uint, c_void};
use core::mem::{align_of, size_of};

const IOC_NRBITS: u32 = 8;
const IOC_TYPEBITS: u32 = 8;
const IOC_SIZEBITS: u32 = 14;

const IOC_NRSHIFT: u32 = 0;
const IOC_TYPESHIFT: u32 = IOC_NRSHIFT + IOC_NRBITS;
const IOC_SIZESHIFT: u32 = IOC_TYPESHIFT + IOC_TYPEBITS;
const IOC_DIRSHIFT: u32 = IOC_SIZESHIFT + IOC_SIZEBITS;

const IOC_NONE: u32 = 0;
const IOC_WRITE: u32 = 1;
const IOC_READ: u32 = 2;

const fn ioc(dir: u32, ty: u32, nr: u32, size: usize) -> c_uint {
    ((dir << IOC_DIRSHIFT)
        | (ty << IOC_TYPESHIFT)
        | (nr << IOC_NRSHIFT)
        | ((size as u32) << IOC_SIZESHIFT)) as c_uint
}

const fn io(nr: u32) -> c_uint {
    ioc(IOC_NONE, b'U' as u32, nr, 0)
}

const fn ior(nr: u32, size: usize) -> c_uint {
    ioc(IOC_READ, b'U' as u32, nr, size)
}

const fn iow(nr: u32, size: usize) -> c_uint {
    ioc(IOC_WRITE, b'U' as u32, nr, size)
}

const fn iowr(nr: u32, size: usize) -> c_uint {
    ioc(IOC_READ | IOC_WRITE, b'U' as u32, nr, size)
}

/// 内核驱动名最大字节数（`USBDEVFS_MAXDRIVERNAME`）。
pub const MAXDRIVERNAME: usize = 255;

/// 单个等时数据包描述符（`struct usbdevfs_iso_packet_desc`）。
#[repr(C)]
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct IsoPacketDesc {
    /// 请求传输字节数（提交前写入）。
    pub length: c_uint,
    /// 实际传输字节数（内核回收后填入）。
    pub actual_length: c_uint,
    /// 单包完成状态：0 或负 errno。
    pub status: c_uint,
}

/// `struct usbdevfs_urb` 头部（不含尾部变长 `iso_frame_desc[]` 数组）。
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct Urb {
    /// `URB_TYPE_*`
    pub typ: c_uchar,
    /// 端点地址（含方向位 `0x80` = IN）。
    pub endpoint: c_uchar,
    /// 整体完成状态：0 或负 errno。
    pub status: c_int,
    /// `URB_*` 标志位。
    pub flags: c_uint,
    /// 数据缓冲区指针，URB 回收前必须保持有效且不移动。
    pub buffer: *mut c_void,
    /// 缓冲区总字节数。
    pub buffer_length: c_int,
    /// 实际传输总字节数。
    pub actual_length: c_int,
    /// 起始帧号（等时传输）。
    pub start_frame: c_int,
    /// 尾部 `IsoPacketDesc` 条目数。
    pub number_of_packets: c_int,
    /// 失败的等时包计数。
    pub error_count: c_int,
    /// 完成信号（0 = 使用 reap 轮询）。
    pub signr: c_uint,
    /// 不透明整数 cookie（存 `slot_idx + 1`，用于 MTE 环境下交叉校验槽位）。
    pub usercontext: *mut c_void,
}

/// `iso_frame_desc[]` 在 URB 槽位内的字节偏移。
pub const ISO_FRAME_DESC_OFFSET: usize = size_of::<Urb>();

/// `struct usbdevfs_setinterface`。
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct SetInterface {
    /// 接口编号。
    pub interface: c_uint,
    /// 备用设置（alternate setting）编号。
    pub altsetting: c_uint,
}

/// `struct usbdevfs_getdriver`。
#[repr(C)]
pub struct GetDriver {
    /// 接口编号。
    pub interface: c_uint,
    /// NUL 结尾的内核驱动名（输出）。
    pub driver: [c_char; MAXDRIVERNAME + 1],
}

/// `struct usbdevfs_ioctl`（面向单个接口的二级 ioctl 包装）。
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct UsbFsIoctl {
    /// 目标接口编号。
    pub ifno: c_int,
    /// 内层 ioctl 编号（`IOCTL_DISCONNECT` / `IOCTL_CONNECT`）。
    pub ioctl_code: c_int,
    /// 内层参数指针（disconnect/connect 时为 NULL）。
    pub data: *mut c_void,
}

/// `struct usbdevfs_disconnect_claim`（原子剥离原内核驱动并声明接口）。
#[repr(C)]
pub struct DisconnectClaim {
    /// 接口编号。
    pub interface: c_uint,
    /// `DISCONNECT_CLAIM_*` 标志（0 = 剥离任意已绑定驱动）。
    pub flags: c_uint,
    /// 驱动名过滤（`flags == 0` 时忽略）。
    pub driver: [c_char; MAXDRIVERNAME + 1],
}

/// `struct usbdevfs_ctrltransfer`（同步控制传输）。
#[repr(C)]
#[derive(Debug, Clone, Copy)]
pub struct CtrlTransfer {
    /// `bmRequestType`。
    pub request_type: u8,
    /// `bRequest`。
    pub request: u8,
    /// `wValue`。
    pub value: u16,
    /// `wIndex`。
    pub index: u16,
    /// `wLength`。
    pub length: u16,
    /// 超时毫秒数。
    pub timeout: c_uint,
    /// 数据阶段缓冲区。
    pub data: *mut c_void,
}

/// `USBDEVFS_CONTROL`
pub const CONTROL: c_uint = iowr(0, size_of::<CtrlTransfer>());
/// `USBDEVFS_SETINTERFACE`
pub const SETINTERFACE: c_uint = ior(4, size_of::<SetInterface>());
/// `USBDEVFS_GETDRIVER`
pub const GETDRIVER: c_uint = iow(8, size_of::<GetDriver>());
/// `USBDEVFS_SUBMITURB`
pub const SUBMITURB: c_uint = ior(10, size_of::<Urb>());
/// `USBDEVFS_DISCARDURB`（直接传 URB 指针本身）。
pub const DISCARDURB: c_uint = io(11);
/// `USBDEVFS_REAPURB`（阻塞回收）。
pub const REAPURB: c_uint = iow(12, size_of::<*mut c_void>());
/// `USBDEVFS_REAPURBNDELAY`（非阻塞回收，无完成时返回 `EAGAIN`）。
pub const REAPURBNDELAY: c_uint = iow(13, size_of::<*mut c_void>());
/// `USBDEVFS_CLAIMINTERFACE`
pub const CLAIMINTERFACE: c_uint = ior(15, size_of::<c_uint>());
/// `USBDEVFS_RELEASEINTERFACE`
pub const RELEASEINTERFACE: c_uint = ior(16, size_of::<c_uint>());
/// `USBDEVFS_IOCTL`
pub const IOCTL: c_uint = iowr(18, size_of::<UsbFsIoctl>());
/// `USBDEVFS_CLEAR_HALT`
pub const CLEAR_HALT: c_uint = ior(21, size_of::<c_uint>());
/// `USBDEVFS_DISCONNECT`（作为 `IOCTL` 的 `ioctl_code`）。
pub const IOCTL_DISCONNECT: c_int = io(22) as c_int;
/// `USBDEVFS_CONNECT`（作为 `IOCTL` 的 `ioctl_code`：归还接口给内核驱动）。
pub const IOCTL_CONNECT: c_int = io(23) as c_int;
/// `USBDEVFS_GET_CAPABILITIES`
pub const GET_CAPABILITIES: c_uint = ior(26, size_of::<u32>());
/// `USBDEVFS_DISCONNECT_CLAIM`
pub const DISCONNECT_CLAIM: c_uint = ior(27, size_of::<DisconnectClaim>());
/// `USBDEVFS_GET_SPEED`（返回值即 `enum usb_device_speed`）。
pub const GET_SPEED: c_uint = io(31);

/// `USBDEVFS_URB_TYPE_ISO`
pub const URB_TYPE_ISO: c_uchar = 0;
/// `USBDEVFS_URB_TYPE_INTERRUPT`
pub const URB_TYPE_INTERRUPT: c_uchar = 1;
/// `USBDEVFS_URB_ISO_ASAP`
pub const URB_ISO_ASAP: c_uint = 0x02;

/// `USBDEVFS_CAP_REAP_AFTER_DISCONNECT`
pub const CAP_REAP_AFTER_DISCONNECT: u32 = 0x10;

/// Linux `devio.c` 对单个等时 URB 包数的硬上限。
pub const MAX_ISO_PACKETS_PER_URB: usize = 128;

/// 计算一个 URB 槽位在连续 slab 中的对齐步长（字节）。
pub const fn urb_slot_stride(max_packets: usize) -> usize {
    let raw = ISO_FRAME_DESC_OFFSET + max_packets * size_of::<IsoPacketDesc>();
    let align = align_of::<Urb>();
    (raw + align - 1) & !(align - 1)
}

/// 剥离 ARM64 TBI / MTE 顶部 8 位指针标签。32 位目标原样返回。
#[inline]
pub const fn strip_mte_tag(addr: usize) -> usize {
    #[cfg(target_pointer_width = "64")]
    {
        addr & 0x00FF_FFFF_FFFF_FFFF
    }
    #[cfg(not(target_pointer_width = "64"))]
    {
        addr
    }
}

/// 把 `REAPURBNDELAY` 返回的裸地址换算成连续 URB slab 里的槽位索引。
///
/// 全程不解引用内核返回的指针，也忽略顶部 MTE 标签位，避免 Android 14+ arm64 MTE 下
/// 指针比较失配或标签异常。
#[inline]
pub const fn slot_index_from_reaped(
    base_addr: usize,
    reaped_addr: usize,
    slot_stride: usize,
    slot_count: usize,
) -> Option<usize> {
    if slot_stride == 0 {
        return None;
    }
    let base = strip_mte_tag(base_addr);
    let reaped = strip_mte_tag(reaped_addr);
    let Some(offset) = reaped.checked_sub(base) else {
        return None;
    };
    if offset % slot_stride != 0 {
        return None;
    }
    let idx = offset / slot_stride;
    if idx < slot_count {
        Some(idx)
    } else {
        None
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(target_pointer_width = "64")]
    #[test]
    fn lp64_ioctl_numbers_match_linux_headers() {
        assert_eq!(CONTROL, 0xc018_5500);
        assert_eq!(SETINTERFACE, 0x8008_5504);
        assert_eq!(SUBMITURB, 0x8038_550a);
        assert_eq!(DISCARDURB, 0x0000_550b);
        assert_eq!(REAPURB, 0x4008_550c);
        assert_eq!(REAPURBNDELAY, 0x4008_550d);
        assert_eq!(CLAIMINTERFACE, 0x8004_550f);
        assert_eq!(RELEASEINTERFACE, 0x8004_5510);
        assert_eq!(IOCTL, 0xc010_5512);
        assert_eq!(GET_CAPABILITIES, 0x8004_551a);
        assert_eq!(DISCONNECT_CLAIM, 0x8108_551b);
        assert_eq!(GET_SPEED, 0x0000_551f);
        assert_eq!(size_of::<Urb>(), 56);
        assert_eq!(size_of::<IsoPacketDesc>(), 12);
        assert_eq!(size_of::<DisconnectClaim>(), 264);
    }

    #[cfg(target_pointer_width = "32")]
    #[test]
    fn ilp32_ioctl_numbers_match_linux_compat_headers() {
        assert_eq!(SUBMITURB, 0x802c_550a);
        assert_eq!(REAPURBNDELAY, 0x4004_550d);
        assert_eq!(IOCTL, 0xc00c_5512);
    }

    #[test]
    fn iso_desc_alignment_fits_directly_after_urb_header() {
        assert!(align_of::<IsoPacketDesc>() <= align_of::<Urb>());
        let stride = urb_slot_stride(8);
        assert_eq!(stride % align_of::<Urb>(), 0);
        assert!(stride >= ISO_FRAME_DESC_OFFSET + 8 * size_of::<IsoPacketDesc>());
    }

    #[cfg(target_pointer_width = "64")]
    #[test]
    fn mte_tag_difference_still_recovers_exact_slot_index() {
        let stride = urb_slot_stride(8);
        let tagged_base: usize = 0x0B00_007A_1000_0000;
        let untagged_slot3: usize = 0x0000_007A_1000_0000 + stride * 3;
        let retagged_slot3: usize = 0x0F00_007A_1000_0000 + stride * 3;
        assert_eq!(
            slot_index_from_reaped(tagged_base, untagged_slot3, stride, 16),
            Some(3)
        );
        assert_eq!(
            slot_index_from_reaped(tagged_base, retagged_slot3, stride, 16),
            Some(3)
        );
        assert_eq!(
            slot_index_from_reaped(tagged_base, untagged_slot3 + 4, stride, 16),
            None
        );
        assert_eq!(
            slot_index_from_reaped(tagged_base, 0x0000_007A_1000_0000 + stride * 16, stride, 16),
            None
        );
    }
}
