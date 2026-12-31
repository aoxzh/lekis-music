//! 给 Flutter 的跨领域传输对象（DTO），按业务域拆分。

/// 为 FFI 枚举和领域枚举生成双向 `From`（两边的变体名必须完全一致）。
macro_rules! mirror_enum {
    ($dto:ident <=> $dom:path { $($v:ident),* $(,)? }) => {
        impl From<$dto> for $dom {
            fn from(v: $dto) -> Self {
                match v { $($dto::$v => <$dom>::$v),* }
            }
        }
        impl From<$dom> for $dto {
            fn from(v: $dom) -> Self {
                match v { $(<$dom>::$v => $dto::$v),* }
            }
        }
    };
}

pub mod connect;
pub mod enrich;
pub mod events;
pub mod library;
pub mod playback;
pub mod playlist;
pub mod plugin;
pub mod queue_stash;
pub mod radio;
pub mod source;

pub use connect::*;
pub use enrich::*;
pub use events::*;
pub use library::*;
pub use playback::*;
pub use playlist::*;
pub use plugin::*;
pub use queue_stash::*;
pub use radio::*;
pub use source::*;
