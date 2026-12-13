mod connection;
mod limits;
mod pool;
pub(crate) mod proxy_dns;

pub(crate) use connection::{Admission, Connection, Lease};
pub use limits::Limits;
pub(crate) use pool::Role;
